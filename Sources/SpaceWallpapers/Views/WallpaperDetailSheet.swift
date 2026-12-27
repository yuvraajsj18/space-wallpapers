import AppKit
import SpaceWallpapersCore
import SwiftUI

/// Identifiable wrapper so the Netflix-style Detail Sheet can inspect either a live HubbleImage or a CatalogWallpaper.
struct InspectableWallpaper: Identifiable, Equatable {
    let id: String
    let title: String
    let summary: String?
    let credit: String
    let year: String?
    let width: Int?
    let height: Int?
    let objects: [String]
    let objectType: String?
    let constellation: String?
    let categories: [String]
    let previewURL: URL?
    let localFileURL: URL?
    let detailsURL: URL
    let catalogWallpaper: CatalogWallpaper?
    let hubbleImage: HubbleImage?

    init(image: HubbleImage, localFileURL: URL?, catalogFallback: CatalogWallpaper? = nil) {
        let enriched = catalogFallback.map { image.enriched(from: $0) } ?? image
        self.id = enriched.id
        self.title = enriched.title
        self.summary = enriched.summary
        self.credit = enriched.credit
        self.year = enriched.dateCaptured
        self.width = enriched.width
        self.height = enriched.height
        self.objects = enriched.objects ?? []
        self.objectType = enriched.displayObjectType
        self.constellation = enriched.constellation
        self.categories = enriched.categories ?? []
        self.previewURL = catalogFallback?.thumbnailURL ?? enriched.fallbackImageURL ?? enriched.imageURL
        self.localFileURL = localFileURL
        self.detailsURL = enriched.detailsURL
        self.catalogWallpaper = catalogFallback
        self.hubbleImage = enriched
    }

    init(catalogItem: CatalogWallpaper, localFileURL: URL? = nil) {
        self.id = catalogItem.id
        self.title = catalogItem.title
        self.summary = catalogItem.description
        self.credit = catalogItem.credit
        self.year = catalogItem.year
        self.width = catalogItem.width
        self.height = catalogItem.height
        self.objects = catalogItem.objects ?? []
        self.objectType = catalogItem.displayObjectType
        self.constellation = catalogItem.constellation
        self.categories = catalogItem.categories ?? []
        self.previewURL = catalogItem.src.flatMap(URL.init(string:)) ?? catalogItem.thumbnailURL
        self.localFileURL = localFileURL
        self.detailsURL = catalogItem.detailsUrl.flatMap(URL.init(string:))
            ?? URL(string: "https://esahubble.org/images/\(catalogItem.id)/")!
        self.catalogWallpaper = catalogItem
        self.hubbleImage = catalogItem.toHubbleImage()
    }

    var resolutionLabel: String? {
        guard let width, let height, width > 0, height > 0 else { return nil }
        return "\(width) × \(height)"
    }

    var qualityBadge: String? {
        guard let width, let height, width > 0, height > 0 else { return nil }
        if width >= 3840 || height >= 2160 { return "4K UHD" }
        if width >= 2560 || height >= 1440 { return "QHD" }
        return "HD"
    }
}

/// Netflix-style "More Info" modal (modeled on Mobbin Netflix detail modal) displaying full object details,
/// galaxy name, constellation, description, and official ESA/Hubble link.
struct WallpaperDetailSheet: View {
    let item: InspectableWallpaper
    let store: WallpaperStore
    let onDownloadSuccess: (URL) -> Void

    @Environment(\.dismiss) private var dismiss

    private var isCurrent: Bool {
        store.currentImage?.id.caseInsensitiveCompare(item.id) == .orderedSame
    }

    private var isFavorite: Bool {
        store.favorites.contains { $0.id.caseInsensitiveCompare(item.id) == .orderedSame }
    }

