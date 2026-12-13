import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// Share the original image bytes without exposing a local path as a link.
public struct SharedWallpaper: Transferable {
    private let fileURL: URL
    private let fileName: String

    public init(image: HubbleImage, fileURL: URL) {
        self.fileURL = fileURL
        self.fileName = "\(FavoritesLibrary.exportBaseName(for: image)).\(fileURL.pathExtension)"
    }

    public static var transferRepresentation: some TransferRepresentation {
        representation(for: .jpeg)
        representation(for: .png)
        representation(for: .webP)
    }

    private static func representation(for type: UTType) -> some TransferRepresentation<SharedWallpaper> {
        FileRepresentation(exportedContentType: type) { (wallpaper: SharedWallpaper) in
            guard FileManager.default.isReadableFile(atPath: wallpaper.fileURL.path) else {
                throw FavoritesError.fileMissing
            }
            return SentTransferredFile(wallpaper.fileURL)
        }
        .exportingCondition { UTType(filenameExtension: $0.fileURL.pathExtension) == type }
        .suggestedFileName { $0.fileName }
    }
}

extension HubbleImage {
    /// Only public archive metadata goes to the composer. The user decides whether to post.
    public var xPostURL: URL? {
        guard id.wholeMatch(of: /[A-Za-z0-9_-]{1,48}/) != nil else { return nil }
        let link = "https://spacewall.app/w/\(id)?utm_source=x&utm_medium=social&utm_campaign=wallpaper&utm_content=desktop"
        let name = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let heading = (1...90).contains(name.unicodeScalars.count) ? "“\(name)”\n\n" : ""
        var composer = URLComponents(string: "https://x.com/intent/tweet")!
        composer.queryItems = [
            URLQueryItem(name: "text", value: heading + "A Hubble wallpaper from Space Wall 🔭"),
            URLQueryItem(name: "url", value: link)
        ]
        // Form-style query parsers treat a literal plus as a space.
        composer.percentEncodedQuery = composer.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return composer.url
    }
}
