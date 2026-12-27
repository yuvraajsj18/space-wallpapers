import AppKit
import SpaceWallpapersCore
import SwiftUI

struct MenuBarContentView: View {
    let store: WallpaperStore
    let updater: UpdateController
    let openMainWindow: () -> Void
    let openSearch: () -> Void
    let openFavorites: () -> Void
    var openRefineTaste: (() -> Void)? = nil

    var body: some View {
        if let title = store.currentImage?.title {
            Text(Self.shortMenuTitle(title))
                .disabled(true)
        } else {
            Text("Space Wall")
                .disabled(true)
        }

        Text(statusSummary)
            .disabled(true)

        Divider()

        Button("Search Wallpapers…") {
            openSearch()
        }
        .keyboardShortcut("k")

        Button("Next Wallpaper") {
            store.requestNextWallpaper()
        }
        .keyboardShortcut("r")
        .disabled(store.isLoading)

        if store.settings.frequency != .manual {
            Button(store.settings.isPaused ? "Resume Auto-Change" : "Pause Auto-Change") {
                store.togglePaused()
            }
        }

        if let image = store.currentImage, let fileURL = store.currentLocalFileURL {
            Button(store.isCurrentFavorite ? "Remove from Favorites" : "Save to Favorites") {
                store.toggleCurrentFavorite()
            }

            WallpaperShareLink(image: image, fileURL: fileURL)
            PostOnXLink(image: image)

            Button("Download Wallpaper") {
                if let url = store.downloadCurrentWallpaper() {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }
        }

        Menu("Favorites") {
            if store.favorites.isEmpty {
                Text("No favorites yet")
            } else {
                ForEach(store.favorites.prefix(15)) { favorite in
                    Button {
                        store.applyFavorite(favorite)
                    } label: {
                        if store.currentImage?.id == favorite.id {
                            Label(Self.shortMenuTitle(favorite.image.title), systemImage: "checkmark")
                        } else {
                            Text(Self.shortMenuTitle(favorite.image.title))
                        }
                    }
                }
            }
            Divider()
            Button("Show All Favorites…") {
                openFavorites()
            }
        }

        Divider()

        Menu("Change Frequency") {
            ForEach(ChangeFrequency.allCases) { option in
                Button {
                    store.updateFrequency(option)
                } label: {
                    if store.settings.frequency == option {
                        Label(option.displayName, systemImage: "checkmark")
                    } else {
                        Text(option.displayName)
                    }
                }
            }
        }

        Menu("Displays") {
            ForEach(DisplayScope.allCases) { scope in
                Button {
                    store.updateDisplayScope(scope)
                } label: {
                    if store.settings.displayScope == scope {
                        Label(scope.displayName, systemImage: "checkmark")
                    } else {
                        Text(scope.displayName)
                    }
                }
            }
        }

        if let openRefineTaste {
            Button("Refine Taste…") {
                openRefineTaste()
            }
        }

        Divider()

        if updater.isSupported {
            Button("Check for Updates…") {
                updater.checkForUpdates()
            }
            .disabled(!updater.canCheckForUpdates)
        }

        Button("Open Space Wall") {
            openMainWindow()
        }

        Button("Quit Space Wall") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    private var statusSummary: String {
        if store.isLoading {
            return "Updating wallpaper…"
        }
        if store.settings.frequency == .manual {
            return "Manual mode"
        }
        if store.settings.isPaused {
            return "Paused (\(store.settings.frequency.shortLabel))"
        }
        return "Auto: \(store.settings.frequency.displayName)"
    }

    static func shortMenuTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 30 else { return trimmed }
        return String(trimmed.prefix(29)) + "…"
    }
}
