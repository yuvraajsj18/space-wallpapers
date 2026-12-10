import CryptoKit
import Foundation
import ImageIO

public enum WallpaperCacheError: LocalizedError, Sendable {
    case invalidImageData
    case truncatedImageData
    case imageTooSmall(width: Int, height: Int)
    case unsuitableAspectRatio(width: Int, height: Int)

    public var errorDescription: String? {
        switch self {
        case .invalidImageData:
            return "Downloaded file was not a valid image."
        case .truncatedImageData:
            return "Downloaded image was incomplete or corrupted."
        case .imageTooSmall(let width, let height):
            return "Image resolution (\(width)×\(height)) is below the HD wallpaper threshold."
        case .unsuitableAspectRatio(let width, let height):
            return "Image aspect ratio (\(width)×\(height)) is not suitable for a widescreen desktop."
        }
    }
}

public struct WallpaperCache: Sendable {
    public let directoryURL: URL
    public let minimumWidth: Int
    public let minimumHeight: Int
    public let minimumAspectRatio: Double
    public let maximumAspectRatio: Double

    public init(
        directoryURL: URL = WallpaperCache.defaultDirectoryURL(),
        minimumWidth: Int = 1920,
        minimumHeight: Int = 1080,
        minimumAspectRatio: Double = 1.1,
        maximumAspectRatio: Double = 2.6
    ) {
        self.directoryURL = directoryURL
        self.minimumWidth = minimumWidth
        self.minimumHeight = minimumHeight
        self.minimumAspectRatio = minimumAspectRatio
        self.maximumAspectRatio = maximumAspectRatio
    }

    public static func defaultDirectoryURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport
            .appendingPathComponent("SpaceWallpapers", isDirectory: true)
            .appendingPathComponent("Wallpapers", isDirectory: true)
    }

    public struct SavedWallpaper: Sendable {
        public let fileURL: URL
        public let width: Int
        public let height: Int
        public let contentHash: String
    }

    public func saveValidatedImage(fromFile sourceURL: URL, imageID: String) throws -> SavedWallpaper {
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            throw WallpaperCacheError.invalidImageData
        }

        guard width >= minimumWidth && height >= minimumHeight else {
            throw WallpaperCacheError.imageTooSmall(width: width, height: height)
        }

        let aspectRatio = Double(width) / Double(height)
        guard aspectRatio >= minimumAspectRatio && aspectRatio <= maximumAspectRatio else {
            throw WallpaperCacheError.unsuitableAspectRatio(width: width, height: height)
        }

        let uti = CGImageSourceGetType(source) as String?
        try Self.verifyImageIntegrity(source: source, fileURL: sourceURL, uti: uti)

        let hash = try Self.sha256Hex(ofFileAt: sourceURL)
        let fileExtension = Self.fileExtension(for: uti)
        let safeID = Self.sanitizedFilenameComponent(imageID)
        let uniqueSuffix = String(UUID().uuidString.prefix(8)).lowercased()
        let filename = "\(safeID)-\(uniqueSuffix).\(fileExtension)"

        let fm = FileManager.default
        try fm.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let destination = directoryURL.appendingPathComponent(filename, isDirectory: false)
        try fm.copyItem(at: sourceURL, to: destination)

        return SavedWallpaper(fileURL: destination, width: width, height: height, contentHash: hash)
    }

    /// Copies an already-validated file (such as a favorite) into the cache under a fresh unique name,
    /// so the applied wallpaper never points at a file the user can delete from Favorites.
    public func importValidatedFile(from sourceURL: URL, imageID: String) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let ext = sourceURL.pathExtension.isEmpty ? "jpg" : sourceURL.pathExtension.lowercased()
        let uniqueSuffix = String(UUID().uuidString.prefix(8)).lowercased()
        let destination = directoryURL.appendingPathComponent(
            "\(Self.sanitizedFilenameComponent(imageID))-\(uniqueSuffix).\(ext)",
            isDirectory: false
        )
        try fm.copyItem(at: sourceURL, to: destination)
        return destination
    }

    public func pruneOldWallpapers(keeping protectedURLs: Set<URL>, maxRetained: Int = 8) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        let protectedPaths = Set(protectedURLs.map { $0.standardizedFileURL.path })
        let files: [(url: URL, modified: Date)] = urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                  values.isRegularFile == true else {
                return nil
            }
            return (url, values.contentModificationDate ?? .distantPast)
        }
        .sorted { $0.modified > $1.modified }

        var retainedCount = 0
        for entry in files {
            let path = entry.url.standardizedFileURL.path
            if protectedPaths.contains(path) {
                retainedCount += 1
                continue
            }
            if retainedCount < maxRetained {
                retainedCount += 1
                continue
            }
            try? fm.removeItem(at: entry.url)
        }
    }

    private static func verifyImageIntegrity(source: CGImageSource, fileURL: URL, uti: String?) throws {
        guard CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else {
            throw WallpaperCacheError.truncatedImageData
        }

        if uti == "public.jpeg" {
            try JPEGIntegrityValidator.validate(fileURL: fileURL)
        } else if uti == "public.png" {
            try verifyPNGTrailer(fileURL: fileURL)
        }

        let decodeOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 512
        ]
        guard CGImageSourceCreateThumbnailAtIndex(source, 0, decodeOptions as CFDictionary) != nil else {
            throw WallpaperCacheError.truncatedImageData
        }
    }

    private static func verifyPNGTrailer(fileURL: URL) throws {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        let fileSize = try handle.seekToEnd()
        guard fileSize >= 16 else {
            throw WallpaperCacheError.truncatedImageData
        }

        let tailLength = min(fileSize, 64)
        try handle.seek(toOffset: fileSize - tailLength)
        guard let tail = try handle.read(upToCount: Int(tailLength)), !tail.isEmpty else {
            throw WallpaperCacheError.truncatedImageData
        }

        let iend = Data([0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82])
        guard tail.range(of: iend, options: .backwards) != nil else {
            throw WallpaperCacheError.truncatedImageData
        }
    }

    private static func sha256Hex(ofFileAt fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 256 * 1024), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func fileExtension(for uti: String?) -> String {
        switch uti {
        case "public.png":
            return "png"
        case "org.webmproject.webp":
            return "webp"
        default:
            return "jpg"
        }
    }

    private static func sanitizedFilenameComponent(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let result = String(cleaned).prefix(48)
        return result.isEmpty ? "hubble" : String(result)
    }
}
