import Foundation

public protocol WallpaperCatalogFetching: Sendable {
    func loadCachedCatalog() -> WallpaperCatalog?
    func fetchCatalog(forceRefresh: Bool) async throws -> WallpaperCatalog
    func searchRemote(query: String, category: String?, limit: Int) async throws -> WallpaperSearchResponse
}

public final class CatalogService: WallpaperCatalogFetching, @unchecked Sendable {
    public static let defaultBaseURL = URL(string: "https://spacewall.app")!

    private let baseURL: URL
    private let session: URLSession
    private let cacheDirectory: URL

    public init(
        baseURL: URL = CatalogService.defaultBaseURL,
        session: URLSession = .shared,
        cacheDirectory: URL? = nil
    ) {
        self.baseURL = baseURL
        self.session = session
        if let cacheDirectory {
            self.cacheDirectory = cacheDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.cacheDirectory = appSupport.appendingPathComponent("SpaceWallpapers", isDirectory: true)
        }
    }

    private var catalogFileURL: URL {
        cacheDirectory.appendingPathComponent("catalog.json")
    }

    private var etagFileURL: URL {
        cacheDirectory.appendingPathComponent("catalog.etag")
    }

    public func loadCachedCatalog() -> WallpaperCatalog? {
        guard let data = try? Data(contentsOf: catalogFileURL) else { return nil }
        return try? JSONDecoder().decode(WallpaperCatalog.self, from: data)
    }

    public func fetchCatalog(forceRefresh: Bool = false) async throws -> WallpaperCatalog {
        let cached = loadCachedCatalog()
        let cachedETag = forceRefresh ? nil : (try? String(contentsOf: etagFileURL, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let url = baseURL.appendingPathComponent("api/catalog.json")
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("SpaceWallpapers/1.5 (macOS)", forHTTPHeaderField: "User-Agent")
        if let cachedETag, !cachedETag.isEmpty {
            request.setValue(cachedETag, forHTTPHeaderField: "If-None-Match")
        }

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                if let cached { return cached }
                throw HubbleAPIError.invalidResponse
            }
            if http.statusCode == 304, let cached {
                return cached
            }
            guard (200..<300).contains(http.statusCode) else {
                if let cached { return cached }
                throw HubbleAPIError.httpStatus(http.statusCode)
            }

            let decoded = try JSONDecoder().decode(WallpaperCatalog.self, from: data)
            try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            try? data.write(to: catalogFileURL, options: .atomic)
            if let etag = http.value(forHTTPHeaderField: "ETag"), !etag.isEmpty {
                try? etag.write(to: etagFileURL, atomically: true, encoding: .utf8)
            }
            return decoded
        } catch {
            if let cached {
                return cached
            }
            throw error
        }
    }

    public func searchRemote(
        query: String,
        category: String? = nil,
        limit: Int = 24
    ) async throws -> WallpaperSearchResponse {
        var components = URLComponents(url: baseURL.appendingPathComponent("api/search"), resolvingAgainstBaseURL: false)
        var items: [URLQueryItem] = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: String(max(1, min(48, limit))))
        ]
        if let category, !category.isEmpty {
            items.append(URLQueryItem(name: "category", value: category))
        }
        components?.queryItems = items

        guard let url = components?.url else {
            throw HubbleAPIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("SpaceWallpapers/1.5 (macOS)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw HubbleAPIError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw HubbleAPIError.httpStatus(http.statusCode)
        }
        return try JSONDecoder().decode(WallpaperSearchResponse.self, from: data)
    }

    /// Fast, offline in-memory scoring over the cached catalog (exact ID/object > title > constellation/category > description).
    public static func searchLocally(
        in wallpapers: [CatalogWallpaper],
        query: String,
        category: String? = nil,
        limit: Int = 36
    ) -> [CatalogWallpaper] {
        let catLower = category?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let filtered: [CatalogWallpaper]
        if catLower.isEmpty {
            filtered = wallpapers
        } else {
            filtered = wallpapers.filter { item in
                (item.categories ?? []).contains { $0.lowercased() == catLower }
            }
        }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return Array(filtered.prefix(limit))
        }

        let lower = trimmed.lowercased()
        let directID = SpaceWallDeepLink.extractDirectID(from: trimmed)?.lowercased()
        let rawTokens = lower.split(whereSeparator: \.isWhitespace).map(String.init)
        let tokens = rawTokens.filter { $0.count >= 2 || $0.allSatisfy(\.isNumber) }
        let activeTokens = tokens.isEmpty ? [lower] : tokens

        var scored: [(item: CatalogWallpaper, score: Int)] = []
        scored.reserveCapacity(min(filtered.count, 128))

        for item in filtered {
            let idL = item.id.lowercased()
            if let directID, idL == directID {
                scored.append((item, 1000))
                continue
            }

            let titleL = item.title.lowercased()
            let objsL = (item.objects ?? []).joined(separator: " ").lowercased()
            let catsL = (item.categories ?? []).joined(separator: " ").lowercased()
            let constL = (item.constellation ?? "").lowercased()
            let typeL = (item.objectType ?? "").lowercased()
            let descL = (item.description ?? "").lowercased()
            let yearL = (item.year ?? "").lowercased()

            var score = 0
            if idL == lower { score += 1000 }
            if titleL == lower { score += 500 }
            else if titleL.contains(lower) { score += 220 }
            if objsL.contains(lower) { score += 260 }
            if constL == lower { score += 180 }
            if catsL.contains(lower) { score += 140 }
            if descL.contains(lower) { score += 90 }

            var matchedTokens = 0
            for token in activeTokens {
                var tokenScore = 0
                if idL.contains(token) { tokenScore = max(tokenScore, 90) }
                if objsL.contains(token) { tokenScore = max(tokenScore, 85) }
                if titleL.contains(token) { tokenScore = max(tokenScore, 75) }
                if constL.contains(token) { tokenScore = max(tokenScore, 60) }
                if catsL.contains(token) { tokenScore = max(tokenScore, 55) }
                if typeL.contains(token) { tokenScore = max(tokenScore, 45) }
                if yearL == token { tokenScore = max(tokenScore, 40) }
                if descL.contains(token) { tokenScore = max(tokenScore, 28) }
                if tokenScore > 0 {
                    matchedTokens += 1
                    score += tokenScore
                }
            }

            if matchedTokens > 0 && score > 0 {
                if activeTokens.count > 1 && matchedTokens == activeTokens.count {
                    score += 80
                }
                scored.append((item, score))
            }
        }

        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            let lp = (lhs.item.width ?? 0) * (lhs.item.height ?? 0)
            let rp = (rhs.item.width ?? 0) * (rhs.item.height ?? 0)
            return lp > rp
        }

        return Array(scored.prefix(limit).map(\.item))
    }
}
