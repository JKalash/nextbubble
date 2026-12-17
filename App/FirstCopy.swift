import SwiftUI

struct FirstCopy: View {
    let finish: () -> Void
    @State private var stage = 0
    @State private var visited = false
    @State private var external = false
    @State private var failed = false
    @State private var lowercase = false
    private let message = "¿Te viene bien el sábado a las 8?"
    private var reply: String { lowercase ? "sí, perfecto. ¡nos vemos!" : "Sí, perfecto. ¡Nos vemos!" }

    var body: some View {
        Group {
            if stage == 3 { permission } else { conversation }
        }
        .onAppear {
            external = SetupDetection.current().crossAppPaste
            if let owner = try? Vault.captureContext(),
               let cues = try? owner.withCurrent({ try EditMemory.load().hints(language: .es, mixed: false) }) {
                lowercase = cues.contains(.lowercase)
            }
        }
    }

    private var conversation: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(["Oh, and one more thing.", "Tap the reply.", "That’s copy help."][min(stage, 2)])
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
                Text(stage == 1 ? "Message" : reply).font(Quiet.sans(16)).foregroundStyle(stage == 1 ? Quiet.muted : Quiet.ink)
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
            Text("Does Saturday at 8 work for you?").font(Tour.meaning(17)).foregroundStyle(Quiet.clay)
                .padding(.vertical, 9).padding(.horizontal, 12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Quiet.card, in: RoundedRectangle(cornerRadius: 14)).firstArrival(0.5)
            if stage == 1 {
                Button { stage = 2 } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reply)
                        Text("Yes, perfect. See you!").font(Tour.meaning(14)).foregroundStyle(Quiet.clay)
                    }.padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Quiet.mint, in: RoundedRectangle(cornerRadius: 14))
                        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Quiet.teal, lineWidth: 1.5) }
                }.buttonStyle(.plain).accessibilityIdentifier("paste.insert").modifier(Pulse()).firstArrival(1.4)
            } else {
                HStack(spacing: 10) {
                    Text("In the box. Nothing sent.").font(Quiet.sans(13)).foregroundStyle(Quiet.muted)
                    Spacer()
                    Button("Next") { stage = 3 }.buttonStyle(FirstButton(height: 46, size: 15))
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
                Text("Let it see what you copy.").font(Quiet.sans(32, .semibold)).tracking(-0.64).firstArrival()
                HStack {
                    Text("Paste from Other Apps")
                    Spacer()
                    Text("Allow").foregroundStyle(Tour.color(0x0A5FD0)).firstArrival(1.5)
                }.font(.system(size: 17)).foregroundStyle(.black).padding(.horizontal, 14).padding(.vertical, 13)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
                    .padding(14).background(Tour.color(0xF2F2F7), in: RoundedRectangle(cornerRadius: 20)).firstArrival(0.5)
                Text("Otherwise iOS asks every time.").font(Quiet.text).foregroundStyle(Quiet.muted).firstArrival(2)
                if visited && !external {
                    Text("Missing that setting? Copy “popcorn” in Notes, then come back.").font(Quiet.text)
                    Button("Check paste") {
                        external = SetupDetection.checkOtherAppPaste()
                        failed = !external
                        if external { visited = false }
                    }.font(Quiet.action).foregroundStyle(Quiet.deep)
                    if failed {
                        Text("Copy only the word popcorn and allow paste.").font(Quiet.caption)
                        PasteButton(payloadType: String.self) { items in
                            guard items.count == 1, SetupDetection.recordPracticeWord(items[0]) else { return }
                            external = true
                            visited = false
                            failed = false
                        }.accessibilityIdentifier("setup.pasteOnce")
                    }
                }
            }
            Spacer(minLength: 24)
            if visited && external {
                Button("I chose Allow") { SetupDetection.confirmAllow(); finish() }.buttonStyle(FirstButton())
            } else {
                Button("Open Settings") {
                    #if ONBOARDING_TESTS
                    if SetupDetection.advanceFixture(to: 0) { visited = true; return }
                    #endif
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    UIApplication.shared.open(url) { success in if success { visited = true } }
                }.buttonStyle(FirstButton()).firstArrival(1)
            }
            Button(visited ? "Continue" : "Later", action: finish).font(Quiet.sans(13))
                .foregroundStyle(Quiet.line).frame(maxWidth: .infinity, minHeight: 44).padding(.top, 8)
        }
    }
}
