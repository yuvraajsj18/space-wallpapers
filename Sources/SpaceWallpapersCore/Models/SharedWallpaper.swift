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
