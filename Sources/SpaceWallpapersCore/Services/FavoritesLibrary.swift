import Foundation

/// A wallpaper the user saved. The file lives in the favorites folder, which the cache pruner never touches.
public struct FavoriteWallpaper: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let image: HubbleImage
    public let fileName: String
    public let contentHash: String?
    public let savedAt: Date

    public var id: String { image.id }

    public init(image: HubbleImage, fileName: String, contentHash: String?, savedAt: Date) {
        self.image = image
        self.fileName = fileName
        self.contentHash = contentHash
        self.savedAt = savedAt
    }
}

public enum FavoritesError: LocalizedError, Sendable {
    case noCurrentWallpaper
    case fileMissing
    case notFound

    public var errorDescription: String? {
        switch self {
        case .noCurrentWallpaper:
            return "There is no wallpaper to save yet."
        case .fileMissing:
            return "The saved wallpaper file is missing. Remove it from Favorites and save it again."
        case .notFound:
            return "That wallpaper is no longer in Favorites."
        }
    }
}

public struct FavoritesLibrary: Sendable {
    public let directoryURL: URL

    public init(directoryURL: URL = FavoritesLibrary.defaultDirectoryURL()) {
        self.directoryURL = directoryURL
    }

    public static func defaultDirectoryURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport
            .appendingPathComponent("SpaceWallpapers", isDirectory: true)
            .appendingPathComponent("Favorites", isDirectory: true)
    }

    private var indexURL: URL {
        directoryURL.appendingPathComponent("favorites.json", isDirectory: false)
    }

    public func fileURL(for favorite: FavoriteWallpaper) -> URL {
        directoryURL.appendingPathComponent(favorite.fileName, isDirectory: false)
    }

    /// Loads the saved list, newest first, dropping entries whose file was deleted outside the app.
    public func load() -> [FavoriteWallpaper] {
        guard let data = try? Data(contentsOf: indexURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let entries = try? decoder.decode([FavoriteWallpaper].self, from: data) else { return [] }
        return entries.filter { FileManager.default.fileExists(atPath: fileURL(for: $0).path) }
    }

    public func save(_ favorites: [FavoriteWallpaper]) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(favorites)
        try data.write(to: indexURL, options: .atomic)
    }

    /// Copies a wallpaper file into the favorites folder and returns its new entry.
    public func addFile(at sourceURL: URL, image: HubbleImage, contentHash: String?, savedAt: Date) throws -> FavoriteWallpaper {
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw FavoritesError.fileMissing
        }
        let fm = FileManager.default
        try fm.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let ext = sourceURL.pathExtension.isEmpty ? "jpg" : sourceURL.pathExtension.lowercased()
        let fileName = "\(Self.sanitizedComponent(image.id)).\(ext)"
        let destination = directoryURL.appendingPathComponent(fileName, isDirectory: false)
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        try fm.copyItem(at: sourceURL, to: destination)
        return FavoriteWallpaper(image: image, fileName: fileName, contentHash: contentHash, savedAt: savedAt)
    }

    public func removeFile(for favorite: FavoriteWallpaper) {
        try? FileManager.default.removeItem(at: fileURL(for: favorite))
    }

    /// Copies a wallpaper into `directory` under a readable name such as
    /// "Pillars of Creation (heic1501a).jpg", adding " 2", " 3"… instead of overwriting.
    public static func exportCopy(of sourceURL: URL, image: HubbleImage, to directory: URL) throws -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: sourceURL.path) else {
            throw FavoritesError.fileMissing
        }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let ext = sourceURL.pathExtension.isEmpty ? "jpg" : sourceURL.pathExtension.lowercased()
        let base = exportBaseName(for: image)

        var candidate = directory.appendingPathComponent("\(base).\(ext)", isDirectory: false)
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(base) \(counter).\(ext)", isDirectory: false)
            counter += 1
        }
        try fm.copyItem(at: sourceURL, to: candidate)
        return candidate
    }

    static func exportBaseName(for image: HubbleImage) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters).union(.newlines)
        var title = image.title.unicodeScalars
            .map { forbidden.contains($0) ? " " : String($0) }
            .joined()
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if title.count > 80 {
            title = String(title.prefix(80)).trimmingCharacters(in: .whitespaces)
        }
        let id = sanitizedComponent(image.id)
        return title.isEmpty ? "Hubble \(id)" : "\(title) (\(id))"
    }

    static func sanitizedComponent(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let result = String(cleaned).prefix(48)
        return result.isEmpty ? "hubble" : String(result)
    }
}
