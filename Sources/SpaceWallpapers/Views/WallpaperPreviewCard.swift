import AppKit
import SpaceWallpapersCore
import SwiftUI

struct WallpaperPreviewCard: View {
    let image: HubbleImage?
    let localFileURL: URL?
    let isLoading: Bool

    @State private var loadedPreview: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                CeisiumTheme.secondary

                if let loadedPreview {
                    Image(nsImage: loadedPreview)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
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

                if isLoading && loadedPreview != nil {
                    VStack {
                        HStack {
                            Spacer()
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
                        Spacer()
                    }
                }
            }
            .frame(height: 218)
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

                    HStack(spacing: 12) {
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

                        Spacer()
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
