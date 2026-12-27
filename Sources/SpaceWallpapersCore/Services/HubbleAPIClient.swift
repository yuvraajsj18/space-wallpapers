import Foundation

public enum HubbleAPIError: LocalizedError, Sendable {
    case invalidURL
    case invalidResponse
    case httpStatus(Int)
    case emptyCatalog
    case fileTooLarge(Int64)
    case incompleteTransfer
    case ineligibleImage(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Could not construct the ESA/Hubble archive request."
        case .invalidResponse:
            return "Received an unexpected response from the ESA/Hubble archive."
        case .httpStatus(let code):
            return "ESA/Hubble archive returned HTTP \(code)."
        case .emptyCatalog:
            return "No high-resolution Hubble telescope wallpapers were found on this page."
        case .fileTooLarge(let bytes):
            let mb = Double(bytes) / 1_048_576.0
            return String(format: "Skipped oversized image (%.1f MB).", mb)
        case .incompleteTransfer:
            return "Image download ended before all bytes were received."
        case .ineligibleImage(let reason):
            return "Skipped image: \(reason)."
        }
    }
}

public protocol HubbleImageFetching: Sendable {
    func fetchCatalogPage(page: Int, targetDisplayAspect: Double) async throws -> [HubbleImage]
    /// Verifies image provenance (Observation-only, pure Hubble sources) and resolves full official credit & best download URLs.
    func verifyAndEnrichCandidate(_ candidate: HubbleImage) async throws -> HubbleImage
    /// Resolves a specific ESA/Hubble archive ID (used by deep links `spacewall://w/<id>` and direct ID search).
    func fetchWallpaperByID(_ id: String) async throws -> HubbleImage
    /// Streams the image to a temporary local file URL while enforcing the size limit during transfer. Caller removes the temp file.
    func downloadImageFile(from url: URL) async throws -> URL
}

public extension HubbleImageFetching {
    func verifyAndEnrichCandidate(_ candidate: HubbleImage) async throws -> HubbleImage {
        candidate
    }

    func fetchWallpaperByID(_ id: String) async throws -> HubbleImage {
        throw HubbleAPIError.ineligibleImage("direct lookup unavailable for \(id)")
    }
}

public struct HubbleAPIClient: HubbleImageFetching, Sendable {
    public static let maxCatalogPages: Int = 25
    public static let maxDownloadBytes: Int64 = 100 * 1024 * 1024

    private static let minimumOriginalWidth: Int = 2000
    private static let minimumOriginalHeight: Int = 1200
    private static let minimumAspectRatio: Double = 1.15
    private static let maximumAspectRatio: Double = 2.6
    private static let megaMosaicWidthThreshold: Int = 10_000
    private static let publicationJPEGMaxEdge: Int = 4000

    private static let excludedTitleKeywords: [String] = [
        "artist",
        "illustration",
        "impression",
        "diagram",
        "infographic",
        "comparison",
        "collage",
        "annotated",
        "labeled",
        "compass",
        "poster",
        "webb",
        "jwst",
        "eso 2.2-m",
        "spitzer",
        "chandra",
        "herschel",
        "ground-based"
    ]

    private static let excludedCreditSources: [String] = [
        "cfht",
        "canada-france-hawaii",
        "noao",
        "kpno",
        "kitt peak",
        "ctio",
        "cerro tololo",
        "subaru",
        "keck",
        "vlt",
        "very large telescope",
        "alma",
        "eso 2.2-m",
        "mpg/eso",
        "chandra",
        "spitzer",
        "herschel",
        "webb",
        "jwst",
        "digitized sky survey",
        "dss",
        "sdss",
        "sloan digital sky survey",
        "galex",
        "sofia",
        "gemini observatory",
        "ground-based"
    ]

    private let session: URLSession
    private let maxDownloadBytesLimit: Int64

    public init(session: URLSession = .shared, maxDownloadBytes: Int64 = HubbleAPIClient.maxDownloadBytes) {
        self.session = session
        self.maxDownloadBytesLimit = maxDownloadBytes
    }

