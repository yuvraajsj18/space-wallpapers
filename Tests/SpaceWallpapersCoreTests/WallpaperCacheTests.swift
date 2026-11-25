import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import SpaceWallpapersCore

@Suite("WallpaperCache Validation & Pruning")
struct WallpaperCacheTests {
    @Test("Saves valid widescreen JPEG/PNG with unique filenames and rejects truncated (including fake-EOI), undersized, portrait, or corrupt files")
    func savesUniqueValidatedImagesAndRejectsTruncated() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpaceWallpapersTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let cache = WallpaperCache(directoryURL: tempDir.appendingPathComponent("cache", isDirectory: true))

        let validJPEG = try makeImageData(width: 1920, height: 1080, uti: "public.jpeg")
        let jpegFile = tempDir.appendingPathComponent("valid.jpg")
        try validJPEG.write(to: jpegFile)

        let saved1 = try cache.saveValidatedImage(fromFile: jpegFile, imageID: "potw2050a")
        let saved2 = try cache.saveValidatedImage(fromFile: jpegFile, imageID: "potw2050a")

        #expect(saved1.fileURL != saved2.fileURL)
        #expect(saved1.width == 1920)
        #expect(saved1.height == 1080)
        #expect(saved1.fileURL.pathExtension == "jpg")
        #expect(saved1.contentHash == saved2.contentHash)
        #expect(saved1.contentHash.count == 64)

        // Case 1: Truncated JPEG keeping a valid SOF dimension header (no EOI).
        let truncatedFile = tempDir.appendingPathComponent("truncated.jpg")
        try validJPEG.prefix(1024).write(to: truncatedFile)
        #expect(throws: WallpaperCacheError.self) {
            try cache.saveValidatedImage(fromFile: truncatedFile, imageID: "TRUNCATED")
        }

        // Case 2: 25%-truncated JPEG with an appended EOI (0xFF 0xD9) marker must also be rejected.
        var truncatedWithEOI = Data(validJPEG.prefix(validJPEG.count / 4))
        truncatedWithEOI.append(contentsOf: [0xFF, 0xD9])
        let truncatedEOIFile = tempDir.appendingPathComponent("truncated-eoi.jpg")
        try truncatedWithEOI.write(to: truncatedEOIFile)
        #expect(throws: WallpaperCacheError.self) {
            try cache.saveValidatedImage(fromFile: truncatedEOIFile, imageID: "TRUNCATED_EOI")
        }

        let smallFile = tempDir.appendingPathComponent("small.png")
        try makeImageData(width: 1280, height: 720, uti: "public.png").write(to: smallFile)
        #expect(throws: WallpaperCacheError.self) {
            try cache.saveValidatedImage(fromFile: smallFile, imageID: "SMALL")
        }

        let squareFile = tempDir.appendingPathComponent("square.png")
        try makeImageData(width: 2000, height: 2000, uti: "public.png").write(to: squareFile)
        #expect(throws: WallpaperCacheError.self) {
            try cache.saveValidatedImage(fromFile: squareFile, imageID: "SQUARE")
        }

        let corruptFile = tempDir.appendingPathComponent("corrupt.jpg")
        try Data("not an image".utf8).write(to: corruptFile)
        #expect(throws: WallpaperCacheError.self) {
            try cache.saveValidatedImage(fromFile: corruptFile, imageID: "CORRUPT")
        }
    }

    @Test("Prunes older files while always preserving protected active wallpaper URLs")
    func prunesOldWallpapersKeepingProtected() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpaceWallpapersPrune-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let cache = WallpaperCache(directoryURL: tempDir.appendingPathComponent("cache", isDirectory: true))
        let srcFile = tempDir.appendingPathComponent("src.png")
        try makeImageData(width: 1920, height: 1080, uti: "public.png").write(to: srcFile)

        var urls: [URL] = []
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
        for idx in 0..<5 {
            let saved = try cache.saveValidatedImage(fromFile: srcFile, imageID: "IMG_\(idx)")
            let modDate = baseDate.addingTimeInterval(Double(idx) * 60)
            try FileManager.default.setAttributes([.modificationDate: modDate], ofItemAtPath: saved.fileURL.path)
            urls.append(saved.fileURL)
        }

        let protected: Set<URL> = [urls[0]]
        cache.pruneOldWallpapers(keeping: protected, maxRetained: 2)

        #expect(FileManager.default.fileExists(atPath: urls[0].path))
        #expect(FileManager.default.fileExists(atPath: urls[4].path))
        #expect(!FileManager.default.fileExists(atPath: urls[1].path))
        #expect(!FileManager.default.fileExists(atPath: urls[2].path))
    }

    private func makeImageData(width: Int, height: Int, uti: String) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw WallpaperCacheError.invalidImageData
        }
        for band in 0..<24 {
            let shade = CGFloat(band) / 24.0
            ctx.setFillColor(red: shade, green: 1.0 - shade, blue: 0.4, alpha: 1.0)
            ctx.fill(CGRect(x: 0, y: band * (height / 24), width: width, height: height / 24 + 1))
        }
        guard let cgImage = ctx.makeImage() else {
            throw WallpaperCacheError.invalidImageData
        }

        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutableData, uti as CFString, 1, nil) else {
            throw WallpaperCacheError.invalidImageData
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw WallpaperCacheError.invalidImageData
        }
        return mutableData as Data
    }
}
