import AppKit
import SpaceWallpapersCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = WallpaperStore()
    let navigation = AppNavigationState()
    let updater = UpdateController()
    private var wakeObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        store.start()
        Task { @MainActor [weak self] in
            await self?.store.warmCatalog()
        }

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

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if store.handleDeepLink(url) {
                NSApp.activate(ignoringOtherApps: true)
                if let existing = NSApp.windows.first(where: { $0.title == "Space Wall" && $0.canBecomeKey }) {
                    if existing.isMiniaturized {
                        existing.deminiaturize(nil)
                    }
                    existing.makeKeyAndOrderFront(nil)
                }
                break
            }
        }
    }
}

@main
struct SpaceWallpapersApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup("Space Wall", id: "main") {
            ContentView(store: appDelegate.store, navigation: appDelegate.navigation)
                .onOpenURL { url in
                    if appDelegate.store.handleDeepLink(url) {
                        appDelegate.navigation.activeTab = .home
                        focusOrOpenMainWindow()
                    }
                }
        }
        .defaultSize(width: 1320, height: 860)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    appDelegate.updater.checkForUpdates()
                }
                .disabled(!appDelegate.updater.canCheckForUpdates)
            }
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Wallpaper") {
                Button("Search Wallpapers…") {
                    appDelegate.navigation.activeTab = .search
                    focusOrOpenMainWindow()
                }
                .keyboardShortcut("k", modifiers: .command)

                Button("My List (Favorites)") {
                    appDelegate.navigation.activeTab = .myList
                    focusOrOpenMainWindow()
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Button("Refine Taste…") {
                    appDelegate.store.reopenTasteOnboarding()
                    focusOrOpenMainWindow()
                }

                Divider()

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

        MenuBarExtra("Space Wall", systemImage: "sparkles") {
            MenuBarContentView(
                store: appDelegate.store,
                updater: appDelegate.updater,
                openMainWindow: {
                    appDelegate.navigation.activeTab = .home
                    focusOrOpenMainWindow()
                },
                openSearch: {
                    appDelegate.navigation.activeTab = .search
                    focusOrOpenMainWindow()
                },
                openFavorites: {
                    appDelegate.navigation.activeTab = .myList
                    focusOrOpenMainWindow()
                },
                openRefineTaste: {
                    appDelegate.store.reopenTasteOnboarding()
                    focusOrOpenMainWindow()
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
