import SwiftUI

private func discoveryLabel(_ key: String) -> String {
    NSLocalizedString(key, tableName: "Discovery", comment: "")
}

// Interface labels follow iOS. The fictional chat and its meanings follow the
// same reading language as practice, even when it differs from the interface.
struct DiscoveryChat {
    let practice: PracticeDialogue
    private let bundle: Bundle?

    init(_ lesson: PracticeDialogue = .current()) {
        practice = lesson
        bundle = lesson.language == .en ? nil : Bundle.main.url(forResource: lesson.language.rawValue, withExtension: "lproj")
            .flatMap { Bundle(url: $0) }
    }

    func callAsFunction(_ key: String) -> String {
        bundle?.localizedString(forKey: key, value: key, table: "Discovery") ?? key
    }
}

/// The demonstrations never use the pasteboard, photo library, or live requests.
private struct DiscoveryPage<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    var showHome = true
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { frame in
            VStack(alignment: .leading, spacing: 16) {
                if showHome {
                    Button { dismiss() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold)).frame(width: 18)
                            Text(discoveryLabel("Home")).font(Quiet.action)
                        }
                        .foregroundStyle(Quiet.muted).padding(.horizontal, 10).frame(minHeight: 44)
                    }
                    .padding(.leading, 10).padding(.top, max(0, 44 - frame.safeAreaInsets.top))
                }
                GeometryReader { body in
                    ScrollView {
                        content.padding(.horizontal, 22)
                            .padding(.bottom, max(0, 22 - frame.safeAreaInsets.bottom))
                            .frame(maxWidth: 570, minHeight: body.size.height)
                            .frame(maxWidth: .infinity)
                    }.scrollBounceBehavior(.basedOnSize)
                }
            }
        }
        .onboardingSurface().buttonStyle(.plain)
    }
}

private extension View {
    func draftField() -> some View {
        self.frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10).padding(.horizontal, 15)
            .background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Quiet.divider))
    }
}

private func heading(_ title: String, size: CGFloat = 32) -> some View {
    Text(title).font(Tour.heading(size)).tracking(-size * 0.02)
        .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
        .frame(maxWidth: .infinity, alignment: .leading).firstArrival()
}

private func advance(_ title: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Text(title).font(Tour.body(17, .semibold)).foregroundStyle(Quiet.paper)
            .padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 56)
            .background(Quiet.ink, in: Capsule())
    }
}

private func incoming(_ text: String) -> some View {
    Text(text).padding(.vertical, 9).padding(.horizontal, 13)
        .background(Quiet.bubble, in: UnevenRoundedRectangle(topLeadingRadius: 18,
            bottomLeadingRadius: 4, bottomTrailingRadius: 18, topTrailingRadius: 18))
}

private var copied: some View {
    Text(discoveryLabel("Copied")).font(Tour.body(11.5, .semibold)).foregroundStyle(Quiet.paper)
        .padding(.vertical, 2).padding(.horizontal, 8).background(Quiet.ink, in: RoundedRectangle(cornerRadius: 9))
}

private func interpretation(_ text: String, size: CGFloat = 16, vertical: CGFloat = 9) -> some View {
    Text(text).font(Tour.meaning(size)).foregroundStyle(Quiet.clay)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, vertical)
        .background(Quiet.card, in: RoundedRectangle(cornerRadius: 12))
}

private func suggestion(_ text: String, meaning: String? = nil) -> some View {
    VStack(alignment: .leading, spacing: 2) {
        Text(text)
        if let meaning { Text(meaning).font(Tour.meaning(14)).foregroundStyle(Quiet.clay) }
    }
    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10.5).padding(.horizontal, 13.5)
    .background(Quiet.mint, in: RoundedRectangle(cornerRadius: 14))
    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Quiet.teal, lineWidth: 1.5))
}

private struct DemoWindow<Chat: View, Strip: View>: View {
    var spacing: CGFloat = 6
    var vertical: CGFloat = 16
    var stripSpacing: CGFloat = 6
    @ViewBuilder var chat: Chat
    @ViewBuilder var strip: Strip

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: spacing) { chat }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, vertical).padding(.horizontal, 16)
            VStack(alignment: .leading, spacing: stripSpacing) { strip }
                .frame(maxWidth: .infinity, alignment: .leading).padding(10).background(Quiet.keys)
        }
        .background(Quiet.chat).clipShape(RoundedRectangle(cornerRadius: 26, style: .circular))
    }
}

