import SpaceWallpapersCore
import SwiftUI

struct ContentView: View {
    let store: WallpaperStore

    @Environment(\.openWindow) private var openWindow
    @State private var downloadNotice: DownloadNotice?

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerView

            WallpaperPreviewCard(
                image: store.currentImage,
                localFileURL: store.currentLocalFileURL,
                isLoading: store.isLoading,
                isFavorite: store.isCurrentFavorite,
                onToggleFavorite: { store.toggleCurrentFavorite() },
                onDownload: {
                    if let url = store.downloadCurrentWallpaper() {
                        downloadNotice = DownloadNotice(url: url)
                    }
                }
            )

            actionRow

            SettingsCard(store: store)

            if let errorMessage = store.errorMessage {
                errorBanner(message: errorMessage)
            }

            footerStatus
        }
        .padding(18)
        .frame(width: 416)
        .background(CeisiumTheme.background)
        .tint(CeisiumTheme.primary)
        .overlay(alignment: .bottom) {
            if let downloadNotice {
                DownloadToast(notice: downloadNotice) { self.downloadNotice = nil }
                    .padding(.bottom, 14)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.18), value: downloadNotice)
    }

    private var headerView: some View {
        HStack(alignment: .center, spacing: 10) {
            if let appIcon = NSApp.applicationIconImage {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 28, height: 28)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("Space Wall")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(CeisiumTheme.foreground)
                Text("Wallpapers shipped from Hubble Telescope")
                    .font(.system(size: 11.5))
                    .foregroundStyle(CeisiumTheme.mutedForeground)
            }

            Spacer()

            Button {
                openWindow(id: "search")
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5, weight: .medium))
                    Text("Search")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(CeisiumTheme.foreground)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                        .fill(CeisiumTheme.secondary)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                        .strokeBorder(CeisiumTheme.controlBorder, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .help("Search Hubble wallpapers (⌘K)")
        }
    }

    private var actionRow: some View {
        HStack(spacing: 8) {
            Button {
                store.requestNextWallpaper()
            } label: {
                HStack(spacing: 6) {
                    if store.isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .tint(CeisiumTheme.primaryForeground)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    Text(store.isLoading ? "Fetching…" : "Next Wallpaper")
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(CeisiumPrimaryButtonStyle())
            .disabled(store.isLoading)

            Button {
                openWindow(id: "favorites")
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "heart")
                        .font(.system(size: 12, weight: .medium))
                    Text("Favorites")
                        .lineLimit(1)
                    if !store.favorites.isEmpty {
                        Text("\(store.favorites.count)")
                            .monospacedDigit()
                            .foregroundStyle(CeisiumTheme.mutedForeground)
                    }
                }
            }
            .buttonStyle(CeisiumSecondaryButtonStyle())
            .fixedSize(horizontal: true, vertical: false)
            .help("Open your saved wallpapers (⇧⌘F)")

            if store.settings.frequency != .manual {
                Button {
                    store.togglePaused()
                } label: {
                    Label(
                        store.settings.isPaused ? "Resume" : "Pause",
                        systemImage: store.settings.isPaused ? "play.fill" : "pause.fill"
                    )
                    .lineLimit(1)
                }
                .buttonStyle(CeisiumSecondaryButtonStyle())
                .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private func errorBanner(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(CeisiumTheme.destructive)
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(CeisiumTheme.foreground)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button("Retry") {
                store.requestNextWallpaper()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(CeisiumTheme.link)
            .disabled(store.isLoading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                .fill(CeisiumTheme.destructiveSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                .strokeBorder(CeisiumTheme.destructive.opacity(0.28), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var footerStatus: some View {
        if store.isAutoRotationActive {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                footerText(scheduleStatusText(now: context.date))
            }
        } else {
            footerText(scheduleStatusText(now: Date()))
        }
    }

    private func footerText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(CeisiumTheme.mutedForeground)
            .monospacedDigit()
            .padding(.horizontal, 2)
    }

    private func scheduleStatusText(now: Date) -> String {
        if store.settings.frequency == .manual {
            return "Auto-change is off"
        }
        if store.settings.isPaused {
            return "Auto-change is paused"
        }
        guard let nextDate = store.nextChangeDate else {
            return "Scheduled \(store.settings.frequency.displayName.lowercased())"
        }
        let remaining = nextDate.timeIntervalSince(now)
        if remaining <= 45 {
            return "Changing shortly…"
        }
        return "Next change \(Self.relativeFormatter.localizedString(for: nextDate, relativeTo: now))"
    }
}
