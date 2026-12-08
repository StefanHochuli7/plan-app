import SwiftUI

/// Stefan's palette and the soft type of the design system (coach-app/designsystem.md).
enum Theme {
    static let sun = Color(hex: 0xFFC93C)
    static let ember = Color(hex: 0xE06F35)
    static let berry = Color(hex: 0x8E3B66)
    static let ink = Color(hex: 0x1F2A44)
    static let paper = Color(hex: 0xF6F1E7)
    static let surface = Color(hex: 0xFBF8F2)
    static let sunken = Color(hex: 0xEFE8DA)
    static let text = Color.primary
    static let muted = Color.secondary
    static let hair = Color.secondary.opacity(0.25)
    static let lightInk = Color(hex: 0xF6F1E7).opacity(0.94)

    /// Outer edge of each ring, as in the web version (jetzt, heute, woche, später).
    static let ringMax: [Double] = [0.26, 0.51, 0.76, 1.0]
    static let ringColor: [Color] = [sun, ember, berry, ink]
    static let ringName = ["Jetzt", "Heute", "Diese Woche", "Später"]

    static func ring(_ rho: Double) -> Int { ringMax.firstIndex { rho <= $0 } ?? 3 }
    /// Area accent: Arbeit = Tinte, Privat = Beere. In Dark Mode lighter, so it stays readable.
    static func area(_ a: Area) -> Color {
        a == .arbeit ? Color(light: 0x1F2A44, dark: 0xCBD3E6) : Color(light: 0x8E3B66, dark: 0xDE9DBE)
    }
    static func prio(_ p: Int) -> Color {
        switch p { case 1: return ember; case 2: return Color(hex: 0xC99A1E); case 3: return muted; default: return hair }
    }

    // System type (SF Pro / SF Rounded) with Dynamic Type, as in Apple's own apps.
    static func display(_ size: CGFloat) -> Font { .system(.title2, design: .rounded, weight: .semibold) }
    static func body(_ size: CGFloat = 15) -> Font { .body }
    static func small() -> Font { .subheadline }
    static func tiny() -> Font { .caption }
}

extension Color {
    /// Colour that follows light and dark mode.
    init(light: UInt32, dark: UInt32) {
        #if os(macOS)
        self.init(nsColor: NSColor(name: nil) { ap in
            let h = ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((h >> 16) & 0xFF) / 255, green: CGFloat((h >> 8) & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: 1)
        })
        #else
        self.init(uiColor: UIColor { tc in
            let h = tc.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((h >> 16) & 0xFF) / 255, green: CGFloat((h >> 8) & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: 1)
        })
        #endif
    }

    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

/// Small uppercase section title ("eyebrow").
struct Eyebrow: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(Theme.tiny())
            .tracking(1.2)
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Fine pill with a hairline, used for labels and small buttons.
struct Pill: View {
    let text: String
    var active = false
    var tint: Color = Theme.ink
    var body: some View {
        Text(text)
            .font(Theme.tiny())
            .padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundStyle(Theme.text)
            .background(Capsule().fill(active ? tint.opacity(0.12) : .clear))
            .overlay(Capsule().strokeBorder(active ? tint.opacity(0.35) : Theme.hair, lineWidth: 1))
    }
}

/// Round check whose ring colour shows the priority.
struct CheckRing: View {
    let done: Bool
    let prio: Int
    var body: some View {
        ZStack {
            Circle().strokeBorder(prio < 4 ? Theme.prio(prio) : Theme.muted.opacity(0.5), lineWidth: 1.5)
            if done { Image(systemName: "checkmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.muted) }
        }
        .frame(width: 18, height: 18)
        .contentShape(Circle())
    }
}
