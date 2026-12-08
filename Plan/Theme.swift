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
    static let text = Color(hex: 0x2E3953)
    static let muted = Color(hex: 0x7C7F8C)
    static let hair = ink.opacity(0.10)
    static let lightInk = Color(hex: 0xF6F1E7).opacity(0.94)

    /// Outer edge of each ring, as in the web version (jetzt, heute, woche, später).
    static let ringMax: [Double] = [0.26, 0.51, 0.76, 1.0]
    static let ringColor: [Color] = [sun, ember, berry, ink]
    static let ringName = ["Jetzt", "Heute", "Diese Woche", "Später"]

    static func ring(_ rho: Double) -> Int { ringMax.firstIndex { rho <= $0 } ?? 3 }
    static func area(_ a: Area) -> Color { a == .arbeit ? ink : berry }
    static func prio(_ p: Int) -> Color {
        switch p { case 1: return ember; case 2: return Color(hex: 0xC99A1E); case 3: return muted; default: return hair }
    }

    // Outfit for display, Inter for text. If the fonts are not bundled, SwiftUI uses the system font.
    static func display(_ size: CGFloat) -> Font { .custom("Outfit", size: size, relativeTo: .title3) }
    static func body(_ size: CGFloat = 15) -> Font { .custom("Inter", size: size, relativeTo: .body) }
    static func small() -> Font { .custom("Inter", size: 13, relativeTo: .footnote) }
    static func tiny() -> Font { .custom("Inter", size: 11.5, relativeTo: .caption) }
}

extension Color {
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
