import SwiftUI

enum PastePermissionHelp {
    static let instructions = "To stop repeated prompts, open NextBubble in iOS Settings and choose Paste from Other Apps → Allow. If the option is missing, first copy a message from another app with the keyboard open."
}

/// Guided lessons stay offline. Only the separate, explicitly started practice chat uses OpenAI.
struct OnboardingTour: View {
    var replay = false
    var exit: (() -> Void)? = nil
    let setup: () -> Void
    @AppStorage("nextBubbleTourMoment") private var saved = 0
    @State private var replayPage = 0
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var page: Int { replay ? replayPage : (0...6).contains(saved) ? saved : 0 }

    private func show(_ number: Int) {
        withAnimation(reduce ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.32)) {
            if replay { replayPage = number } else { saved = number }
        }
    }

    private func startSetup() {
        saved = 0
        setup()
    }

    var body: some View {
        Group {
            switch page {
            case 0:
                Welcome(start: { show(1) }, skip: startSetup, exit: exit)
            case 6:
                Recap(setup: startSetup)
            default:
                TourLesson(number: page, close: { show(0) }, next: { show(page + 1) })
            }
        }
        .id(page)
        .transition(
            reduce
                ? .opacity
                : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity)
        )
        .frame(maxWidth: 580).frame(maxWidth: .infinity, maxHeight: .infinity)
        .onboardingSurface()
    }
}

private struct Welcome: View {
    let start: () -> Void
    let skip: () -> Void
    let exit: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var stage = 0
    @State private var drift = false
    @State private var practice = false
    private let idea = "claro! a qué hora quedamos? 🙌"

