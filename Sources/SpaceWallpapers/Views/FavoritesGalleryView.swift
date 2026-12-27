import AppKit
import ImageIO
import SpaceWallpapersCore
import SwiftUI

struct FavoritesGalleryView: View {
    let store: WallpaperStore
    var embedded: Bool = false
    var onInspect: ((FavoriteWallpaper) -> Void)? = nil

    @State private var downloadNotice: DownloadNotice?
    @State private var pendingRemoval: FavoriteWallpaper?

    private let columns = [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 14)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 12)

            Divider().overlay(CeisiumTheme.border)

            if store.favorites.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(store.favorites) { favorite in
                            FavoriteTile(
                                favorite: favorite,
                                fileURL: store.favoriteFileURL(favorite),
                                isCurrent: store.currentImage?.id == favorite.id,
                                onApply: { store.applyFavorite(favorite) },
                                onInspect: onInspect.map { handler in { handler(favorite) } },
                                onDownload: { download(favorite) },
                                onRemove: { pendingRemoval = favorite }
                            )
                        }
                    }
                    .padding(20)
                }
            }

            if let errorMessage = store.errorMessage {
                Divider().overlay(CeisiumTheme.border)
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(CeisiumTheme.destructive)
                    Text(errorMessage)
                        .foregroundStyle(CeisiumTheme.foreground)
                        .lineLimit(2)
                    Spacer()
                }
                .font(.system(size: 11.5))
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(CeisiumTheme.destructiveSurface)
            }
        }
        .frame(
            minWidth: embedded ? 0 : 520,
            idealWidth: embedded ? nil : 760,
            maxWidth: embedded ? .infinity : nil,
            minHeight: embedded ? 0 : 380,
            idealHeight: embedded ? nil : 560,
            maxHeight: embedded ? .infinity : nil
        )
        .background(CeisiumTheme.cinemaBackground)
        .tint(CeisiumTheme.copperGlow)
        .overlay(alignment: .bottom) {
            if let downloadNotice {
                DownloadToast(notice: downloadNotice) { self.downloadNotice = nil }
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.18), value: downloadNotice)
        .confirmationDialog(
            "Remove from Favorites?",
            isPresented: Binding(
                get: { pendingRemoval != nil },
                set: { if !$0 { pendingRemoval = nil } }
            ),
            presenting: pendingRemoval
        ) { favorite in
            Button("Remove", role: .destructive) {
                store.removeFavorite(favorite)
            }
            Button("Cancel", role: .cancel) {}
        } message: { favorite in
            Text("\"\(favorite.image.title)\" will be deleted from your saved wallpapers.")
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Favorites")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(CeisiumTheme.foreground)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(CeisiumTheme.mutedForeground)
            }
            Spacer()
            if let image = store.currentImage, store.currentLocalFileURL != nil {
                Button {
                    store.toggleCurrentFavorite()
                } label: {
                    Label(
                        store.isCurrentFavorite ? "Current is saved" : "Save current",
                        systemImage: store.isCurrentFavorite ? "heart.fill" : "heart"
                    )
                }
                .buttonStyle(CeisiumSecondaryButtonStyle())
                .disabled(store.isCurrentFavorite)
                .help(store.isCurrentFavorite ? "\(image.title) is already in Favorites" : "Save \(image.title)")
            }
        }
    }

    private var subtitle: String {
        switch store.favorites.count {
        case 0: return "Wallpapers you save show up here"
        case 1: return "1 saved wallpaper"
        default: return "\(store.favorites.count) saved wallpapers"
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "heart")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(CeisiumTheme.primary)
            Text("No favorites yet")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(CeisiumTheme.foreground)
            Text("Click the heart under any wallpaper to keep it here.\nYou can set it again whenever you like.")
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
                .foregroundStyle(CeisiumTheme.mutedForeground)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }

    private func download(_ favorite: FavoriteWallpaper) {
        if let url = store.downloadFavorite(favorite) {
            downloadNotice = DownloadNotice(url: url)
        }
    }
}

