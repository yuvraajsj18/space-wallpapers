import AppKit
import SwiftUI

enum CeisiumTheme {
    // Exact sRGB conversions of Ceisium OKLCH tokens (ceisium-search/apps/web/src/styles/global.css)
    static let background = adaptiveColor(
        light: NSColor(srgbRed: 0.9840, green: 0.9681, blue: 0.9560, alpha: 1.0), // #FBF7F4
        dark: NSColor(srgbRed: 0.0706, green: 0.0510, blue: 0.0431, alpha: 1.0)   // #120D0B
    )

    static let card = adaptiveColor(
        light: NSColor(srgbRed: 0.9924, green: 0.9858, blue: 0.9787, alpha: 1.0), // #FDFBFA
        dark: NSColor(srgbRed: 0.1097, green: 0.0863, blue: 0.0784, alpha: 1.0)   // #1C1614
    )

    static let foreground = adaptiveColor(
        light: NSColor(srgbRed: 0.1098, green: 0.0980, blue: 0.0902, alpha: 1.0), // #1C1917
        dark: NSColor(srgbRed: 0.9608, green: 0.9490, blue: 0.9412, alpha: 1.0)   // #F5F2F0
    )

    static let primary = Color(
        nsColor: NSColor(srgbRed: 0.5647, green: 0.3176, blue: 0.1960, alpha: 1.0) // #905132
    )

    static let primaryDeep = Color(
        nsColor: NSColor(srgbRed: 0.4078, green: 0.2471, blue: 0.1569, alpha: 1.0) // #683F28
    )

    static let primaryForeground = Color(
        nsColor: NSColor(srgbRed: 0.9804, green: 0.9804, blue: 0.9765, alpha: 1.0) // #FAFAF9
    )

    /// Accessible copper link tone: Ceisium copper in light mode (~6.1:1 on card), warm amber-copper in dark mode (~7.1:1 on card).
    static let link = adaptiveColor(
        light: NSColor(srgbRed: 0.5647, green: 0.3176, blue: 0.1960, alpha: 1.0), // #905132
        dark: NSColor(srgbRed: 0.8784, green: 0.5961, blue: 0.4314, alpha: 1.0)   // #E0986E
    )

    static let secondary = adaptiveColor(
        light: NSColor(srgbRed: 0.9608, green: 0.9490, blue: 0.9412, alpha: 1.0), // #F5F2F0
        dark: NSColor(srgbRed: 0.1725, green: 0.1294, blue: 0.1137, alpha: 1.0)   // #2C211D
    )

    static let mutedForeground = adaptiveColor(
        light: NSColor(srgbRed: 0.4706, green: 0.4431, blue: 0.4235, alpha: 1.0), // #78716C
        dark: NSColor(srgbRed: 0.6589, green: 0.6353, blue: 0.6195, alpha: 1.0)   // #A8A29E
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

    static let controlRadius: CGFloat = 7
    static let cardRadius: CGFloat = 10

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
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(CeisiumTheme.primaryForeground)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 34)
            .background(
                RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                    .fill(configuration.isPressed ? CeisiumTheme.primaryDeep : CeisiumTheme.primary)
            )
            .opacity(isEnabled ? 1.0 : 0.6)
            .scaleEffect(configuration.isPressed ? 0.99 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct CeisiumSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(CeisiumTheme.foreground)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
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
