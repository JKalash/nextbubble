import SwiftUI

enum Tour {
    static func color(_ hex: UInt32) -> Color {
        Color(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let ground = color(0xFBF7F2), ink = color(0x1C1B22), muted = color(0x55515E), soft = color(0x6B6773)
    static let teal = color(0x0E7C66), wash = color(0xEAF7F2), deep = color(0x0B6654)
    static let peach = color(0x9A4A22), peachWash = color(0xFBEAE0)
    static let gold = color(0xE9B44C), ochre = color(0x8A6418), bubble = color(0xF3EFEA)
    static let keyboard = color(0xE9E4DC), line = color(0xE6DED3), purple = color(0x4E3E91),
        lavender = color(0xEFEAF8)

    static func body(_ size: CGFloat = 15, _ weight: Font.Weight = .regular) -> Font {
        let style: String
        switch weight {
        case .bold, .heavy, .black: style = "Bold"
        case .semibold: style = "SemiBold"
        case .medium: style = "Medium"
        default: style = "Regular"
        }
        return .custom("PlusJakartaSans-" + style, size: size, relativeTo: size < 13 ? .caption : .body)
    }
    static func serif(_ size: CGFloat, italic: Bool = false) -> Font {
        .custom(
            italic ? "Fraunces-MediumItalic" : "Fraunces-Medium",
            size: size, relativeTo: size >= 24 ? .title : .body)
    }
}

extension View {
    func tourCard(_ radius: CGFloat = 22) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.white)
                .shadow(color: Tour.color(0xEDE5DA), radius: 0, y: 1)
                .shadow(color: Tour.color(0x3C2814).opacity(0.065), radius: 12, y: 8)
        }
    }

    func tourHalo(_ active: Bool, color: Color = Tour.teal, radius: CGFloat = 16) -> some View {
        modifier(TourHalo(active: active, radius: radius, color: color))
    }

    func tourShake(_ count: Int) -> some View { modifier(TourShake(count: count)) }

    func onboardingSurface() -> some View {
        font(Tour.body()).foregroundStyle(Tour.ink).tint(Tour.teal)
            .background(Tour.ground.ignoresSafeArea())
            .environment(\.colorScheme, .light)
            .toolbar(.hidden, for: .navigationBar)
    }
}

private struct TourShake: ViewModifier {
    let count: Int
    @Environment(\.accessibilityReduceMotion) var reduce
    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: CGFloat.zero, trigger: count) { [reduce] view, x in
            view.offset(x: reduce ? 0 : x)
        } keyframes: { _ in
            LinearKeyframe(-5, duration: 0.06)
            LinearKeyframe(5, duration: 0.09)
            LinearKeyframe(-4, duration: 0.08)
            LinearKeyframe(4, duration: 0.08)
            LinearKeyframe(0, duration: 0.06)
        }
    }
}

private struct TourHalo: ViewModifier {
    let active: Bool
    let radius: CGFloat
    let color: Color
    @Environment(\.accessibilityReduceMotion) var reduce
    func body(content: Content) -> some View {
        content.overlay {
            if active {
                RoundedRectangle(cornerRadius: radius).stroke(color, lineWidth: 2)
                    .padding(-2).allowsHitTesting(false)
                if !reduce {
                    TimelineView(.animation(minimumInterval: 1 / 30)) { tick in
                        let t = tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.7)
                        RoundedRectangle(cornerRadius: radius + 1)
                            .stroke(color.opacity(0.32 * max(0, 1 - t)), lineWidth: 10 * min(1, t))
                            .padding(-2 - 5 * min(1, t))
                    }.allowsHitTesting(false).accessibilityHidden(true)
                }
            }
        }
    }
}

// Read-only ideas and completed checklist items still convey information.
struct TourReadableButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct TourPill: ButtonStyle {
    var teal = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduce
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Tour.body(16.5, .semibold)).multilineTextAlignment(.center)
            .padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(Color.white)
            .background(teal ? Tour.teal : Tour.ink, in: Capsule())
            .shadow(color: Tour.ink.opacity(0.12), radius: 8, y: 5)
            .opacity(enabled ? (configuration.isPressed ? 0.84 : 1) : 0.42)
            .scaleEffect(configuration.isPressed && !reduce ? 0.98 : 1)
    }
}

struct TourProgress: View {
    let count: Int
    let step: Int
    let fraction: CGFloat
    var body: some View {
        HStack(spacing: 5) {
            ForEach(1...count, id: \.self) { i in
                Capsule().fill(Tour.color(0xE8E1D7))
                    .overlay(alignment: .leading) {
                        GeometryReader { geo in
                            Capsule().fill(Tour.teal).frame(
                                width: geo.size.width * (i < step ? 1 : i == step ? fraction : 0))
                        }
                    }
            }
        }.frame(height: 6).accessibilityElement(children: .ignore).accessibilityLabel("Step \(step) of \(count)")
    }
}

struct TourDots: View {
    var color = Tour.teal
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: reduce)) { tick in
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    let t = (tick.date.timeIntervalSinceReferenceDate - Double(i) * 0.15) / 1.2
                    Circle().fill(color).frame(width: 7, height: 7)
                        .opacity(reduce ? 1 : 0.65 - 0.35 * cos(t * 2 * Double.pi))
                }
            }
        }.accessibilityElement(children: .ignore).accessibilityLabel("Typing")
    }
}

struct TourMark: View {
    let size: CGFloat
    var circle = true
    var body: some View {
        Canvas { context, bounds in
            context.scaleBy(x: bounds.width / 1024, y: bounds.height / 1024)
            let bg = CGRect(x: 0, y: 0, width: 1024, height: 1024)
            context.fill(Path(roundedRect: bg, cornerRadius: circle ? 512 : 240), with: .color(Tour.ink))
            for upper in [true, false] {
                let box =
                    upper
                    ? CGRect(x: 159, y: 254, width: 475, height: 218)
                    : CGRect(x: 311, y: 498, width: 552, height: 242)
                let fill = GraphicsContext.Shading.color(upper ? Tour.color(0x34766A) : Tour.color(0x70E6C6))
                var path = Path(roundedRect: box, cornerRadius: box.height / 2)
                path.move(to: CGPoint(x: upper ? 214 : 800, y: upper ? 424 : 688))
                path.addLine(to: CGPoint(x: upper ? 194 : 817, y: upper ? 510 : 783))
                path.addLine(to: CGPoint(x: upper ? 300 : 700, y: upper ? 458 : 723))
                path.closeSubpath()
                context.fill(path, with: fill)
            }
            if !circle {
                for x in [473, 557, 641] {
                    context.fill(Path(ellipseIn: CGRect(x: x, y: 589, width: 60, height: 60)), with: .color(Tour.ink))
                }
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}
