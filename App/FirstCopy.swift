import SwiftUI

struct FirstCopy: View {
    @AppStorage(FirstRun.key("pasteSettingsOpened")) private var settingsOpened = false
    @Binding var trip: Double
    let finish: () -> Void
    @State private var stage = 0
    @State private var visited = false
    @State private var external = false
    @State private var failed = false
    @State private var lowercase = false
    @State private var lesson = PracticeDialogue.lesson(Preferences().primary)
    private var message: String { lesson.foreign.copyQuestion }
    private var reply: String {
        let text = lesson.foreign.copyReply
        return lowercase ? text.lowercased() : text
    }

    var body: some View {
        Group {
            if stage == 3 { permission } else { conversation }
        }
        .onAppear {
            lesson = .current()
            external = SetupDetection.current().crossAppPaste
            if trip != 0 {
                stage = 3
                visited = settingsOpened && external
            } else { settingsOpened = false }
            if let owner = try? Vault.captureContext(),
               let cues = try? owner.withCurrent({ try EditMemory.load().hints(language: lesson.foreign.language, mixed: false) }) {
                lowercase = cues.contains(.lowercase)
            }
        }
    }

    private var conversation: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text([String(localized: "Oh, and one more thing."), String(localized: "Tap the reply."), String(localized: "That’s copy help.")][min(stage, 2)])
                    .font(Quiet.sans(26, .semibold)).tracking(-0.52).firstArrival().id(stage)
                if stage == 0 { Text("Tap the message to copy it.").foregroundStyle(Quiet.muted).firstArrival(1.4) }
            }.padding(.horizontal, 22).padding(.bottom, 6)
                .frame(maxWidth: .infinity, alignment: .leading).background(Quiet.paper)
            FirstContact(lucia: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        guard stage == 0 else { return }
                        UIPasteboard.general.setItems([["public.utf8-plain-text": message,
                                                        KeyboardPracticeSample.marker: Data("lucia".utf8)]],
                            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
                        stage = 1
                    } label: { FirstBubble(text: message) }
                        .buttonStyle(.plain).accessibilityIdentifier("paste.copy")
                    if stage > 0 {
                        Text("Copied").font(Quiet.sans(12, .semibold)).foregroundStyle(Quiet.paper)
                            .padding(.horizontal, 9).padding(.vertical, 3).background(Quiet.ink, in: Capsule()).firstArrival()
                    }
                }.padding(.horizontal, 14).padding(.vertical, 12)
            }.defaultScrollAnchor(.bottom)
            if stage > 0 {
                Text(stage == 1 ? String(localized: "Message") : reply).font(Quiet.sans(16)).foregroundStyle(stage == 1 ? Quiet.muted : Quiet.ink)
                    .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
                    .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Quiet.divider) }
                    .padding(.horizontal, 10).padding(.vertical, 8).background(Quiet.paper)
                    .overlay(alignment: .top) { Quiet.divider.frame(height: 1) }
                keypad.firstArrival(rise: 60)
            }
        }.background(Quiet.chat)
    }

    private var keypad: some View {
        VStack(spacing: 8) {
            Text(verbatim: lesson.copyQuestion).font(Tour.meaning(17)).foregroundStyle(Quiet.clay)
                .padding(.vertical, 9).padding(.horizontal, 12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Quiet.card, in: RoundedRectangle(cornerRadius: 14)).firstArrival(0.5)
            if stage == 1 {
                Button {
                    #if NEXTBUBBLE_REVENUECAT
                    ProInvitation.recordPracticeInsert()
                    #endif
                    stage = 2
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reply)
                        Text(verbatim: lesson.copyReply).font(Tour.meaning(14)).foregroundStyle(Quiet.clay)
                    }.padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Quiet.mint, in: RoundedRectangle(cornerRadius: 14))
                        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Quiet.teal, lineWidth: 1.5) }
                }.buttonStyle(.plain).accessibilityIdentifier("paste.insert").modifier(Pulse()).firstArrival(1.4)
            } else {
                HStack(spacing: 10) {
                    Text("In the box. Nothing sent.").font(Quiet.sans(13)).foregroundStyle(Quiet.muted)
                    Spacer()
                    Button("Next") {
                        trip = Date().timeIntervalSince1970
                        stage = 3
                    }.buttonStyle(FirstButton(height: 46, size: 15))
                        .fixedSize().firstArrival(0.6)
                }.padding(.horizontal, 4)
            }
            ViewThatFits(in: .vertical) {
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
                Color.clear.frame(height: 0)
            }
        }.padding(.horizontal, 6).padding(.top, 8).padding(.bottom, 10).background(Quiet.keys.ignoresSafeArea(edges: .bottom))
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
