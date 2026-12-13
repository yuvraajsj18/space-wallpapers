import CoreTransferable
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import SpaceWallpapersCore

@Suite("Sharing wallpapers")
struct SharedWallpaperTests {
    @Test("Exports only the selected image in its original format", arguments: ["jpg", "png", "webp"])
    func shareImage(ext: String) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let image = HubbleImage(
            id: "heic1501a", title: "Eagle/Nebula", credit: "ESA/Hubble", dateCaptured: nil,
            imageURL: URL(string: "https://cdn.esahubble.org/archives/images/large/heic1501a.jpg")!,
            detailsURL: URL(string: "https://esahubble.org/images/heic1501a/")!
        )
        let source = root.appending(path: "heic1501a-12345678.\(ext)")
        let bytes = Data("original wallpaper".utf8)
        try bytes.write(to: source)
        let wallpaper = SharedWallpaper(image: image, fileURL: source)
        let type = try #require(UTType(filenameExtension: ext))
        let provider = NSItemProvider()
        provider.register(wallpaper)
        #expect(provider.registeredTypeIdentifiers == [type.identifier])
        #expect(provider.suggestedName == "Eagle Nebula (heic1501a).\(ext)")

        let received: Data = try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, error in
                continuation.resume(with: Result {
                    if let error { throw error }
                    return try Data(contentsOf: #require(url))
                })
            }
        }
        #expect(received == bytes)
        #expect(try Data(contentsOf: source) == bytes)
    }
}