    var body: some View {
        GeometryReader { geo in
            let roomy = geo.size.height > 800
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 9) {
                        if let exit {
                            Button(action: exit) {
                                Image(systemName: "xmark").frame(width: 44, height: 44)
                            }.accessibilityLabel("Close tour").padding(.leading, -12)
                        }
                        TourMark(size: 28, circle: false)
                        Text("NextBubble").font(Tour.serif(19)).tracking(-0.2)
                        Spacer(minLength: 0)
                        Button("Skip to setup", action: skip).font(Tour.body(13.5, .semibold))
                            .foregroundStyle(Tour.soft).frame(minHeight: 44).accessibilityIdentifier("tour.skip")
                    }
                    demo(roomy: roomy)
                        .padding(.top, roomy ? 16 : 9)
                    (Text("Your words. ")
                        + Text("Your way.").font(Tour.serif(40, italic: true)).foregroundColor(Tour.teal))
                        .font(Tour.serif(40)).tracking(-0.8).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader).padding(.top, roomy ? 37 : 26)
                    Text(
                        "Try a conversation of your own. Write what you mean, get help with the wording and see what NextBubble picks up about your style."
                    )
                    .font(Tour.body(15.5)).foregroundStyle(Tour.muted).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, roomy ? 14 : 9)
                    Spacer(minLength: roomy ? 26 : 16)
                    Button("Start my own chat") { practice = true }
                        .buttonStyle(TourPill()).accessibilityIdentifier("voice.start")
                    Button("Show me how it works", action: start)
                        .font(Tour.body(15, .semibold)).frame(maxWidth: .infinity, minHeight: 50)
                    Text("5 guided examples · No account needed")
                        .font(Tour.body(12.5)).foregroundStyle(Tour.soft).frame(maxWidth: .infinity)
                }
                .padding(.horizontal, geo.size.width < 375 ? 16 : 24)
                .padding(.top, 8).padding(.bottom, 12)
                .frame(minHeight: geo.size.height)
            }.scrollIndicators(.hidden)
        }
        .sheet(isPresented: $practice) {
            VoiceStudio(setup: { practice = false; skip() })
        }
        .task(id: reduce || voiceOver || practice) {
            guard !practice else { return }
            if reduce || voiceOver {
                stage = 5
                return
            }
            withAnimation(.easeInOut(duration: 2.5).repeatForever(autoreverses: true)) { drift = true }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(1150)) } catch { return }
                withAnimation(.spring(duration: 0.55, bounce: 0.18)) { stage = (stage + 1) % 7 }
            }
        }
    }

    // Reserve all four footprints so the buttons below the demo never move.
    private func demo(roomy: Bool) -> some View {
        VStack(alignment: .leading, spacing: roomy ? 9 : 6) {
            HStack(spacing: 10) {
                Text("LU").font(Tour.body(12.5, .bold)).foregroundStyle(Tour.color(0x8E2F52))
                    .frame(minWidth: 34, minHeight: 34).background(Tour.color(0xF7DCE4), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Lucía").font(Tour.body(14.5, .bold))
                    Text("in any chat app").font(Tour.body(11.5)).foregroundStyle(Tour.soft)
                }
            }
            Divider()
            bubble("¿vienes el sábado a la cena? 🎉", mine: false).arrival(stage >= 1, reduce)
            Label("Are you coming to dinner Saturday?", systemImage: "eye")
                .font(Tour.serif(14, italic: true)).foregroundStyle(Tour.peach)
                .arrival(stage >= 2, reduce)
            Spacer(minLength: 4)
            ZStack(alignment: .leading) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("IDEA 1 OF 3")
                        Spacer()
                        Text("SWIPE")
                    }.font(Tour.body(10.5, .bold)).tracking(0.8).foregroundStyle(Tour.teal)
                    Text(idea).font(Tour.body(15, .semibold))
                    Text("Sure! What time are we meeting?").font(Tour.serif(13.5, italic: true)).foregroundStyle(
                        Tour.peach)
                }
                .padding(.horizontal, 13).padding(.vertical, 10)
                .background(Tour.wash, in: RoundedRectangle(cornerRadius: 18))
                .arrival(stage >= 4, reduce)
                if stage == 3 { TourDots().padding(12).background(Tour.wash, in: Capsule()) }
            }
            bubble(idea, mine: true).frame(maxWidth: .infinity, alignment: .trailing).arrival(stage >= 5, reduce)
        }
        .padding(16).frame(maxWidth: .infinity, minHeight: roomy ? 328 : 288, alignment: .topLeading)
        .tourCard(28)
        .overlay(alignment: .bottomTrailing) {
            ZStack {
                spark(18)
                spark(10).offset(x: -24, y: 16)
            }.offset(x: -12, y: 10)
        }
        .offset(y: drift && !reduce && !voiceOver ? -5 : 0)
    }

    private func bubble(_ label: String, mine: Bool) -> some View {
        Text(label).font(Tour.body(15, mine ? .medium : .regular))
            .foregroundStyle(mine ? Color.white : Tour.ink)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(
                mine ? Tour.teal : Tour.bubble,
                in: UnevenRoundedRectangle(
                    topLeadingRadius: 20, bottomLeadingRadius: mine ? 20 : 6,
                    bottomTrailingRadius: mine ? 6 : 20, topTrailingRadius: 20))
    }
}

extension View {
    fileprivate func arrival(_ visible: Bool, _ reduce: Bool) -> some View {
        opacity(visible ? 1 : 0).offset(y: visible || reduce ? 0 : -14)
            .scaleEffect(visible || reduce ? 1 : 0.96).accessibilityHidden(!visible)
    }
}

private func spark(_ size: CGFloat) -> some View {
    Image(systemName: "sparkle").font(.system(size: size)).foregroundStyle(Tour.gold).accessibilityHidden(true)
}

private func tourTag(_ label: String, _ ink: Color = Tour.purple, _ wash: Color = Tour.lavender) -> some View {
    Text(label).font(Tour.body(12.5, .semibold)).foregroundStyle(ink)
        .padding(.vertical, 7).padding(.horizontal, 12).background(wash, in: Capsule())
}