/// Only aggregate preferences can change these fixed examples. Never display learned text.
private func styledDemo(_ original: String, language: ChatLanguage) -> String {
    do {
        let owner = try Vault.captureContext()
        return try owner.withCurrent {
            let typing = try TypingStyle.load()
            let edits = try EditMemory.load()
            let typingCues = typing.enabled ? typing.cues : []
            let cues = edits.hints(language: language, mixed: false, typing: typingCues)
            let lower = cues.contains(.lowercase) || (!cues.contains(.sentenceCase) && typingCues.contains(.lowercase))
            let noStop = cues.contains(.noPeriod) || (!cues.contains(.periods) && typingCues.contains(.noPeriod))
            let line = lower ? original.lowercased() : original
            return noStop && line.hasSuffix(".") ? String(line.dropLast()) : line
        }
    } catch { return original }
}

struct DiscoveryDeck: View {
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    private let chat = DiscoveryChat()
    @State private var liveText: String?
    private let headlines = [discoveryLabel("Help as you type."), discoveryLabel("Copy a message."), discoveryLabel("Write yours.\nSend theirs."),
                             discoveryLabel("Not sure what to say?"), discoveryLabel("Select it. Fix it.")]

    var body: some View {
        DiscoveryPage {
            VStack(alignment: .leading, spacing: 18) {
                if index == headlines.count {
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 12) {
                        heading(discoveryLabel("That’s the keyboard."), size: 34)
                        Text(discoveryLabel("It shows up when it can help.")).font(Tour.meaning(20)).foregroundStyle(Quiet.muted).firstArrival(0.4)
                    }
                    Spacer(minLength: 0)
                    advance(discoveryLabel("Done")) { dismiss() }
                } else {
                    VStack(alignment: .leading, spacing: 22) {
                        heading(headlines[index])
                        DemoWindow(spacing: index == 1 ? 6 : 8, stripSpacing: index >= 3 ? 8 : 6) {
                            thread
                        } strip: {
                            keyboard
                        }.firstArrival(0.3)
                    }.id(index)
                    Spacer(minLength: 0)
                    HStack(spacing: 0) {
                        ForEach(headlines.indices, id: \.self) { i in
                            Button { index = i } label: {
                                Capsule().fill(index == i ? Quiet.ink : Quiet.line)
                                    .frame(width: index == i ? 22 : 6, height: 6)
                                    .frame(width: 44, height: 44).contentShape(Rectangle())
                            }
                            .accessibilityLabel(headlines[i]).accessibilityValue(String(format: discoveryLabel("%lld of %lld"), i + 1, headlines.count))
                            .accessibilityAddTraits(index == i ? .isSelected : [])
                        }
                    }.frame(maxWidth: .infinity)
                    advance(discoveryLabel("Next")) { index += 1 }
                }
            }
            .background { Color.clear.contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 28).onEnded { value in
                let t = value.translation
                guard abs(t.width) > max(45, abs(t.height) * 1.4) else { return }
                index = min(headlines.count, max(0, index + (t.width < 0 ? 1 : -1)))
            }) }
        }
        .onAppear { liveText = styledDemo(chat.practice.suggested, language: chat.practice.language) }
    }

    @ViewBuilder private var thread: some View {
        switch index {
        case 0:
            incoming(chat.practice.question)
            HStack(spacing: 1) { Text(chat.practice.positive.first ?? ""); Caret() }.draftField()
        case 1:
            incoming(chat("we should talk later"))
            copied.firstArrival(0.9)
        case 2:
            incoming(chat("¿Nos vemos mañana?"))
            Text(chat("yes! around 7?")).draftField()
        case 3: incoming(chat("any chance you could cover my saturday shift? 🙏"))
        default: HighlightedDraft(chat: chat)
        }
    }

    @ViewBuilder private var keyboard: some View {
        switch index {
        case 0: suggestion(liveText ?? chat.practice.suggested).firstArrival(1.3)
        case 1:
            interpretation(chat("Something’s on their mind. Not urgent."), vertical: 8).firstArrival(1.5)
            suggestion(chat("sure, everything ok?")).firstArrival(2.2)
        case 2: suggestion(chat("¡sí! ¿sobre las 7?"), meaning: chat("yes! around 7?")).firstArrival(1.3)
        case 3:
            pills([discoveryLabel("Yes"), discoveryLabel("Maybe"), discoveryLabel("No")], selected: discoveryLabel("No")).firstArrival(1)
            suggestion(chat("can’t this saturday, sorry!")).firstArrival(1.8)
        default:
            pills([discoveryLabel("Shorter"), discoveryLabel("Warmer"), discoveryLabel("Clearer")], selected: discoveryLabel("Shorter")).firstArrival(1.5)
            suggestion(chat("want to meet up next week?")).firstArrival(2.2)
        }
    }

    private func pills(_ options: [String], selected: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { choices(options, selected: selected) }.fixedSize()
            VStack(alignment: .leading, spacing: 6) { choices(options, selected: selected) }
        }
    }

    private func choices(_ options: [String], selected: String) -> some View {
        ForEach(options, id: \.self) { label in
            Text(label).font(Quiet.label).foregroundStyle(label == selected ? Quiet.paper : Quiet.ink)
                .padding(.horizontal, 14).frame(minHeight: 34)
                .background(label == selected ? Quiet.ink : Quiet.card, in: Capsule())
                .accessibilityAddTraits(label == selected ? .isSelected : [])
        }
    }
}