    public func fetchCatalogPage(
        page: Int = 1,
        targetDisplayAspect: Double = 16.0 / 9.0
    ) async throws -> [HubbleImage] {
        let clampedPage = max(1, page)
        let urlString = clampedPage == 1
            ? "https://esahubble.org/images/archive/wallpapers/"
            : "https://esahubble.org/images/archive/wallpapers/page/\(clampedPage)/"

        guard let url = URL(string: urlString) else {
            throw HubbleAPIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("SpaceWallpapers/1.0 (macOS)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw HubbleAPIError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw HubbleAPIError.httpStatus(http.statusCode)
        }

        let html = String(decoding: data, as: UTF8.self)
        return Self.parseWallpaperArchive(html: html, targetDisplayAspect: targetDisplayAspect)
    }

    public func verifyAndEnrichCandidate(_ candidate: HubbleImage) async throws -> HubbleImage {
        var request = URLRequest(url: candidate.detailsURL)
        request.timeoutInterval = 20
        request.setValue("SpaceWallpapers/1.0 (macOS)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw HubbleAPIError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw HubbleAPIError.httpStatus(http.statusCode)
        }

        let html = String(decoding: data, as: UTF8.self)
        return try Self.parseImageDetail(html: html, for: candidate)
    }

    public func fetchWallpaperByID(_ id: String) async throws -> HubbleImage {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isSafeArchiveID(trimmed),
              let detailsURL = URL(string: "https://esahubble.org/images/\(trimmed)/") else {
            throw HubbleAPIError.invalidURL
        }

        var request = URLRequest(url: detailsURL)
        request.timeoutInterval = 20
        request.setValue("SpaceWallpapers/1.0 (macOS)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw HubbleAPIError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw HubbleAPIError.httpStatus(http.statusCode)
        }

        let html = String(decoding: data, as: UTF8.self)
        return try Self.parseDirectImageDetail(html: html, id: trimmed, detailsURL: detailsURL)
    }

    public func downloadImageFile(from url: URL) async throws -> URL {
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        request.setValue("SpaceWallpapers/1.0 (macOS)", forHTTPHeaderField: "User-Agent")

        let delegate = BoundedDownloadDelegate(maxBytes: maxDownloadBytesLimit)
        let tempURL: URL
        let response: URLResponse
        do {
            (tempURL, response) = try await session.download(for: request, delegate: delegate)
        } catch {
            if let limitError = delegate.limitError {
                throw limitError
            }
            throw error
        }
        let fm = FileManager.default

        if let limitError = delegate.limitError {
            try? fm.removeItem(at: tempURL)
            throw limitError
        }

        guard let http = response as? HTTPURLResponse else {
            try? fm.removeItem(at: tempURL)
            throw HubbleAPIError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            try? fm.removeItem(at: tempURL)
            throw HubbleAPIError.httpStatus(http.statusCode)
        }

        let fileSize = (try? tempURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        if fileSize > maxDownloadBytesLimit {
            try? fm.removeItem(at: tempURL)
            throw HubbleAPIError.fileTooLarge(fileSize)
        }
        if response.expectedContentLength > 0 && fileSize != response.expectedContentLength {
            try? fm.removeItem(at: tempURL)
            throw HubbleAPIError.incompleteTransfer
        }

        let stagedURL = fm.temporaryDirectory.appendingPathComponent("hubble-dl-\(UUID().uuidString).tmp")
        do {
            try fm.moveItem(at: tempURL, to: stagedURL)
        } catch {
            try? fm.removeItem(at: tempURL)
            throw error
        }

        return stagedURL
    }

    public static func parseWallpaperArchive(
        html: String,
        targetDisplayAspect: Double = 16.0 / 9.0
    ) -> [HubbleImage] {
        guard let arrayRange = findImagesArrayRange(in: html) else {
            return []
        }

        let arrayBody = String(html[arrayRange])
        let objectRegex = try? NSRegularExpression(pattern: #"\{[^{}]*\}"#, options: [.dotMatchesLineSeparators])
        let fullNSRange = NSRange(arrayBody.startIndex..<arrayBody.endIndex, in: arrayBody)
        let matches = objectRegex?.matches(in: arrayBody, range: fullNSRange) ?? []

        var results: [HubbleImage] = []
        var seenIDs = Set<String>()

        for match in matches {
            guard let range = Range(match.range, in: arrayBody) else { continue }
            let block = String(arrayBody[range])

            guard let rawID = extractQuotedField("id", from: block),
                  let rawTitle = extractQuotedField("title", from: block),
                  let origWidth = extractIntField("width", from: block),
                  let origHeight = extractIntField("height", from: block) else {
                continue
            }

            let id = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isSafeArchiveID(id), !seenIDs.contains(id) else { continue }

            let title = decodeHTMLEntities(rawTitle).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, isPureHubbleWallpaperTitle(title) else { continue }

            guard origWidth >= minimumOriginalWidth, origHeight >= minimumOriginalHeight else { continue }
            let ratio = Double(origWidth) / Double(origHeight)
            guard ratio >= minimumAspectRatio && ratio <= maximumAspectRatio else { continue }

            // Compute selected file's actual dimensions so ranking reflects the file we download, not unscaled 17K source dimensions.
            let isMegaMosaic = origWidth > megaMosaicWidthThreshold
            let primaryVariant = isMegaMosaic ? "publicationjpg" : "large"
            let selectedWidth: Int
            let selectedHeight: Int
            if isMegaMosaic {
                let scale = Double(publicationJPEGMaxEdge) / Double(max(origWidth, origHeight))
                selectedWidth = Int((Double(origWidth) * scale).rounded())
                selectedHeight = Int((Double(origHeight) * scale).rounded())
            } else {
                selectedWidth = origWidth
                selectedHeight = origHeight
            }

            guard let primaryURL = URL(string: "https://cdn.esahubble.org/archives/images/\(primaryVariant)/\(id).jpg"),
                  let fallbackURL = URL(string: "https://cdn.esahubble.org/archives/images/wallpaper5/\(id).jpg"),
                  let detailsURL = URL(string: "https://esahubble.org/images/\(id)/") else {
                continue
            }

            let potw = extractQuotedField("potw", from: block)
            let year = extractYear(potw: potw, archiveID: id)

            seenIDs.insert(id)
            results.append(
                HubbleImage(
                    id: id,
                    title: title,
                    credit: "ESA/Hubble & NASA",
                    dateCaptured: year,
                    imageURL: primaryURL,
                    fallbackImageURL: fallbackURL,
                    detailsURL: detailsURL,
                    width: selectedWidth,
                    height: selectedHeight
                )
            )
        }

        return results.sorted { lhs, rhs in
            let lhsPriority = lhs.isHighResolutionPriority(forDisplayAspect: targetDisplayAspect)
            let rhsPriority = rhs.isHighResolutionPriority(forDisplayAspect: targetDisplayAspect)
            if lhsPriority != rhsPriority {
                return lhsPriority && !rhsPriority
            }
            return lhs.usablePixels(forDisplayAspect: targetDisplayAspect)
                > rhs.usablePixels(forDisplayAspect: targetDisplayAspect)
        }
    }

    public static func parseImageDetail(html: String, for candidate: HubbleImage) throws -> HubbleImage {
        // 1. Verify ESA/Hubble image type is strictly "Observation" (rejects Collage, Artwork, Chart, Comparison, etc.).
        guard let imageType = extractInfoField("Type:", from: html),
              imageType.caseInsensitiveCompare("Observation") == .orderedSame else {
            throw HubbleAPIError.ineligibleImage("not a single Hubble observation")
        }

        // 2. Extract official ESA/Hubble credit and reject mixed ground-based or multi-observatory data.
        let credit = extractCredit(from: html) ?? candidate.credit
        for excludedSource in excludedCreditSources {
            let pattern = #"(?i)\b"# + NSRegularExpression.escapedPattern(for: excludedSource) + #"\b"#
            if credit.range(of: pattern, options: .regularExpression) != nil {
                throw HubbleAPIError.ineligibleImage("contains non-Hubble observatory data (\(excludedSource))")
            }
        }

        // 3. Prefer the highest-resolution available wallpaper variant declared on the page (3840x2160 UHD > 2560x1440 QHD > wallpaper5).
        let variants = extractAvailableCDNVariants(from: html, id: candidate.id)
        let primaryURL: URL
        let fallbackURL: URL?

        if variants.contains("large") && candidate.imageURL.absoluteString.contains("/large/") {
            primaryURL = candidate.imageURL
        } else if variants.contains("publicationjpg") {
            primaryURL = URL(string: "https://cdn.esahubble.org/archives/images/publicationjpg/\(candidate.id).jpg") ?? candidate.imageURL
        } else if variants.contains("wallpaper_uhd") {
            primaryURL = URL(string: "https://cdn.esahubble.org/archives/images/wallpaper_uhd/\(candidate.id).jpg") ?? candidate.imageURL
        } else if variants.contains("large") {
            primaryURL = URL(string: "https://cdn.esahubble.org/archives/images/large/\(candidate.id).jpg") ?? candidate.imageURL
        } else {
            primaryURL = candidate.imageURL
        }

        let preferredFallbackVariant = ["wallpaper_uhd", "wallpaper_qhd", "wallpaper5", "wallpaper4"]
            .first { variants.contains($0) && !primaryURL.absoluteString.contains("/\($0)/") }
        if let preferredFallbackVariant {
            fallbackURL = URL(string: "https://cdn.esahubble.org/archives/images/\(preferredFallbackVariant)/\(candidate.id).jpg")
        } else {
            fallbackURL = candidate.fallbackImageURL
        }

        let objectMetadata = extractObjectMetadata(from: html)

        return HubbleImage(
            id: candidate.id,
            title: candidate.title,
            credit: credit,
            dateCaptured: candidate.dateCaptured,
            imageURL: primaryURL,
            fallbackImageURL: fallbackURL,
            detailsURL: candidate.detailsURL,
            width: candidate.width,
            height: candidate.height,
            summary: objectMetadata.summary ?? candidate.summary,
            objects: objectMetadata.objects ?? candidate.objects,
            objectType: objectMetadata.objectType ?? candidate.objectType,
            constellation: objectMetadata.constellation ?? candidate.constellation,
            categories: objectMetadata.categories ?? candidate.categories
        )
    }

    public static func parseDirectImageDetail(html: String, id: String, detailsURL: URL) throws -> HubbleImage {
        guard isSafeArchiveID(id) else {
            throw HubbleAPIError.invalidURL
        }

        let title = extractHeadingTitle(from: html) ?? "Hubble wallpaper · \(id)"
        let credit = extractCredit(from: html) ?? "ESA/Hubble & NASA"

        let sizeText = extractInfoField("Size:", from: html) ?? ""
        let (origWidth, origHeight) = extractDimensions(from: sizeText)
        let isMegaMosaic = (origWidth ?? 0) > megaMosaicWidthThreshold

        let selectedWidth: Int?
        let selectedHeight: Int?
        if isMegaMosaic, let w = origWidth, let h = origHeight, w > 0, h > 0 {
            let scale = Double(publicationJPEGMaxEdge) / Double(max(w, h))
            selectedWidth = Int((Double(w) * scale).rounded())
            selectedHeight = Int((Double(h) * scale).rounded())
        } else {
            selectedWidth = origWidth
            selectedHeight = origHeight
        }

        let variants = extractAvailableCDNVariants(from: html, id: id)
        let cdn: (String) -> URL? = { variant in
            URL(string: "https://cdn.esahubble.org/archives/images/\(variant)/\(id).jpg")
        }

        let primaryURL: URL
        if !isMegaMosaic, variants.contains("large"), let url = cdn("large") {
            primaryURL = url
        } else if variants.contains("publicationjpg"), let url = cdn("publicationjpg") {
            primaryURL = url
        } else if variants.contains("wallpaper_uhd"), let url = cdn("wallpaper_uhd") {
            primaryURL = url
        } else if variants.contains("large"), let url = cdn("large") {
            primaryURL = url
        } else if variants.contains("wallpaper5"), let url = cdn("wallpaper5") {
            primaryURL = url
        } else if let url = cdn("screen") {
            primaryURL = url
        } else {
            throw HubbleAPIError.invalidURL
        }

        let preferredFallbackVariant = ["wallpaper_uhd", "wallpaper_qhd", "wallpaper5", "wallpaper4", "screen"]
            .first { variants.contains($0) && !primaryURL.absoluteString.contains("/\($0)/") }
        let fallbackURL = preferredFallbackVariant.flatMap(cdn) ?? cdn("wallpaper5")
        let year = extractYear(potw: extractInfoField("Release date:", from: html), archiveID: id)
        let objectMetadata = extractObjectMetadata(from: html)

        return HubbleImage(
            id: id,
            title: title,
            credit: credit,
            dateCaptured: year,
            imageURL: primaryURL,
            fallbackImageURL: fallbackURL,
            detailsURL: detailsURL,
            width: selectedWidth,
            height: selectedHeight,
            summary: objectMetadata.summary,
            objects: objectMetadata.objects,
            objectType: objectMetadata.objectType,
            constellation: objectMetadata.constellation,
            categories: objectMetadata.categories
        )
    }

    private struct ExtractedObjectMetadata {
        let summary: String?
        let objects: [String]?
        let objectType: String?
        let constellation: String?
        let categories: [String]?
    }

    private static func extractObjectMetadata(from html: String) -> ExtractedObjectMetadata {
        let aboutObject = extractSectionHTML(heading: "About the Object", from: html) ?? ""
        let objects = extractListField("Name:", from: aboutObject)
        let objectType = extractInfoField("Type:", from: aboutObject).flatMap { $0.isEmpty ? nil : $0 }
        let constellation = extractInfoField("Constellation:", from: aboutObject).flatMap { $0.isEmpty ? nil : $0 }
        let categories = extractListField("Category:", from: aboutObject)
        let summary = extractCaptionDescription(from: html)

        return ExtractedObjectMetadata(
            summary: summary,
            objects: objects.isEmpty ? nil : objects,
            objectType: objectType,
            constellation: constellation,
            categories: categories.isEmpty ? nil : categories
        )
    }

    private static func extractSectionHTML(heading: String, from html: String) -> String? {
        let pattern = #"<h3>\s*"# + NSRegularExpression.escapedPattern(for: heading)
            + #"\s*</h3>([\s\S]*?)(?:<hr|<h3>|</div>\s*</div>|$)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        return String(html[range])
    }

    private static func extractListField(_ label: String, from sectionHTML: String) -> [String] {
        guard !sectionHTML.isEmpty else { return [] }
        let pattern = #"<(?:td|th)[^>]*class="title"[^>]*>\s*"#
            + NSRegularExpression.escapedPattern(for: label)
            + #"\s*</(?:td|th)>\s*<td[^>]*>([\s\S]*?)</td>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: sectionHTML, range: NSRange(sectionHTML.startIndex..<sectionHTML.endIndex, in: sectionHTML)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: sectionHTML) else {
            return []
        }
        let cellHTML = String(sectionHTML[range])
        var items: [String] = []
        if let anchorRegex = try? NSRegularExpression(pattern: #"<a[^>]*>([\s\S]*?)</a>"#, options: [.caseInsensitive]) {
            let matches = anchorRegex.matches(in: cellHTML, range: NSRange(cellHTML.startIndex..<cellHTML.endIndex, in: cellHTML))
            for m in matches where m.numberOfRanges >= 2 {
                if let r = Range(m.range(at: 1), in: cellHTML) {
                    let cleaned = stripHTML(String(cellHTML[r]))
                    if !cleaned.isEmpty && !items.contains(cleaned) {
                        items.append(cleaned)
                    }
                }
            }
        }
        if !items.isEmpty { return items }

        let parts = cellHTML
            .replacingOccurrences(of: #"<br\s*/?>"#, with: ",", options: [.regularExpression, .caseInsensitive])
            .split(separator: ",")
            .map { stripHTML(String($0)) }
            .filter { !$0.isEmpty }
        var deduped: [String] = []
        for part in parts where !deduped.contains(part) {
            deduped.append(part)
        }
        return deduped
    }

    private static func extractCaptionDescription(from html: String) -> String? {
        guard let archiveRange = html.range(of: #"class="archive-image"#, options: .caseInsensitive),
              let creditRange = html.range(of: #"<strong>\s*Credit:\s*</strong>"#, options: [.regularExpression, .caseInsensitive]),
              creditRange.lowerBound > archiveRange.lowerBound else {
            return nil
        }
        let slice = String(html[archiveRange.lowerBound..<creditRange.lowerBound])
        guard let pRegex = try? NSRegularExpression(pattern: #"<p[^>]*>([\s\S]*?)</p>"#, options: [.caseInsensitive]) else {
            return nil
        }
        let matches = pRegex.matches(in: slice, range: NSRange(slice.startIndex..<slice.endIndex, in: slice))
        let paragraphs = matches.compactMap { m -> String? in
            guard m.numberOfRanges >= 2, let r = Range(m.range(at: 1), in: slice) else { return nil }
            let text = stripHTML(String(slice[r]))
            return text.count > 20 ? text : nil
        }
        guard !paragraphs.isEmpty else { return nil }
        var combined = paragraphs.joined(separator: " ")
        if combined.count > 650 {
            let cut = String(combined.prefix(650))
            if let dotIdx = cut.range(of: ". ", options: .backwards)?.lowerBound,
               cut.distance(from: cut.startIndex, to: dotIdx) > 200 {
                combined = String(cut[...dotIdx])
            } else {
                combined = cut.trimmingCharacters(in: .whitespacesAndNewlines) + "…"
            }
        }
        return combined
    }

    private static func extractHeadingTitle(from html: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"<h1[^>]*>(.*?)</h1>"#, options: [.dotMatchesLineSeparators, .caseInsensitive]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        let cleaned = stripHTML(String(html[range]))
        return cleaned.isEmpty ? nil : cleaned
    }

    private static func extractDimensions(from text: String) -> (Int?, Int?) {
        guard let regex = try? NSRegularExpression(pattern: #"(\d+)\s*[x×]\s*(\d+)"#, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)),
              match.numberOfRanges >= 3,
              let wRange = Range(match.range(at: 1), in: text),
              let hRange = Range(match.range(at: 2), in: text) else {
            return (nil, nil)
        }
        return (Int(text[wRange]), Int(text[hRange]))
    }

    private static func extractInfoField(_ label: String, from html: String) -> String? {
        let pattern = #"<(?:td|th)[^>]*class="title"[^>]*>\s*"#
            + NSRegularExpression.escapedPattern(for: label)
            + #"\s*</(?:td|th)>\s*<td[^>]*>(.*?)</td>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        return stripHTML(String(html[range]))
    }

    private static func extractCredit(from html: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: #"<div[^>]*class="credit"[^>]*>(.*?)</div>"#,
            options: [.dotMatchesLineSeparators]
        ),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        let cleaned = stripHTML(String(html[range]))
        return cleaned.isEmpty ? nil : cleaned
    }

    private static func extractAvailableCDNVariants(from html: String, id: String) -> Set<String> {
        let escapedID = NSRegularExpression.escapedPattern(for: id)
        let pattern = #"https://cdn\.esahubble\.org/archives/images/([a-z0-9_]+)/"# + escapedID + #"\.jpg"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let matches = regex.matches(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html))
        var variants = Set<String>()
        for match in matches where match.numberOfRanges >= 2 {
            if let range = Range(match.range(at: 1), in: html) {
                variants.insert(String(html[range]))
            }
        }
        return variants
    }

    private static func stripHTML(_ raw: String) -> String {
        let blockSpaced = raw.replacingOccurrences(
            of: #"</?(?:p|br|div|li|tr|td|th)[^>]*>"#,
            with: " ",
            options: [.regularExpression, .caseInsensitive]
        )
        let withoutTags = blockSpaced.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        let decoded = decodeHTMLEntities(withoutTags)
        return decoded
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func findImagesArrayRange(in html: String) -> Range<String.Index>? {
        guard let regex = try? NSRegularExpression(pattern: #"var\s+images\s*=\s*(\[[\s\S]*?\]);"#),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        return range
    }

    private static func extractQuotedField(_ name: String, from block: String) -> String? {
        let pattern = #"\b"# + NSRegularExpression.escapedPattern(for: name) + #"\s*:\s*'((?:\\.|[^'\\])*)'"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: block, range: NSRange(block.startIndex..<block.endIndex, in: block)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: block) else {
            return nil
        }
        return String(block[range])
            .replacingOccurrences(of: #"\'"#, with: "'")
            .replacingOccurrences(of: #"\\"#, with: #"\"#)
    }

    private static func extractIntField(_ name: String, from block: String) -> Int? {
        let pattern = #"\b"# + NSRegularExpression.escapedPattern(for: name) + #"\s*:\s*(\d+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: block, range: NSRange(block.startIndex..<block.endIndex, in: block)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: block) else {
            return nil
        }
        return Int(block[range])
    }

    private static func isSafeArchiveID(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= 48 else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        return id.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static func isPureHubbleWallpaperTitle(_ title: String) -> Bool {
        let lower = title.lowercased()
        for blocked in excludedTitleKeywords where lower.contains(blocked) {
            return false
        }
        return true
    }

    private static func extractYear(potw: String?, archiveID: String) -> String? {
        if let potw,
           let regex = try? NSRegularExpression(pattern: #"\b(19|20)\d{2}\b"#),
           let match = regex.firstMatch(in: potw, range: NSRange(potw.startIndex..<potw.endIndex, in: potw)),
           let range = Range(match.range, in: potw) {
            return String(potw[range])
        }

        if let regex = try? NSRegularExpression(pattern: #"^(?:heic|potw|potm|opo|ann)(\d{2})"#),
           let match = regex.firstMatch(in: archiveID.lowercased(), range: NSRange(location: 0, length: archiveID.utf16.count)),
           match.numberOfRanges >= 2,
           let range = Range(match.range(at: 1), in: archiveID),
           let twoDigit = Int(archiveID[range]) {
            let fullYear = twoDigit >= 90 ? 1900 + twoDigit : 2000 + twoDigit
            return String(fullYear)
        }

        return nil
    }

    private static func decodeHTMLEntities(_ text: String) -> String {
        var result = text
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&ndash;", with: "–")
            .replacingOccurrences(of: "&mdash;", with: "—")
            .replacingOccurrences(of: "&lsquo;", with: "‘")
            .replacingOccurrences(of: "&rsquo;", with: "’")
            .replacingOccurrences(of: "&ldquo;", with: "“")
            .replacingOccurrences(of: "&rdquo;", with: "”")

        if let regex = try? NSRegularExpression(pattern: #"&#(\d+);"#) {
            let matches = regex.matches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result))
            for match in matches.reversed() {
                guard match.numberOfRanges >= 2,
                      let fullRange = Range(match.range, in: result),
                      let numRange = Range(match.range(at: 1), in: result),
                      let code = UInt32(result[numRange]),
                      let scalar = UnicodeScalar(code) else {
                    continue
                }
                result.replaceSubrange(fullRange, with: String(scalar))
            }
        }

        return result
    }
}

private final class BoundedDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let maxBytes: Int64
    private let lock = NSLock()
    private var _limitError: HubbleAPIError?

    var limitError: HubbleAPIError? {
        lock.lock()
        defer { lock.unlock() }
        return _limitError
    }

    init(maxBytes: Int64) {
        self.maxBytes = maxBytes
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        if totalBytesExpectedToWrite > maxBytes {
            setLimitError(.fileTooLarge(totalBytesExpectedToWrite))
            downloadTask.cancel()
        } else if totalBytesWritten > maxBytes {
            setLimitError(.fileTooLarge(totalBytesWritten))
            downloadTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}

    private func setLimitError(_ error: HubbleAPIError) {
        lock.lock()
        if _limitError == nil {
            _limitError = error
        }
        lock.unlock()
    }
}
