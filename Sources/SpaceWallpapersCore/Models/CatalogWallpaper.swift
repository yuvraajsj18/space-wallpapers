import Foundation

public struct CatalogCategory: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String { name }
    public let name: String
    public let count: Int

    public init(name: String, count: Int) {
        self.name = name
        self.count = count
    }
}

public struct CatalogWallpaper: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let description: String?
    public let credit: String
    public let year: String?
    public let releaseDate: String?
    public let width: Int?
    public let height: Int?
    public let origWidth: Int?
    public let origHeight: Int?
    public let objects: [String]?
    public let objectType: String?
    public let constellation: String?
    public let categories: [String]?
    public let thumbUrl: String?
    public let src: String?
    public let imageUrl: String?
    public let fallbackImageUrl: String?
    public let fullUrl: String?
    public let detailsUrl: String?
    public let snippet: String?

    public init(
        id: String,
        title: String,
        description: String? = nil,
        credit: String = "ESA/Hubble & NASA",
        year: String? = nil,
        releaseDate: String? = nil,
        width: Int? = nil,
        height: Int? = nil,
        origWidth: Int? = nil,
        origHeight: Int? = nil,
        objects: [String]? = nil,
        objectType: String? = nil,
        constellation: String? = nil,
        categories: [String]? = nil,
        thumbUrl: String? = nil,
        src: String? = nil,
        imageUrl: String? = nil,
        fallbackImageUrl: String? = nil,
        fullUrl: String? = nil,
        detailsUrl: String? = nil,
        snippet: String? = nil
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.credit = credit
        self.year = year
        self.releaseDate = releaseDate
        self.width = width
        self.height = height
        self.origWidth = origWidth
        self.origHeight = origHeight
        self.objects = objects
        self.objectType = objectType
        self.constellation = constellation
        self.categories = categories
        self.thumbUrl = thumbUrl
        self.src = src
        self.imageUrl = imageUrl
        self.fallbackImageUrl = fallbackImageUrl
        self.fullUrl = fullUrl
        self.detailsUrl = detailsUrl
        self.snippet = snippet
    }

    public var thumbnailURL: URL? {
        if let thumbUrl, let url = URL(string: thumbUrl) { return url }
        if let src, let url = URL(string: src) { return url }
        return URL(string: "https://cdn.esahubble.org/archives/images/thumb300y/\(id).jpg")
    }

    public var displayObjectType: String? {
        HubbleObjectTypeFormatter.format(objectType)
    }

    public var metadataLine: String {
        var parts: [String] = []
        if let year, !year.isEmpty { parts.append(year) }
        if let constellation, !constellation.isEmpty { parts.append(constellation) }
        if let firstObject = objects?.first, !firstObject.isEmpty { parts.append(firstObject) }
        if let width, let height, width > 0, height > 0 {
            parts.append("\(width) × \(height)")
        }
        return parts.isEmpty ? id : parts.joined(separator: " · ")
    }

    public func toHubbleImage() -> HubbleImage? {
        let resolvedPrimary = (imageUrl ?? fullUrl ?? src)
            .flatMap(URL.init(string:))
            ?? URL(string: "https://cdn.esahubble.org/archives/images/large/\(id).jpg")
        let resolvedFallback = (fallbackImageUrl ?? src)
            .flatMap(URL.init(string:))
            ?? URL(string: "https://cdn.esahubble.org/archives/images/wallpaper5/\(id).jpg")
        let resolvedDetails = detailsUrl.flatMap(URL.init(string:))
            ?? URL(string: "https://esahubble.org/images/\(id)/")

        guard let primary = resolvedPrimary, let details = resolvedDetails else {
            return nil
        }

        return HubbleImage(
            id: id,
            title: title,
            credit: credit,
            dateCaptured: year,
            imageURL: primary,
            fallbackImageURL: resolvedFallback,
            detailsURL: details,
            width: width,
            height: height,
            summary: description,
            objects: objects,
            objectType: objectType,
            constellation: constellation,
            categories: categories
        )
    }
}

public struct WallpaperCatalog: Codable, Equatable, Sendable {
    public let version: Int
    public let generatedAt: String
    public let count: Int
    public let categories: [CatalogCategory]
    public let wallpapers: [CatalogWallpaper]

    public init(
        version: Int = 1,
        generatedAt: String = "",
        count: Int,
        categories: [CatalogCategory],
        wallpapers: [CatalogWallpaper]
    ) {
        self.version = version
        self.generatedAt = generatedAt
        self.count = count
        self.categories = categories
        self.wallpapers = wallpapers
    }
}

public struct WallpaperSearchResponse: Codable, Equatable, Sendable {
    public let query: String
    public let category: String?
    public let provider: String
    public let latencyMs: Int?
    public let noMatch: Bool?
    public let total: Int
    public let results: [CatalogWallpaper]

    public init(
        query: String,
        category: String? = nil,
        provider: String,
        latencyMs: Int? = nil,
        noMatch: Bool? = nil,
        total: Int,
        results: [CatalogWallpaper]
    ) {
        self.query = query
        self.category = category
        self.provider = provider
        self.latencyMs = latencyMs
        self.noMatch = noMatch
        self.total = total
        self.results = results
    }
}

public enum SpaceWallDeepLink {
    /// Extracts a validated Hubble archive ID from `spacewall://w/<id>`, `spacewall://wallpaper/<id>`,
    /// `https://spacewall.app/w/<id>`, or `https://esahubble.org/images/<id>/`.
    public static func wallpaperID(from url: URL) -> String? {
        let scheme = url.scheme?.lowercased() ?? ""
        let host = url.host?.lowercased() ?? ""
        let segments = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }

        let candidate: String?
        if scheme == "spacewall" {
            if host == "w" || host == "wallpaper" {
                candidate = segments.first
            } else if segments.count >= 2 && (segments[0].lowercased() == "w" || segments[0].lowercased() == "wallpaper") {
                candidate = segments[1]
            } else if !host.isEmpty && segments.isEmpty {
                candidate = host
            } else {
                candidate = nil
            }
        } else if (scheme == "https" || scheme == "http"),
                  (host == "spacewall.app" || host == "www.spacewall.app"),
                  segments.count >= 2,
                  segments[0].lowercased() == "w" {
            candidate = segments[1]
        } else if (scheme == "https" || scheme == "http"),
                  (host == "esahubble.org" || host == "www.esahubble.org"),
                  segments.count >= 2,
                  segments[0].lowercased() == "images" {
            candidate = segments[1]
        } else {
            candidate = nil
        }

        guard let candidate, isSafeArchiveID(candidate) else {
            return nil
        }
        return candidate
    }

    /// Extracts a Hubble archive ID from a pasted Space Wall / ESA URL or a bare Hubble archive ID like `heic2007a`.
    public static func extractDirectID(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let url = URL(string: trimmed), let fromURL = wallpaperID(from: url) {
            return fromURL
        }

        let lower = trimmed.lowercased()
        let prefixes = ["heic", "potw", "potm", "opo", "ann", "stsci-h-p", "hubble"]
        if prefixes.contains(where: { lower.hasPrefix($0) }),
           trimmed.count >= 6,
           isSafeArchiveID(trimmed) {
            return trimmed
        }
        return nil
    }

    public static func isSafeArchiveID(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= 48 else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        return id.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
}