    private var matchPercent: Int? {
        if let cat = item.catalogWallpaper {
            return store.matchPercentage(for: cat)
        }
        if let img = item.hubbleImage {
            return store.matchPercentage(for: img)
        }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Full-bleed modal hero image with Netflix bottom fade
                ZStack(alignment: .bottomLeading) {
                    heroVisual
                        .frame(height: 300)
                        .frame(maxWidth: .infinity)
                        .clipped()

                    LinearGradient(
                        colors: [
                            Color.black.opacity(0.15),
                            Color.black.opacity(0.35),
                            CeisiumTheme.cinemaSurface
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )

                    // Top-right close button (exact Netflix circle X)
                    VStack {
                        HStack {
                            Spacer()
                            Button {
                                dismiss()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 32, height: 32)
                                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.68)))
                            }
                            .buttonStyle(.plain)
                            .keyboardShortcut(.escape, modifiers: [])
                        }
                        Spacer()
                    }
                    .padding(14)

                    // Bottom-left Title & Netflix action buttons
                    VStack(alignment: .leading, spacing: 12) {
                        if let primaryObj = item.objects.first {
                            Text(primaryObj.uppercased())
                                .font(.system(size: 11, weight: .bold))
                                .tracking(1.0)
                                .foregroundStyle(CeisiumTheme.copperGlow)
                        }

                        Text(item.title)
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)

                        HStack(spacing: 10) {
                            if isCurrent {
                                HStack(spacing: 6) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(CeisiumTheme.matchGreen)
                                    Text("On Desktop")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.white)
                                }
                                .padding(.horizontal, 14)
                                .frame(height: 36)
                                .background(RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous).fill(Color.white.opacity(0.14)))
                            } else {
                                Button {
                                    applyThisWallpaper()
                                } label: {
                                    HStack(spacing: 6) {
                                        if store.isLoading {
                                            ProgressView().controlSize(.small)
                                        } else {
                                            Image(systemName: "sparkles")
                                        }
                                        Text(store.isLoading ? "Applying…" : "Set as Wallpaper")
                                    }
                                }
                                .buttonStyle(NetflixWhitePillButtonStyle())
                                .disabled(store.isLoading)
                            }

                            if isCurrent && store.currentLocalFileURL != nil {
                                Button {
                                    store.toggleCurrentFavorite()
                                } label: {
                                    Image(systemName: isFavorite ? "heart.fill" : "plus")
                                }
                                .buttonStyle(NetflixCircleIconButtonStyle(isActive: isFavorite, activeColor: CeisiumTheme.destructive))
                                .help(isFavorite ? "Remove from My List" : "Add to My List")

                                Button {
                                    if let url = store.downloadCurrentWallpaper() {
                                        onDownloadSuccess(url)
                                    }
                                } label: {
                                    Image(systemName: "arrow.down.to.line")
                                }
                                .buttonStyle(NetflixCircleIconButtonStyle())
                                .help("Download full resolution")

                                if let img = store.currentImage, let fileURL = store.currentLocalFileURL {
                                    WallpaperShareLink(image: img, fileURL: fileURL)
                                        .labelStyle(.iconOnly)
                                        .buttonStyle(NetflixCircleIconButtonStyle())
                                }
                            } else if let fav = store.favorites.first(where: { $0.id.caseInsensitiveCompare(item.id) == .orderedSame }) {
                                Button {
                                    if let url = store.downloadFavorite(fav) {
                                        onDownloadSuccess(url)
                                    }
                                } label: {
                                    Image(systemName: "arrow.down.to.line")
                                }
                                .buttonStyle(NetflixCircleIconButtonStyle())
                                .help("Download full resolution")
                            }

                            if let hubble = item.hubbleImage, let xURL = hubble.xPostURL {
                                Link(destination: xURL) {
                                    HStack(spacing: 5) {
                                        Text("Post on X")
                                        Image(systemName: "arrow.up.right")
                                            .font(.system(size: 10.5, weight: .bold))
                                    }
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .frame(height: 36)
                                    .background(
                                        RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                                            .fill(Color.white.opacity(0.14))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 18)
                }

                // Two-column Netflix detail body (left: match + year + description, right: Object / Type / Constellation / Credit / Official ESA link)
                HStack(alignment: .top, spacing: 26) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            if let matchPercent {
                                Text("\(matchPercent)% Match")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(CeisiumTheme.matchGreen)
                            }
                            if let year = item.year, !year.isEmpty {
                                Text(year)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(CeisiumTheme.cinemaMuted)
                                    .monospacedDigit()
                            }
                            if let badge = item.qualityBadge {
                                Text(badge)
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(CeisiumTheme.cinemaForeground)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.32), lineWidth: 1)
                                    )
                            }
                            if let res = item.resolutionLabel {
                                Text(res)
                                    .font(.system(size: 12))
                                    .foregroundStyle(CeisiumTheme.cinemaMuted)
                                    .monospacedDigit()
                            }
                        }

                        if let summary = item.summary, !summary.isEmpty {
                            Text(summary)
                                .font(.system(size: 13.5))
                                .lineSpacing(4)
                                .foregroundStyle(CeisiumTheme.cinemaForeground.opacity(0.92))
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text("Verified full-resolution Hubble Space Telescope observation from the official ESA/Hubble archive.")
                                .font(.system(size: 13.5))
                                .lineSpacing(4)
                                .foregroundStyle(CeisiumTheme.cinemaMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if let localURL = item.localFileURL {
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([localURL])
                            } label: {
                                Label("Reveal cached file in Finder", systemImage: "folder")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(CeisiumTheme.cinemaMuted)
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 4)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 10) {
                        if !item.objects.isEmpty {
                            metadataField(label: "Object", value: item.objects.joined(separator: ", "))
                        }
                        if let objectType = item.objectType, !objectType.isEmpty {
                            metadataField(label: "Type", value: objectType)
                        }
                        if let constellation = item.constellation, !constellation.isEmpty {
                            metadataField(label: "Constellation", value: constellation)
                        }
                        if !item.categories.isEmpty {
                            metadataField(label: "Categories", value: item.categories.joined(separator: ", "))
                        }
                        metadataField(label: "Archive ID", value: item.id)
                        metadataField(label: "Credit", value: item.credit)

                        Divider().overlay(CeisiumTheme.cinemaBorder).padding(.vertical, 2)

                        Link(destination: item.detailsURL) {
                            HStack(spacing: 5) {
                                Text("Open official ESA/Hubble page")
                                    .font(.system(size: 12.5, weight: .semibold))
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 11, weight: .bold))
                            }
                            .foregroundStyle(CeisiumTheme.copperGlow)
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(width: 224, alignment: .leading)
                }
                .padding(24)
            }
        }
        .frame(width: 680, height: 540)
        .background(CeisiumTheme.cinemaSurface)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var heroVisual: some View {
        if let localFileURL = item.localFileURL {
            ThumbnailImage(url: localFileURL, maxPixelSize: 1280)
        } else {
            RemoteThumbnailImage(url: item.previewURL, maxPixelSize: 1000)
        }
    }

    private func metadataField(label: String, value: String) -> some View {
        (
            Text("\(label): ")
                .foregroundStyle(CeisiumTheme.cinemaMuted)
                .font(.system(size: 12))
            +
            Text(value)
                .foregroundStyle(CeisiumTheme.cinemaForeground.opacity(0.92))
                .font(.system(size: 12, weight: .medium))
        )
        .fixedSize(horizontal: false, vertical: true)
    }

    private func applyThisWallpaper() {
        if let catalogItem = item.catalogWallpaper {
            store.applyCatalogWallpaper(catalogItem)
        } else {
            store.applyWallpaper(id: item.id)
        }
        dismiss()
    }
}
