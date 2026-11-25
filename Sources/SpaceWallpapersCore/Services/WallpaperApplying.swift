import AppKit
import Foundation

public enum WallpaperApplyError: LocalizedError, Sendable {
    case noDisplaysFound
    case fileMissing(URL)
    case displayUpdateFailed(underlying: String)

    public var errorDescription: String? {
        switch self {
        case .noDisplaysFound:
            return "No active displays were found."
        case .fileMissing(let url):
            return "Wallpaper file could not be found at \(url.lastPathComponent)."
        case .displayUpdateFailed(let underlying):
            return "macOS could not update all displays: \(underlying)"
        }
    }
}

public protocol WallpaperApplying: Sendable {
    @MainActor func applyWallpaper(at fileURL: URL, scope: DisplayScope) throws
    @MainActor func currentDesktopImageURLs() -> Set<URL>
    @MainActor func desktopImageURLs(for scope: DisplayScope) -> [URL?]
    @MainActor func primaryDisplayAspectRatio() -> Double
}

public struct NSWorkspaceWallpaperApplier: WallpaperApplying, Sendable {
    public init() {}

    @MainActor
    public func applyWallpaper(at fileURL: URL, scope: DisplayScope) throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw WallpaperApplyError.fileMissing(fileURL)
        }

        let targetScreens = screens(for: scope)
        guard !targetScreens.isEmpty else {
            throw WallpaperApplyError.noDisplaysFound
        }

        let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
            .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
            .allowClipping: true
        ]

        var updatedScreens: [(screen: NSScreen, previousURL: URL, previousOptions: [NSWorkspace.DesktopImageOptionKey: Any])] = []

        for screen in targetScreens {
            let previousURL = NSWorkspace.shared.desktopImageURL(for: screen)
            let previousOptions = NSWorkspace.shared.desktopImageOptions(for: screen) ?? [:]
            do {
                try NSWorkspace.shared.setDesktopImageURL(fileURL, for: screen, options: options)
                if let previousURL {
                    updatedScreens.append((screen, previousURL, previousOptions))
                }
            } catch {
                for entry in updatedScreens {
                    try? NSWorkspace.shared.setDesktopImageURL(entry.previousURL, for: entry.screen, options: entry.previousOptions)
                }
                throw WallpaperApplyError.displayUpdateFailed(underlying: error.localizedDescription)
            }
        }
    }

    @MainActor
    public func currentDesktopImageURLs() -> Set<URL> {
        var urls = Set<URL>()
        for screen in NSScreen.screens {
            if let url = NSWorkspace.shared.desktopImageURL(for: screen) {
                urls.insert(url.standardizedFileURL)
            }
        }
        return urls
    }

    @MainActor
    public func desktopImageURLs(for scope: DisplayScope) -> [URL?] {
        screens(for: scope).map { NSWorkspace.shared.desktopImageURL(for: $0)?.standardizedFileURL }
    }

    @MainActor
    public func primaryDisplayAspectRatio() -> Double {
        guard let screen = NSScreen.screens.first, screen.frame.height > 0 else {
            return 16.0 / 9.0
        }
        let ratio = Double(screen.frame.width / screen.frame.height)
        return max(1.1, min(2.6, ratio))
    }

    @MainActor
    private func screens(for scope: DisplayScope) -> [NSScreen] {
        switch scope {
        case .allDisplays:
            return NSScreen.screens
        case .mainDisplay:
            if let primary = NSScreen.screens.first {
                return [primary]
            }
            return []
        }
    }
}