private func tourFooter(_ title: String, _ detail: String, _ action: @escaping () -> Void) -> some View {
    VStack(spacing: 10) {
        Button(action: action) {
            HStack {
                Text(title)
                Image(systemName: "arrow.right").accessibilityHidden(true)
            }
        }.buttonStyle(TourPill())
        Text(detail).font(Tour.body(12.5)).foregroundStyle(Tour.soft).multilineTextAlignment(.center)
    }.frame(maxWidth: .infinity)
}

private struct TagWrap: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? 340, subviews, nil)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _ = arrange(bounds.width, subviews, bounds.origin)
    }

    private func arrange(_ width: CGFloat, _ views: Subviews, _ origin: CGPoint?) -> CGSize {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var height: CGFloat = 0
        for view in views {
            let size = view.sizeThatFits(.init(width: width, height: nil))
            if x > 0 && x + size.width > width {
                y += height + 7
                x = 0
                height = 0
            }
            if let origin {
                view.place(at: CGPoint(x: origin.x + x, y: origin.y + y), proposal: .init(size))
            }
            height = max(height, size.height)
            x += size.width + 7
        }
        return CGSize(width: width, height: y + height)
    }
}

private struct Recap: View {
    let setup: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var visible = false
    private let moves: [(String, String, Color, Color)] = [
        ("Copy, pick, send", "Copy their message. Three ideas appear. You press send.", Tour.wash, Tour.teal),
        ("Peach means “what it says”", "Every other language gets a meaning in English.", Tour.peachWash, Tour.peach),
        ("Type, pause, Use", "Write in English, get it in their language.", Tour.wash, Tour.teal),
        (
            "Screenshot for the full story", "Share → NextBubble when one message isn’t enough.",
            Tour.color(0xE3E0F7), Tour.color(0x43378A)
        ),
        ("Lightbulb when unsure", "A calm second opinion before you reply.", Tour.color(0xFFF3DA), Tour.ochre),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                ZStack {
                    spark(54).scaleEffect(visible || reduce ? 1 : 0.2)
                    spark(16).offset(x: -62, y: -18)
                    spark(12).offset(x: 62, y: 16)
                }.animation(reduce ? nil : .spring(duration: 0.8, bounce: 0.32), value: visible)
                Text("50 SPARKS · ALL FIVE MOMENTS").tracking(1).font(Tour.body(12, .bold)).foregroundStyle(
                    Tour.ochre)
                (Text("You’ve got ")
                    + Text("the basics.").font(Tour.serif(34, italic: true)).foregroundColor(Tour.teal))
                    .font(Tour.serif(34)).tracking(-0.6).multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(moves.indices, id: \.self) { i in
                        let move = moves[i]
                        HStack(spacing: 12) {
                            Text("\(i+1)").font(Tour.serif(17)).foregroundStyle(move.3)
                                .frame(minWidth: 36, minHeight: 36).background(
                                    move.2, in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(move.0).font(Tour.body(14.5, .bold))
                                Text(move.1).font(Tour.body(12.5)).foregroundStyle(Tour.muted)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.padding(.vertical, 9).accessibilityElement(children: .combine)
                            .arrival(visible, reduce)
                            .animation(
                                .easeOut(duration: reduce ? 0.15 : 0.5).delay(reduce ? 0 : 0.15 + Double(i) * 0.08),
                                value: visible)
                        if i < 4 { Divider() }
                    }
                }.padding(.horizontal, 16).padding(.vertical, 6).tourCard(24).padding(.top, 8)
                VStack(alignment: .leading, spacing: 9) {
                    Text("You’ll discover these as you go").font(Tour.body(12, .bold)).foregroundStyle(Tour.soft)
                    TagWrap {
                        tourTag("Polish my draft")
                        tourTag("Remember my wording")
                        tourTag("Saved chats")
                        tourTag("Highlight to translate")
                        tourTag("Group plans")
                    }
                }.padding(.vertical, 7)
                tourFooter("Set up my keyboard", "About 3 minutes. We check every step with you.", setup)
            }.padding(.horizontal, 22).padding(.vertical, 10)
        }.onAppear { visible = true }
    }
}
