import Foundation

public struct HubbleImage: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let credit: String
    public let dateCaptured: String?
    public let imageURL: URL
    public let fallbackImageURL: URL?
    public let detailsURL: URL
    public let width: Int?
    public let height: Int?

    public init(
        id: String,
        title: String,
        credit: String,
        dateCaptured: String?,
        imageURL: URL,
        fallbackImageURL: URL? = nil,
        detailsURL: URL,
        width: Int? = nil,
        height: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.credit = credit
        self.dateCaptured = dateCaptured
        self.imageURL = imageURL
        self.fallbackImageURL = fallbackImageURL
        self.detailsURL = detailsURL
        self.width = width
        self.height = height
    }

    /// Estimated pixel count retained after aspect-fill cropping to `targetAspect` (width / height).
    public func usablePixels(forDisplayAspect targetAspect: Double = 16.0 / 9.0) -> Int {
        guard let width, let height, width > 0, height > 0 else { return 0 }
        let imageAspect = Double(width) / Double(height)
        if imageAspect >= targetAspect {
            let croppedWidth = Double(height) * targetAspect
            return Int(croppedWidth * Double(height))
        } else {
            let croppedHeight = Double(width) / targetAspect
            return Int(Double(width) * croppedHeight)
        }
    }

    public func isHighResolutionPriority(forDisplayAspect targetAspect: Double = 16.0 / 9.0) -> Bool {
        // >= 2560x1440 (QHD) retained pixels after cropping to the target display aspect.
        usablePixels(forDisplayAspect: targetAspect) >= 2560 * 1440
    }

    public var resolutionLabel: String? {
        guard let width, let height, width > 0, height > 0 else { return nil }
        return "\(width) × \(height)"
    }
}
