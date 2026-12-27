import AppKit
import ImageIO
import SwiftUI

enum CeisiumTheme {
    // Cinematic dark-first Netflix × Ceisium Warm Obsidian & Copper palette
    static let cinemaBackground = Color(nsColor: NSColor(srgbRed: 0.0588, green: 0.0471, blue: 0.0431, alpha: 1.0)) // #0F0C0B
    static let cinemaSurface = Color(nsColor: NSColor(srgbRed: 0.1020, green: 0.0824, blue: 0.0745, alpha: 1.0))    // #1A1513
    static let cinemaElevated = Color(nsColor: NSColor(srgbRed: 0.1490, green: 0.1216, blue: 0.1098, alpha: 1.0))   // #261F1C
    static let cinemaBorder = Color.white.opacity(0.09)
    static let cinemaControlBorder = Color.white.opacity(0.16)
    static let cinemaForeground = Color(nsColor: NSColor(srgbRed: 0.9686, green: 0.9569, blue: 0.9490, alpha: 1.0)) // #F7F4F2
    static let cinemaMuted = Color(nsColor: NSColor(srgbRed: 0.6784, green: 0.6471, blue: 0.6275, alpha: 1.0))      // #ADA5A0
    static let matchGreen = Color(nsColor: NSColor(srgbRed: 0.2745, green: 0.8275, blue: 0.4118, alpha: 1.0))       // #46D369
    static let copperGlow = Color(nsColor: NSColor(srgbRed: 0.8510, green: 0.4824, blue: 0.2784, alpha: 1.0))       // #D97B47

    // Adaptive tokens (retained for shared components & popovers)
    static let background = adaptiveColor(
        light: NSColor(srgbRed: 0.9840, green: 0.9681, blue: 0.9560, alpha: 1.0), // #FBF7F4
        dark: NSColor(srgbRed: 0.0588, green: 0.0471, blue: 0.0431, alpha: 1.0)   // #0F0C0B
    )

    static let card = adaptiveColor(
        light: NSColor(srgbRed: 0.9924, green: 0.9858, blue: 0.9787, alpha: 1.0), // #FDFBFA
        dark: NSColor(srgbRed: 0.1020, green: 0.0824, blue: 0.0745, alpha: 1.0)   // #1A1513
    )

    static let foreground = adaptiveColor(
        light: NSColor(srgbRed: 0.1098, green: 0.0980, blue: 0.0902, alpha: 1.0), // #1C1917
        dark: NSColor(srgbRed: 0.9686, green: 0.9569, blue: 0.9490, alpha: 1.0)   // #F7F4F2
    )

    static let primary = Color(
        nsColor: NSColor(srgbRed: 0.7882, green: 0.4275, blue: 0.2314, alpha: 1.0) // #C96D3B
    )

    static let primaryDeep = Color(
        nsColor: NSColor(srgbRed: 0.5647, green: 0.3176, blue: 0.1960, alpha: 1.0) // #905132
    )

    static let primaryForeground = Color(
        nsColor: NSColor(srgbRed: 0.9804, green: 0.9804, blue: 0.9765, alpha: 1.0) // #FAFAF9
    )

    static let link = adaptiveColor(
        light: NSColor(srgbRed: 0.5647, green: 0.3176, blue: 0.1960, alpha: 1.0), // #905132
        dark: NSColor(srgbRed: 0.8784, green: 0.5961, blue: 0.4314, alpha: 1.0)   // #E0986E
    )

    static let secondary = adaptiveColor(
        light: NSColor(srgbRed: 0.9608, green: 0.9490, blue: 0.9412, alpha: 1.0), // #F5F2F0
        dark: NSColor(srgbRed: 0.1569, green: 0.1255, blue: 0.1137, alpha: 1.0)   // #28201D
    )

    static let mutedForeground = adaptiveColor(
        light: NSColor(srgbRed: 0.4706, green: 0.4431, blue: 0.4235, alpha: 1.0), // #78716C
        dark: NSColor(srgbRed: 0.6784, green: 0.6471, blue: 0.6275, alpha: 1.0)   // #ADA5A0
    )

    static let accent = adaptiveColor(
        light: NSColor(srgbRed: 0.9883, green: 0.9059, blue: 0.8393, alpha: 1.0), // #FCE7D6
        dark: NSColor(srgbRed: 0.2902, green: 0.1804, blue: 0.1294, alpha: 1.0)   // #4A2E21
    )

    static let border = adaptiveColor(
        light: NSColor(srgbRed: 0.9060, green: 0.8980, blue: 0.8941, alpha: 1.0), // #E7E5E4
        dark: NSColor(srgbRed: 0.2235, green: 0.1725, blue: 0.1529, alpha: 1.0)   // #392C27
    )

    static let controlBorder = adaptiveColor(
        light: NSColor(srgbRed: 0.8784, green: 0.8667, blue: 0.8588, alpha: 1.0), // #E0DDDB
        dark: NSColor(srgbRed: 0.2667, green: 0.2078, blue: 0.1843, alpha: 1.0)   // #44352F
    )

