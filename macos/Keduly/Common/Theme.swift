import AppKit
import SwiftUI

/// The colours of the design, light and dark. Orange means "important" and nothing else; red is
/// for deadlines, now and today; tomato red only for tomato marks.
enum Palette {
    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { $0.isDark ? NSColor(hex: dark) : NSColor(hex: light) }
    }

    static let tintNS = dynamic(0x2867D6, 0x6C9DFF)
    static let redNS = dynamic(0xFF3B30, 0xFF453A)
    static let orangeNS = dynamic(0xF08C00, 0xFF9F0A)
    static let greenNS = dynamic(0x34C759, 0x30D158)
    static let blueNS = dynamic(0x007AFF, 0x0A84FF)
    static let indigoNS = dynamic(0x5856D6, 0x7D7AFF)
    static let purpleNS = dynamic(0xAF52DE, 0xBF5AF2)
    static let tealNS = dynamic(0x30B0C7, 0x40C8E0)
    static let pinkNS = dynamic(0xFF2D55, 0xFF375F)
    static let brownNS = dynamic(0xA2845E, 0xAC8E68)
    static let tomatoNS = dynamic(0xF25C45, 0xFF6B55)

    static let tint = Color(nsColor: tintNS)
    static let red = Color(nsColor: redNS)
    static let orange = Color(nsColor: orangeNS)
    static let green = Color(nsColor: greenNS)
    static let purple = Color(nsColor: purpleNS)
    static let indigo = Color(nsColor: indigoNS)
    static let teal = Color(nsColor: tealNS)
    static let blue = Color(nsColor: blueNS)
    static let tomato = Color(nsColor: tomatoNS)
    static let star = Color(nsColor: NSColor(hex: 0xF5B400))
    static let leaf = Color(nsColor: NSColor(hex: 0x34C759))

    static let label = Color(nsColor: .labelColor)
    static let label2 = Color(nsColor: .secondaryLabelColor)
    static let label3 = Color(nsColor: .tertiaryLabelColor)
    static let separator = Color(nsColor: .separatorColor)
    static let fill = Color(nsColor: .quaternarySystemFill)
    static let fill2 = Color(nsColor: .tertiarySystemFill)
    static let background = Color(nsColor: backgroundNS)
    /// The page behind everything: white, or the dark window grey.
    static let backgroundNS = dynamic(0xFFFFFF, 0x1E1E20)
    /// A card that stands on the page: the opened item, a box of the matrix.
    static let card = Color(nsColor: dynamic(0xFFFFFF, 0x2A2A2D))
    static let box = Color(nsColor: dynamic(0xF6F6F8, 0x26262A))

    static func projectNS(_ color: ProjectColor?) -> NSColor {
        switch color {
        case .blue: return blueNS
        case .indigo: return indigoNS
        case .orange: return orangeNS
        case .teal: return tealNS
        case .green: return greenNS
        case .pink: return pinkNS
        case .purple: return purpleNS
        case .brown: return brownNS
        case nil: return tintNS
        }
    }

    /// A project's colour; the brand tint for things without a project.
    static func project(_ color: ProjectColor?) -> Color {
        Color(nsColor: projectNS(color))
    }

    /// `fraction` of the colour over the page background: the fill of a calendar block.
    static func wash(_ color: NSColor, _ fraction: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { color.resolved(in: $0).mixed(fraction, with: backgroundNS.resolved(in: $0)) })
    }

    /// The colour darkened in light mode and lightened in dark mode: the text on a calendar block.
    static func ink(_ color: NSColor, _ fraction: CGFloat = 0.64) -> Color {
        Color(nsColor: NSColor(name: nil) { color.resolved(in: $0).mixed(fraction, with: $0.isDark ? .white : .black) })
    }
}

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    /// What a dynamic colour is in the given appearance.
    func resolved(in appearance: NSAppearance) -> NSColor {
        var out = self
        appearance.performAsCurrentDrawingAppearance { out = self.usingColorSpace(.sRGB) ?? self }
        return out
    }

    /// `fraction` of this colour and the rest of the other. Both must be plain RGB colours.
    func mixed(_ fraction: CGFloat, with other: NSColor) -> NSColor {
        let a = usingColorSpace(.sRGB) ?? self, b = other.usingColorSpace(.sRGB) ?? other, k = 1 - fraction
        return NSColor(srgbRed: a.redComponent * fraction + b.redComponent * k, green: a.greenComponent * fraction + b.greenComponent * k,
                       blue: a.blueComponent * fraction + b.blueComponent * k, alpha: 1)
    }
}

extension Font {
    static func app(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

/// A string only the Mac app has, from `Mac.strings`.
func M(_ key: String, _ args: CVarArg...) -> String {
    let format = Bundle.main.localizedString(forKey: key, value: nil, table: "Mac")
    return args.isEmpty ? format : String(format: format, arguments: args)
}

extension AppModel {
    /// The colour of the timer page: the subject's project, tomato red once earned, green while resting.
    func focusColor(_ state: Focus.State, projectId: String?) -> NSColor {
        switch state {
        case .over: return Palette.tomatoNS
        case .rest: return Palette.greenNS
        case .idle, .work: return Palette.projectNS(project(projectId)?.color)
        }
    }
}
