import CoreTransferable
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import SpaceWallpapersCore

@Suite("Sharing wallpapers")
struct SharedWallpaperTests {
    @Test("X drafts preserve punctuation and link to the selected public wallpaper")
    func postOnX() throws {
        func draft(_ id: String, title: String) -> URL? {
            HubbleImage(
                id: id, title: title, credit: "ESA/Hubble", dateCaptured: nil,
                imageURL: URL(fileURLWithPath: "/private/wallpaper.jpg"),
                detailsURL: URL(string: "https://esahubble.org/")!
            ).xPostURL
        }
        let name = "M51 + NGC 5195 & stars #1 — 50% brighter?"
        let url = try #require(draft("heic0506a", title: name))
        #expect(url.absoluteString.hasPrefix("https://x.com/intent/tweet?"))
        #expect(!url.absoluteString.contains("private"))
        #expect(!url.absoluteString.contains("+"))
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.count == 2)
        #expect(items.first { $0.name == "text" }?.value?.contains(name) == true)
        #expect(items.first { $0.name == "url" }?.value ==
            "https://spacewall.app/w/heic0506a?utm_source=x&utm_medium=social&utm_campaign=wallpaper&utm_content=desktop")
        #expect(draft("../bad?url=other", title: name) == nil)
        let longTitle = try #require(draft("abc", title: String(repeating: "z", count: 300)))
        #expect(!longTitle.absoluteString.contains("zzzz"))
    }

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
