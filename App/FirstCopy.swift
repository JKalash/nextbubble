import SwiftUI

struct FirstCopy: View {
    @AppStorage(FirstRun.key("pasteSettingsOpened")) private var settingsOpened = false
    @Binding var trip: Double
    let finish: () -> Void
    private enum Stage { case chat, menu, ideas, editing, sent, screenshot, permission }
    @State private var stage = Stage.chat
    @State private var visited = false
    @State private var external = false
    @State private var failed = false
    @State private var index = 0
    @State private var draft = ""
    @State private var lesson = PracticeDialogue.current()
    @FocusState private var editing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.dynamicTypeSize) private var typeSize

    private var message: String { lesson.foreign.copyQuestion }
    private var chat: DiscoveryChat { DiscoveryChat(lesson) }
    private func option(_ language: PracticeDialogue) -> String {
        switch index {
        case 0: language.copyReply
        case 1: DiscoveryChat(language)("could we do 8:30 instead?")
        default: DiscoveryChat(language)("let me check my shift first 🙏")
        }
    }

    var body: some View {
        Group {
            switch stage {
            case .permission: permission
            case .screenshot:
                DiscoveryShare(onComplete: {
                    trip = Date().timeIntervalSince1970
                    stage = .permission
                })
            default: conversation
            }
        }
        .onAppear {
            external = SetupDetection.current().crossAppPaste
            if trip != 0 {
                stage = .permission
                visited = settingsOpened && external
            } else { settingsOpened = false }
        }
    }

    private var instruction: LocalizedStringKey {
        switch stage {
        case .chat, .menu: "Hold the last message."
        case .ideas: "Pick a reply."
        case .editing: "Change it or send it."
        default: "That’s copy help."
        }
    }

    private var conversation: some View {
        VStack(spacing: 0) {
            Text(instruction).font(Quiet.sans(25, .semibold)).tracking(-0.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22).padding(.bottom, 8).background(Quiet.paper)
            FirstContact(lucia: true)
            ScrollView {
                VStack(spacing: 7) {
                    FirstBubble(text: chat("guess who just got two tickets 👀")).firstArrival()
                    FirstBubble(text: chat("wait for the rooftop gig??"), mine: true).firstArrival(0.65)
                    FirstBubble(text: chat("yesss and we’re on the list 🤭")).firstArrival(1.3)
                    FirstBubble(text: chat("i thought it was sold out 😭"), mine: true).firstArrival(2)
                    if stage == .chat || stage == .menu {
                        Button { stage = .menu } label: { FirstBubble(text: message) }
                            .buttonStyle(.plain)
                            .simultaneousGesture(LongPressGesture(minimumDuration: 0.35).onEnded { _ in stage = .menu })
                            .accessibilityIdentifier("paste.message")
                            .firstArrival(stage == .chat ? 2.8 : 0)
                        if stage == .menu {
                            Button(action: copySample) {
                                Label("Copy", systemImage: "doc.on.doc").font(Quiet.action)
                                    .padding(.horizontal, 22).frame(minHeight: 46)
                                    .background(Quiet.card, in: Capsule())
                            }.buttonStyle(.plain).accessibilityIdentifier("paste.copy")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        FirstBubble(text: message)
                        if stage == .sent {
                            FirstBubble(text: draft, mine: true).firstArrival()
                        } else {
                            Text(verbatim: lesson.copyQuestion).font(Tour.meaning(17)).foregroundStyle(Quiet.clay)
                                .frame(maxWidth: .infinity, alignment: .leading).firstArrival()
                        }
                    }
                }.padding(.horizontal, 14).padding(.vertical, 12)
            }.defaultScrollAnchor(.bottom)
            if stage == .ideas { ideas.firstArrival(0.45, rise: 35) }
            if stage == .editing { composer }
            if stage == .sent {
                Button("Next") { stage = .screenshot }.buttonStyle(FirstButton()).padding(18).firstArrival(0.6)
            }
        }.background(Quiet.chat)
    }

    private func copySample() {
        UIPasteboard.general.setItems([["public.utf8-plain-text": message,
                                        KeyboardPracticeSample.marker: Data("lucia".utf8)]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
        stage = .ideas
    }

    private func move(_ by: Int) {
        withAnimation(reduce ? nil : .easeInOut(duration: 0.18)) { index = (index + by + 3) % 3 }
    }

    private var ideas: some View {
        VStack(spacing: 6) {
            HStack {
                Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 48, height: 44) }
                    .accessibilityLabel("Previous reply")
                Text("\(index + 1)/3").font(Quiet.action).monospacedDigit()
                Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 48, height: 44) }
                    .accessibilityLabel("Next reply").accessibilityIdentifier("paste.next")
            }.foregroundStyle(Quiet.deep)
            Button {
                draft = option(lesson.foreign)
                #if NEXTBUBBLE_REVENUECAT
                ProInvitation.recordPracticeInsert()
                #endif
                stage = .editing
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: option(lesson.foreign)).font(Quiet.headline)
                    Text(verbatim: option(lesson)).font(Tour.meaning(15)).foregroundStyle(Quiet.clay)
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Quiet.mint, in: RoundedRectangle(cornerRadius: 14))
                    .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Quiet.teal, lineWidth: 1.5) }
            }.buttonStyle(.plain).accessibilityIdentifier("paste.insert")
            .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
                let d = value.translation
                if abs(d.width) > abs(d.height) { move(d.width < 0 ? 1 : -1) }
            })
            if !typeSize.isAccessibilitySize {
                ViewThatFits(in: .vertical) {
                    sampleKeys
                    Color.clear.frame(height: 0)
                }.frame(maxHeight: 143)
            }
        }.padding(.horizontal, 8).padding(.bottom, 10).background(Quiet.keys.ignoresSafeArea(edges: .bottom))
    }

    private var composer: some View {
        VStack(spacing: 6) {
            Text("Practice chat").font(Quiet.caption).foregroundStyle(Quiet.muted)
            HStack {
                Button { editing = false; stage = .ideas } label: {
                    Image(systemName: "chevron.left").frame(width: 44, height: 44)
                }.accessibilityLabel("Pick a reply.")
                TextField("Message", text: $draft, axis: .vertical)
                    .lineLimit(1...3).focused($editing).accessibilityIdentifier("paste.draft")
                    .padding(12).background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
                Button {
                    editing = false
                    stage = .sent
                } label: {
                    Image(systemName: "arrow.up").frame(width: 44, height: 44)
                        .foregroundStyle(Quiet.onTeal).background(Quiet.teal, in: Circle())
                }.disabled(!draft.hasVisibleText).accessibilityLabel("Send in practice").accessibilityIdentifier("paste.send")
            }
        }.padding(10).background(Quiet.paper)
    }

    private var sampleKeys: some View {
        VStack(spacing: 8) {
            ForEach(["qwertyuiop", "asdfghjkl", "zxcvbnm"], id: \.self) { row in
                HStack(spacing: 5) {
                    ForEach(Array(row), id: \.self) { letter in
                        Text(String(letter)).font(Quiet.sans(18)).frame(maxWidth: 33).frame(height: 42)
                            .background(Quiet.key, in: RoundedRectangle(cornerRadius: 6))
                            .shadow(color: Quiet.pair(0xABA396, 0x18171A), radius: 0, y: 1)
                    }
                }
            }
        }.accessibilityHidden(true)
    }

    private var permission: some View {
        FirstPage {
            VStack(alignment: .leading, spacing: 24) {
                if external {
                    Text("Let it see what you copy.").font(Quiet.sans(32, .semibold)).tracking(-0.64).firstArrival()
                    HStack {
                        Text("Paste from Other Apps")
                        Spacer()
                        Text("Allow").foregroundStyle(Tour.color(0x0A5FD0)).firstArrival(1.5)
                    }.font(.system(size: 17)).foregroundStyle(.black).padding(.horizontal, 14).padding(.vertical, 13)
                        .background(.white, in: RoundedRectangle(cornerRadius: 12))
                        .padding(14).background(Tour.color(0xF2F2F7), in: RoundedRectangle(cornerRadius: 20)).firstArrival(0.5)
                    Text("Otherwise iOS asks every time.").font(Quiet.text).foregroundStyle(Quiet.muted).firstArrival(2)
                } else {
                    Text("Copy a word from Notes.").font(Quiet.sans(32, .semibold)).tracking(-0.64).firstArrival()
                    Text("Type popcorn in Notes, copy it, then come back here.").font(Quiet.sans(18)).firstArrival(0.4)
                    Text("Tap Check paste, then Allow Paste if asked. This checks once without saving or sending the text.")
                        .font(Quiet.text).foregroundStyle(Quiet.muted).firstArrival(0.8)
                    if failed {
                        Text("Copy only the word popcorn and allow paste.").font(Quiet.caption)
                        PasteButton(payloadType: String.self) { items in
                            guard items.count == 1, SetupDetection.recordPracticeWord(items[0]) else { return }
                            external = true
                            failed = false
                        }.accessibilityIdentifier("setup.pasteOnce")
                        Button("Already denied paste? Open Settings", action: openSettings)
                            .font(Quiet.action).foregroundStyle(Quiet.deep).frame(minHeight: 44)
                    }
                }
            }
            Spacer(minLength: 24)
            if !external {
                Button("Check paste") {
                    external = SetupDetection.checkOtherAppPaste()
                    failed = !external
                }.buttonStyle(FirstButton())
            } else if visited {
                Button("I chose Allow") { SetupDetection.confirmAllow(); finish() }.buttonStyle(FirstButton())
                Button("Missing that setting? Try again") {
                    settingsOpened = false
                    visited = false
                    external = false
                    failed = false
                    trip = Date().timeIntervalSince1970
                }.font(Quiet.action).foregroundStyle(Quiet.deep).frame(minHeight: 44)
            } else {
                Button("Open Settings", action: openSettings).buttonStyle(FirstButton()).firstArrival(1)
            }
            Button("Later", action: finish).font(Quiet.sans(13))
                .foregroundStyle(Quiet.muted).frame(maxWidth: .infinity, minHeight: 44).padding(.top, 8)
        }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        trip = Date().timeIntervalSince1970
        settingsOpened = external
        #if ONBOARDING_TESTS
        if SetupDetection.advanceFixture(to: 0) { visited = external; return }
        #endif
        UIApplication.shared.open(url) { success in
            visited = success && external
            if !success { settingsOpened = false }
        }
    }
}
