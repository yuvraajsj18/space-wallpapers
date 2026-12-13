import AppKit
import SpaceWallpapersCore
import SwiftUI

struct WallpaperPreviewCard: View {
    let image: HubbleImage?
    let localFileURL: URL?
    let isLoading: Bool
    var isFavorite: Bool = false
    var onToggleFavorite: (() -> Void)?
    var onDownload: (() -> Void)?

    @State private var loadedPreview: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CeisiumTheme.secondary
                .frame(maxWidth: .infinity)
                .frame(height: 218)
                .overlay {
                    if let loadedPreview {
                        Image(nsImage: loadedPreview)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else if isLoading {
                        VStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.regular)
                                .tint(CeisiumTheme.primary)
                            Text("Fetching Hubble image…")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(CeisiumTheme.mutedForeground)
                        }
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 24, weight: .light))
                                .foregroundStyle(CeisiumTheme.primary)
                            Text("No wallpaper applied yet")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(CeisiumTheme.mutedForeground)
                        }
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isLoading && loadedPreview != nil {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                                .tint(CeisiumTheme.primaryForeground)
                            Text("Updating")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(CeisiumTheme.primaryForeground)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(Color.black.opacity(0.62))
                        )
                        .padding(10)
                    }
                }
                .clipped()

            Divider()
                .overlay(CeisiumTheme.border)

            VStack(alignment: .leading, spacing: 6) {
                Text(image?.title ?? "Hubble Space Telescope")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(CeisiumTheme.foreground)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                if let image {
                    HStack(spacing: 6) {
                        if let year = image.dateCaptured {
                            Text(year)
                                .monospacedDigit()
                        }
                        if image.dateCaptured != nil, image.resolutionLabel != nil {
                            Text("·")
                        }
                        if let resolution = image.resolutionLabel {
                            Text(resolution)
                                .monospacedDigit()
                        }
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(CeisiumTheme.mutedForeground)

                    Text("Credit: \(image.credit)")
                        .font(.system(size: 11))
                        .foregroundStyle(CeisiumTheme.mutedForeground)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .help(image.credit)

                    HStack(spacing: 5) {
                        Link(destination: image.detailsURL) {
                            Label("ESA/Hubble", systemImage: "arrow.up.right")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(CeisiumTheme.link)
                        }
                        .buttonStyle(.plain)

                        if let localFileURL {
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([localFileURL])
                            } label: {
                                Label("Reveal File", systemImage: "folder")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(CeisiumTheme.mutedForeground)
                            }
                            .buttonStyle(.plain)
                        }

                        Spacer(minLength: 0)

                        if let localFileURL {
                            PostOnXLink(image: image)
                            WallpaperShareLink(image: image, fileURL: localFileURL)
                                .buttonStyle(CardIconStyle())
                            if let onDownload {
                                CardIconButton(
                                    systemImage: "arrow.down.to.line",
                                    tint: CeisiumTheme.mutedForeground,
                                    help: "Download full resolution to your Downloads folder",
                                    action: onDownload
                                )
                            }
                            if let onToggleFavorite {
                                CardIconButton(
                                    systemImage: isFavorite ? "heart.fill" : "heart",
                                    tint: isFavorite ? CeisiumTheme.destructive : CeisiumTheme.mutedForeground,
                                    help: isFavorite ? "Remove from Favorites" : "Save to Favorites",
                                    action: onToggleFavorite
                                )
                                .accessibilityLabel(isFavorite ? "Remove from Favorites" : "Save to Favorites")
                            }
                        }
                    }
                    .padding(.top, 2)
                } else {
                    Text("Real high-resolution photographs from the ESA/Hubble archive.")
                        .font(.system(size: 12))
                        .foregroundStyle(CeisiumTheme.mutedForeground)
                }
            }
            .padding(14)
        }
        .background(CeisiumTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: CeisiumTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CeisiumTheme.cardRadius, style: .continuous)
                .strokeBorder(CeisiumTheme.border, lineWidth: 1)
        )
        .task(id: localFileURL) {
            await loadPreviewImage(from: localFileURL)
        }
    }

    private func loadPreviewImage(from url: URL?) async {
        guard let url else {
            loadedPreview = nil
            return
        }
        let image = await Task.detached(priority: .userInitiated) { () -> NSImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                return NSImage(contentsOf: url)
            }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 960
            ]
            if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            }
            return NSImage(contentsOf: url)
        }.value

        if !Task.isCancelled {
            loadedPreview = image
        }
    }
}

struct PostOnXLink: View {
    let image: HubbleImage

    var body: some View {
        if let url = image.xPostURL {
            Link("Post on X", destination: url)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(CeisiumTheme.link)
                .buttonStyle(.plain)
                .fixedSize()
                .help("Open an editable post on X")
        }
    }
}

struct WallpaperShareLink: View {
    let image: HubbleImage
    let fileURL: URL

    var body: some View {
        ShareLink(
            item: SharedWallpaper(image: image, fileURL: fileURL),
            subject: Text(image.title),
            message: Text("Credit: \(image.credit)\n\(image.detailsURL.absoluteString)"),
            preview: SharePreview(image.title)
        ) {
            Label("Share Wallpaper", systemImage: "square.and.arrow.up")
        }
        .help("Share full-resolution wallpaper")
    }
}

struct CardIconButton: View {
    let systemImage: String
    let tint: Color
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(help, systemImage: systemImage)
        }
        .buttonStyle(CardIconStyle(tint: tint))
        .help(help)
    }
}

struct CardIconStyle: ButtonStyle {
    var tint = CeisiumTheme.mutedForeground
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(tint)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 28, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovering || configuration.isPressed ? CeisiumTheme.secondary : Color.clear)
            )
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
    }
}
