import AppKit
import SpaceWallpapersCore
import SwiftUI

struct MenuBarContentView: View {
    let store: WallpaperStore
    let updater: UpdateController
    let openMainWindow: () -> Void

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
