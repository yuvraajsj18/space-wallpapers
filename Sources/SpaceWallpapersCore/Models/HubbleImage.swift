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
    public let summary: String?
    public let objects: [String]?
    public let objectType: String?
    public let constellation: String?
    public let categories: [String]?

    public init(
        id: String,
        title: String,
        credit: String,
        dateCaptured: String?,
        imageURL: URL,
        fallbackImageURL: URL? = nil,
        detailsURL: URL,
        width: Int? = nil,
        height: Int? = nil,
        summary: String? = nil,
        objects: [String]? = nil,
        objectType: String? = nil,
        constellation: String? = nil,
        categories: [String]? = nil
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
        self.summary = summary
        self.objects = objects
        self.objectType = objectType
        self.constellation = constellation
        self.categories = categories
    }

    public func enriched(from catalogItem: CatalogWallpaper) -> HubbleImage {
        HubbleImage(
            id: id,
            title: title.isEmpty ? catalogItem.title : title,
            credit: credit.isEmpty ? catalogItem.credit : credit,
            dateCaptured: dateCaptured ?? catalogItem.year,
            imageURL: imageURL,
            fallbackImageURL: fallbackImageURL,
            detailsURL: detailsURL,
            width: width ?? catalogItem.width,
            height: height ?? catalogItem.height,
            summary: (summary?.isEmpty == false ? summary : nil) ?? catalogItem.description,
            objects: (objects?.isEmpty == false ? objects : nil) ?? catalogItem.objects,
            objectType: (objectType?.isEmpty == false ? objectType : nil) ?? catalogItem.objectType,
            constellation: (constellation?.isEmpty == false ? constellation : nil) ?? catalogItem.constellation,
            categories: (categories?.isEmpty == false ? categories : nil) ?? catalogItem.categories
        )
    }

    public var primaryObjectName: String? {
        if let first = objects?.first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            return first
        }
        return nil
    }

    public var qualityBadge: String? {
        guard let width, let height, width > 0, height > 0 else { return nil }
        if width >= 3840 || height >= 2160 { return "4K UHD" }
        if width >= 2560 || height >= 1440 { return "QHD" }
        return "HD"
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
