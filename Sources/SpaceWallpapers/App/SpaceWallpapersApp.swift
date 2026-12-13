import AppKit
import SpaceWallpapersCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = WallpaperStore()
    let updater = UpdateController()
    private var wakeObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        store.start()

        let center = NSWorkspace.shared.notificationCenter
        wakeObserver = center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.store.handleSystemWake()
            }
        }

        spaceObserver = center.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.store.syncCurrentWallpaperToActiveSpace()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.stop()
        let center = NSWorkspace.shared.notificationCenter
        if let wakeObserver {
            center.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        if let spaceObserver {
            center.removeObserver(spaceObserver)
            self.spaceObserver = nil
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@main
struct SpaceWallpapersApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup("Space Wall", id: "main") {
            ContentView(store: appDelegate.store)
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    appDelegate.updater.checkForUpdates()
                }
                .disabled(!appDelegate.updater.canCheckForUpdates)
            }
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Wallpaper") {
                Button("Next Wallpaper") {
                    appDelegate.store.requestNextWallpaper()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(appDelegate.store.isLoading)

                if appDelegate.store.settings.frequency != .manual {
                    Button(appDelegate.store.settings.isPaused ? "Resume Auto-Change" : "Pause Auto-Change") {
                        appDelegate.store.togglePaused()
                    }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                }

                Divider()

                Button(appDelegate.store.isCurrentFavorite ? "Remove from Favorites" : "Save to Favorites") {
                    appDelegate.store.toggleCurrentFavorite()
                }
                .keyboardShortcut("d", modifiers: .command)
                .disabled(appDelegate.store.currentLocalFileURL == nil)

                if let image = appDelegate.store.currentImage, let fileURL = appDelegate.store.currentLocalFileURL {
                    WallpaperShareLink(image: image, fileURL: fileURL)
                    PostOnXLink(image: image)
                }

                Button("Download Wallpaper") {
                    if let url = appDelegate.store.downloadCurrentWallpaper() {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(appDelegate.store.currentLocalFileURL == nil)
            }
        }

        Window("Favorites", id: "favorites") {
            FavoritesGalleryView(store: appDelegate.store)
        }
        .defaultSize(width: 760, height: 560)
        .keyboardShortcut("f", modifiers: [.command, .shift])

        MenuBarExtra("Space Wall", systemImage: "sparkles") {
            MenuBarContentView(
                store: appDelegate.store,
                updater: appDelegate.updater,
                openMainWindow: { focusOrOpenMainWindow() },
                openFavorites: {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "favorites")
                }
            )
        }
        .menuBarExtraStyle(.menu)
    }

    private func focusOrOpenMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let existing = NSApp.windows.first(where: { $0.title == "Space Wall" && $0.canBecomeKey }) {
            if existing.isMiniaturized {
                existing.deminiaturize(nil)
            }
            existing.makeKeyAndOrderFront(nil)
            return
        }
        openWindow(id: "main")
    }
}