private struct Caret: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var blink = false
    var body: some View {
        Capsule().fill(Quiet.teal).frame(width: 2, height: 16).opacity(blink ? 0.25 : 1)
            .onAppear {
                if !reduce { withAnimation(.easeInOut(duration: 0.5).repeatForever()) { blink = true } }
            }.accessibilityHidden(true)
    }
}

private struct HighlightedDraft: View {
    let chat: DiscoveryChat
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var shown = false
    var body: some View {
        var tail = AttributedString(chat("i was thinking maybe we could possibly meet up at some point next week if you want"))
        tail.backgroundColor = Tour.color(0x0A5FD0).opacity(0.22)
        if !shown && !reduce { tail.foregroundColor = Color.clear; tail.backgroundColor = Color.clear }
        return Text(AttributedString(chat("ok so ")) + tail).lineSpacing(3.5).draftField()
            .task {
                do { try await Task.sleep(for: .seconds(0.9)) } catch { return }
                withAnimation(.easeInOut(duration: 0.6)) { shown = true }
            }
    }
}

struct DiscoveryShare: View {
    var onComplete: (() -> Void)? = nil
    private enum Stage { case intro, preview, sheet, context }
    @Environment(\.dismiss) private var dismiss
    @State private var stage = Stage.intro
    private let chat = DiscoveryChat()
    @State private var reply: String?

    var body: some View {
        DiscoveryPage(showHome: onComplete == nil) {
            VStack(alignment: .leading, spacing: 20) {
                switch stage {
                case .intro:
                    VStack(alignment: .leading, spacing: 22) {
                        heading(discoveryLabel("One message isn’t always enough."))
                        DemoWindow {
                            incoming(chat("yeah 😅"))
                            copied
                        } strip: {
                            interpretation(chat("“Yeah” to what?"), size: 17).firstArrival(1.3)
                        }.firstArrival(0.4)
                    }
                    Spacer(minLength: 0)
                    advance(discoveryLabel("Take a screenshot")) { stage = .preview }.firstArrival(1.8)
                    if onComplete == nil {
                        NavigationLink(value: CompanionRoute.shortcut) {
                            Label("Capture with Back Tap", systemImage: "bolt").font(Quiet.action)
                                .frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(Quiet.deep)
                        }.accessibilityIdentifier("share.shortcut")
                    }
                case .preview:
                    VStack(alignment: .leading, spacing: 22) {
                        heading(discoveryLabel("Tap it. Share it."))
                        transcript
                        ScreenshotThumbnail { stage = .sheet }
                    }
                case .sheet:
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 16) {
                        heading(discoveryLabel("Pick NextBubble."))
                        ShareSheetSample { stage = .context }.firstArrival(0.3, rise: 60)
                        Text(discoveryLabel("iOS share sheet · simulated")).font(Tour.body(12))
                            .foregroundStyle(Quiet.muted).frame(maxWidth: .infinity)
                    }
                case .context:
                    VStack(alignment: .leading, spacing: 16) {
                        heading(discoveryLabel("Now it sees the chat."))
                        transcript
                        VStack(alignment: .leading, spacing: 9) {
                            interpretation(chat("Sam’s up for the picnic on Sunday.")).firstArrival(1.9)
                            suggestion(reply ?? chat("perfect, i’ll bring the snacks")).firstArrival(2.4)
                        }.padding(10).background(Quiet.keys, in: RoundedRectangle(cornerRadius: 22))
                        Text(discoveryLabel("Not sure who said what? It asks you.")).font(Tour.body(14))
                            .foregroundStyle(Quiet.muted).firstArrival(3.1)
                    }
                    Spacer(minLength: 0)
                    advance(discoveryLabel(onComplete == nil ? "Done" : "Next")) {
                        if let onComplete { onComplete() } else { dismiss() }
                    }.firstArrival(3.3)
                }
            }.id(stage)
        }
        .onAppear { reply = styledDemo(chat("perfect, i’ll bring the snacks"), language: chat.practice.language) }
    }

    private var transcript: some View {
        VStack(spacing: 5) {
            Text("Sam").font(Quiet.action)
            FirstBubble(text: chat("picnic sunday?")).firstArrival()
            FirstBubble(text: chat("only if it’s not raining"), mine: true).firstArrival(0.35)
            FirstBubble(text: chat("i just saw the forecast ☀️")).firstArrival(0.7)
            FirstBubble(text: chat("still want to go? 😅"), mine: true).firstArrival(1.05)
            FirstBubble(text: chat("yeah 😅")).firstArrival(1.4)
        }.padding(12).background(Quiet.chat, in: RoundedRectangle(cornerRadius: 22))
    }
}

