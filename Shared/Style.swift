import SwiftUI

/// Light mode is Ink & Tide (warm neutrals, deep teal). Dark mode is Night Bubble
/// (ink ground, mint for you and for actions, peach for insight and translation).
enum Style {
    static let ink = Color.primary
    static let paper = adaptive(light: 0xFAFAF8, dark: 0x0E0F12)
    static let panel = adaptive(light: 0xFFFFFF, dark: 0x17181D)
    static let field = adaptive(light: 0xEEEFEA, dark: 0x202228)
    static let border = adaptive(light: 0xDEDFDA, dark: 0x2A2C33)
    static let keyboard = adaptive(light: 0xE7E9E5, dark: 0x202020)
    static let accent = adaptive(light: 0x005B55, dark: 0x6EE7C5)
    static let accentWash = adaptive(light: 0xE1F1EC, dark: 0x1B3530)
    static let accentEdge = adaptive(light: 0xA9D3C8, dark: 0x2F5F53)
    /// Tint for system prominent buttons, which draw white text.
    static let action = adaptive(light: 0x005B55, dark: 0x255F53)
    /// Our own filled primary button and the text on it.
    static let primaryFill = adaptive(light: 0x005B55, dark: 0x6EE7C5)
    static let onPrimary = adaptive(light: 0xFFFFFF, dark: 0x0E0F12)
    /// What they mean, and translation direction.
    static let insight = adaptive(light: 0x9A4A1F, dark: 0xFFB48A)
    static let onInsight = adaptive(light: 0xFFFFFF, dark: 0x0E0F12)
    static let key = adaptive(light: 0xFFFFFF, dark: 0x434343)
    static let keyAlt = adaptive(light: 0xD5D8D1, dark: 0x434343)
    static let pressedKey = adaptive(light: 0xC6C9CE, dark: 0x676767)
    static let previewTop = adaptive(light: 0xFFFFFF, dark: 0x4B4B4B)
    static let previewBottom = adaptive(light: 0xF5F5F5, dark: 0x606060)
    static let keyShadow = adaptive(light: 0x8C9088, dark: 0x202020)

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in rgb(traits.userInterfaceStyle == .dark ? dark : light) })
    }

    private static func rgb(_ value: UInt32) -> UIColor {
        UIColor(red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}

extension View {
    func cardSurface(radius: CGFloat = 18) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Style.panel, in: shape).overlay { shape.strokeBorder(Style.border).allowsHitTesting(false) }
    }
}

/// What they mean and the suggested next move.
struct CoachRead: View {
    let coaching: Coaching
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if !coaching.read.isEmpty {
                row("eye", coaching.read, icon: Style.insight).foregroundStyle(.secondary)
            }
            if !coaching.nextMove.isEmpty {
                row("arrow.turn.down.right", coaching.nextMove, icon: Style.accent)
                    .fontWeight(.semibold).foregroundStyle(Style.accent)
            }
        }
        .font(.footnote)
    }

    private func row(_ icon: String, _ text: String, icon tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: icon).imageScale(.small).foregroundStyle(tint)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}