    static let destructive = adaptiveColor(
        light: NSColor(srgbRed: 0.8627, green: 0.1490, blue: 0.1490, alpha: 1.0),
        dark: NSColor(srgbRed: 0.9725, green: 0.4431, blue: 0.4431, alpha: 1.0)
    )

    static let destructiveSurface = adaptiveColor(
        light: NSColor(srgbRed: 0.9961, green: 0.9490, blue: 0.9490, alpha: 1.0),
        dark: NSColor(srgbRed: 0.2314, green: 0.0941, blue: 0.0941, alpha: 1.0)
    )

    static let controlRadius: CGFloat = 8
    static let cardRadius: CGFloat = 12
    static let heroRadius: CGFloat = 16

    private static func adaptiveColor(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        })
    }
}

struct CeisiumPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(CeisiumTheme.primaryForeground)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 36)
            .background(
                RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                    .fill(configuration.isPressed ? CeisiumTheme.primaryDeep : CeisiumTheme.primary)
            )
            .opacity(isEnabled ? 1.0 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct CeisiumSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(CeisiumTheme.foreground)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(minHeight: 34)
            .background(
                RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                    .fill(configuration.isPressed ? CeisiumTheme.accent : CeisiumTheme.secondary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                    .strokeBorder(CeisiumTheme.controlBorder, lineWidth: 1)
            )
            .opacity(isEnabled ? 1.0 : 0.55)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Netflix-style crisp white primary CTA for Hero & Detail actions (sharp 7pt corners, not full pill).
struct NetflixWhitePillButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(Color(nsColor: NSColor(srgbRed: 0.06, green: 0.05, blue: 0.04, alpha: 1.0)))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 36)
            .background(
                RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                    .fill(
                        configuration.isPressed
                            ? Color.white.opacity(0.78)
                            : (isHovering ? Color.white.opacity(0.90) : Color.white)
                    )
            )
            .opacity(isEnabled ? 1.0 : 0.55)
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onHover { isHovering = $0 }
    }
}

/// Netflix-style translucent glass secondary button ("More Info", "Post on X").
struct NetflixGlassPillButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 36)
            .background(
                RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                    .fill(
                        configuration.isPressed
                            ? Color.white.opacity(0.28)
                            : (isHovering ? Color.white.opacity(0.22) : Color.white.opacity(0.14))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
            )
            .opacity(isEnabled ? 1.0 : 0.55)
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onHover { isHovering = $0 }
    }
}

/// Crisp rounded-square icon button (My List, Download, Share).
struct NetflixCircleIconButtonStyle: ButtonStyle {
    var isActive: Bool = false
    var activeColor: Color = CeisiumTheme.copperGlow
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(isActive ? activeColor : Color.white.opacity(0.92))
            .frame(width: 36, height: 36)
            .background(
                RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                    .fill(
                        configuration.isPressed
                            ? Color.white.opacity(0.24)
                            : (isHovering ? Color.white.opacity(0.16) : Color.black.opacity(0.45))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                    .strokeBorder(
                        isActive ? activeColor.opacity(0.75) : Color.white.opacity(isHovering ? 0.55 : 0.24),
                        lineWidth: 1
                    )
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onHover { isHovering = $0 }
    }
}

/// Shared remote thumbnail image view with fast in-memory downscaled caching.
struct RemoteThumbnailImage: View {
    let url: URL?
    var maxPixelSize: Int = 520
    @State private var image: NSImage?

    var body: some View {
        CeisiumTheme.cinemaElevated
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "sparkles")
                        .font(.system(size: 16, weight: .light))
                        .foregroundStyle(CeisiumTheme.cinemaMuted.opacity(0.45))
                }
            }
            .clipped()
            .task(id: url) {
                guard let url else {
                    image = nil
                    return
                }
                image = await SharedRemoteThumbnailCache.shared.thumbnail(for: url, maxPixelSize: maxPixelSize)
            }
    }
}

@MainActor
final class SharedRemoteThumbnailCache {
    static let shared = SharedRemoteThumbnailCache()
    private let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 300
        return c
    }()

    func thumbnail(for url: URL, maxPixelSize: Int = 520) async -> NSImage? {
        let key = "\(url.absoluteString)#\(maxPixelSize)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let data: Data
        if url.isFileURL {
            guard let localData = try? Data(contentsOf: url) else { return nil }
            data = localData
        } else {
            var request = URLRequest(url: url)
            request.cachePolicy = .returnCacheDataElseLoad
            request.timeoutInterval = 15

            guard let (fetchedData, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else {
                return nil
            }
            data = fetchedData
        }

        let decoded = await Task.detached(priority: .utility) { () -> NSImage? in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
                return NSImage(data: data)
            }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
            return NSImage(data: data)
        }.value

        if let decoded {
            cache.setObject(decoded, forKey: key)
        }
        return decoded
    }
}