private struct FavoriteTile: View {
    let favorite: FavoriteWallpaper
    let fileURL: URL
    let isCurrent: Bool
    let onApply: () -> Void
    var onInspect: (() -> Void)? = nil
    let onDownload: () -> Void
    let onRemove: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ThumbnailImage(url: fileURL, maxPixelSize: 640)
                .aspectRatio(16.0 / 10.0, contentMode: .fit)
                .overlay(alignment: .topLeading) {
                    if isCurrent {
                        Text("On desktop")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(CeisiumTheme.primaryForeground)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.black.opacity(0.62)))
                            .padding(8)
                    }
                }
                .overlay {
                    if isHovering {
                        Color.black.opacity(0.42)
                            .overlay {
                                HStack(spacing: 8) {
                                    if !isCurrent {
                                        Button(action: onApply) {
                                            Label("Set", systemImage: "sparkles")
                                        }
                                        .buttonStyle(NetflixWhitePillButtonStyle())
                                    }
                                    if let onInspect {
                                        Button(action: onInspect) {
                                            Image(systemName: "info")
                                        }
                                        .buttonStyle(NetflixCircleIconButtonStyle())
                                        .help("View details")
                                    }
                                }
                            }
                            .transition(.opacity)
                    }
                }
                .clipped()
                .contentShape(Rectangle())
                .onTapGesture {
                    if let onInspect { onInspect() }
                    else if !isCurrent { onApply() }
                }

            VStack(alignment: .leading, spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(favorite.image.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(CeisiumTheme.foreground)
                        .lineLimit(1)
                        .help(favorite.image.title)
                    Text(detailLine)
                        .font(.system(size: 10.5))
                        .foregroundStyle(CeisiumTheme.mutedForeground)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                HStack(spacing: 2) {
                    PostOnXLink(image: favorite.image)
                    Spacer(minLength: 4)
                    WallpaperShareLink(image: favorite.image, fileURL: fileURL)
                        .buttonStyle(CardIconStyle())
                    CardIconButton(
                        systemImage: "arrow.down.to.line",
                        tint: CeisiumTheme.mutedForeground,
                        help: "Download full resolution",
                        action: onDownload
                    )
                    CardIconButton(
                        systemImage: "heart.slash",
                        tint: CeisiumTheme.mutedForeground,
                        help: "Remove from Favorites",
                        action: onRemove
                    )
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .background(CeisiumTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: CeisiumTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CeisiumTheme.cardRadius, style: .continuous)
                .strokeBorder(isCurrent ? CeisiumTheme.primary : CeisiumTheme.border, lineWidth: isCurrent ? 1.5 : 1)
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovering = hovering }
        }
        .contextMenu {
            Button("Set as Wallpaper", action: onApply).disabled(isCurrent)
            WallpaperShareLink(image: favorite.image, fileURL: fileURL)
            PostOnXLink(image: favorite.image)
            Button("Download", action: onDownload)
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
            }
            Divider()
            Button("Remove from Favorites", role: .destructive, action: onRemove)
        }
    }

    private var detailLine: String {
        var parts: [String] = []
        if let resolution = favorite.image.resolutionLabel {
            parts.append(resolution)
        }
        parts.append("Saved \(favorite.savedAt.formatted(date: .abbreviated, time: .omitted))")
        return parts.joined(separator: " · ")
    }
}

struct DownloadNotice: Equatable {
    let id = UUID()
    let url: URL
}

struct DownloadToast: View {
    let notice: DownloadNotice
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(CeisiumTheme.primaryForeground)
            Text("Saved to Downloads")
                .foregroundStyle(CeisiumTheme.primaryForeground)
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([notice.url])
                onDismiss()
            }
            .buttonStyle(.plain)
            .fontWeight(.semibold)
            .foregroundStyle(CeisiumTheme.primaryForeground)
            .underline()
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Capsule().fill(Color.black.opacity(0.82)))
        .help(notice.url.lastPathComponent)
        .task(id: notice.id) {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { onDismiss() }
        }
    }
}

/// Decodes a downscaled thumbnail off the main thread so large Hubble originals never load whole.
struct ThumbnailImage: View {
    let url: URL
    let maxPixelSize: Int

    @State private var image: NSImage?

    var body: some View {
        CeisiumTheme.secondary
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .clipped()
            .task(id: url) {
                image = await ThumbnailCache.shared.thumbnail(for: url, maxPixelSize: maxPixelSize)
            }
    }
}

@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, NSImage>()

    func thumbnail(for url: URL, maxPixelSize: Int) async -> NSImage? {
        let key = "\(url.path)#\(maxPixelSize)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let image = await Task.detached(priority: .userInitiated) { () -> NSImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                return nil
            }
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }.value
        if let image {
            cache.setObject(image, forKey: key)
        }
        return image
    }
}
