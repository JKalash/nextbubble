import SwiftUI

enum PastePermissionHelp {
    static let instructions = "To stop repeated prompts, open NextBubble in iOS Settings and choose Paste from Other Apps → Allow. If the option is missing, first copy a message from another app with the keyboard open."
}

/// Guided lessons stay offline. Only the separate, explicitly started practice chat uses OpenAI.
struct OnboardingTour: View {
    var replay = false
    var exit: (() -> Void)? = nil
    let setup: () -> Void
    var lookAround: (() -> Void)?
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
            if page == 0 {
                Welcome(start: { show(1) }, skip: startSetup, exit: exit,
                        explore: { saved = 0; (exit ?? lookAround)?() })
            } else {
                Group {
                    if page == 6 { Recap(setup: startSetup) }
                    else { TourLesson(number: page, close: { show(0) }, next: { show(page + 1) }) }
                }.onboardingSurface()
            }
        }
        .id(page)
        .transition(
            reduce
                ? .opacity
                : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity)
        )
        .frame(maxWidth: 580).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct Welcome: View {
    let start: () -> Void
    let skip: () -> Void
    let exit: (() -> Void)?
    let explore: () -> Void
    private enum AfterSample { case setup, practise }
    @State private var afterSample: AfterSample?
    @State private var scenario: SampleScenario?
    @State private var practice = false
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                let arrangement = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                arrangement {
                    HStack(spacing: 8) {
                        if let exit {
                            Button(action: exit) {
                                Image(systemName: "xmark").frame(width: 44, height: 44)
                            }.accessibilityLabel("Close tour")
                        }
                        QuietBrand()
                    }
                    Spacer(minLength: 0)
                    Button("Set up now", action: skip).font(.subheadline.bold()).foregroundStyle(Quiet.muted)
                        .frame(minHeight: 44).accessibilityIdentifier("tour.skip")
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("Know what they mean.").font(.title.bold()).tracking(-0.9)
                    Text("Say what you mean.").font(Tour.serif(32, italic: true)).foregroundStyle(Quiet.clay)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                Text("Try the keyboard in a conversation. Which one feels familiar?")
                    .font(.body).foregroundStyle(Quiet.muted).lineSpacing(3)
                VStack(spacing: 10) {
                    ForEach(SampleScenario.allCases) { scene in
                        Button { scenario = scene } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                Text(scene.hook).font(.footnote.bold()).foregroundStyle(Quiet.deep)
                                SampleBubble(line: scene.incoming)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16).padding(.vertical, 14)
                            .background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("preview." + scene.rawValue)
                    }
                }
                Text("Fictional chats. No sign-in or permissions. Nothing you type here leaves this preview.")
                    .font(.footnote).foregroundStyle(Quiet.muted)
                VStack(alignment: .leading, spacing: 0) {
                    Button("Just look around first", action: explore).frame(minHeight: 44)
                    Button("Start my own chat") { practice = true }
                        .frame(minHeight: 44).accessibilityIdentifier("voice.start")
                    Button("Show me how it works", action: start).frame(minHeight: 44)
                        .accessibilityHint("Five guided examples, available offline")
                }
                .foregroundStyle(Quiet.deep).font(.subheadline.bold())
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
            .frame(maxWidth: 570).frame(maxWidth: .infinity)
        }
        .background(Quiet.paper.ignoresSafeArea()).foregroundStyle(Quiet.ink)
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(item: $scenario, onDismiss: {
            let action = afterSample
            afterSample = nil
            switch action {
            case .setup: skip()
            case .practise: practice = true
            case nil: break
            }
        }) { scene in
            SampleConversation(scene: scene, leave: { scenario = nil },
                               setup: { afterSample = .setup; scenario = nil },
                               practise: { afterSample = .practise; scenario = nil })
                .modifier(ConversationPrivacyCover())
        }
        .sheet(isPresented: $practice) { VoiceStudio(setup: { practice = false; skip() }) }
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