struct Pulse: ViewModifier {
    var radius: CGFloat = 14
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var radiating = false

    func body(content: Content) -> some View {
        content.background {
            if !reduce {
                RoundedRectangle(cornerRadius: radiating ? radius + 8 : radius)
                    .fill(Quiet.ring.opacity(radiating ? 0 : 1))
                    .padding(radiating ? -8 : 0)
                    .onAppear {
                        withAnimation(.easeOut(duration: 1.08).delay(0.72).repeatForever(autoreverses: false)) {
                            radiating = true
                        }
                    }
            }
        }
    }
}

private struct ScreenshotThumbnail: View {
    let pick: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var flash = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 26).fill(Color.white).opacity(flash ? 0.9 : 0)
                .task {
                    guard !reduce else { return }
                    withAnimation(.easeIn(duration: 0.07)) { flash = true }
                    do { try await Task.sleep(for: .milliseconds(70)) } catch { return }
                    withAnimation(.easeOut(duration: 0.63)) { flash = false }
                }.accessibilityHidden(true)
            Button(action: pick) {
                VStack(spacing: 5) {
                    stripe(0.7, mine: false)
                    stripe(0.55, mine: true)
                    stripe(0.62, mine: false)
                    stripe(0.4, mine: false)
                    stripe(0.3, mine: true)
                }
                .padding(.horizontal, 12).padding(.vertical, 14)
                .frame(width: 120, height: 220, alignment: .top)
                .background(Quiet.chat, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white, lineWidth: 4))
                .modifier(Pulse())
                .shadow(color: .black.opacity(0.25), radius: 15, y: 10)
            }
            .accessibilityLabel(discoveryLabel("Screenshot preview")).firstArrival(0.6)
        }.frame(minHeight: 220)
    }

    private func stripe(_ fraction: CGFloat, mine: Bool) -> some View {
        Capsule().fill(mine ? Quiet.teal : Quiet.bubble).frame(width: fraction * 96, height: 12)
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }
}

private struct ShareSheetSample: View {
    let pick: () -> Void
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { icons }
            LazyVGrid(columns: [.init(.adaptive(minimum: 72), spacing: 14)], spacing: 14) { icons }
        }
        .foregroundStyle(.black).padding(.vertical, 18).padding(.horizontal, 14)
        .background(Tour.color(0xF2F2F7), in: RoundedRectangle(cornerRadius: 26))
    }

    @ViewBuilder private var icons: some View {
        icon(discoveryLabel("Messages"), 0x34C759).accessibilityHidden(true)
        icon("Mail", 0x4C9BF0).accessibilityHidden(true)
        Button(action: pick) { icon("NextBubble", 0x1C1B20, target: true) }
        icon(discoveryLabel("Notes"), 0xF5C84B).accessibilityHidden(true)
    }

    private func icon(_ name: String, _ color: UInt32, target: Bool = false) -> some View {
        VStack(spacing: 6) {
            let square = RoundedRectangle(cornerRadius: 14).fill(Tour.color(color)).frame(width: 58, height: 58)
            if target {
                square.overlay {
                    ZStack {
                        Capsule().fill(Tour.color(0xF7F3EC)).frame(width: 13.36, height: 8.5).offset(x: -3, y: -3)
                        Capsule().fill(Tour.color(0x5FC3A8)).frame(width: 13.36, height: 8.5).offset(x: 3, y: 3.64)
                    }
                }.modifier(Pulse())
            } else { square }
            Text(name).font(.system(size: 11)).fixedSize()
        }.frame(maxWidth: .infinity)
    }
}
