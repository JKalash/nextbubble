import SwiftUI

struct FirstContact: View {
    let lucia: Bool
    var body: some View {
        HStack(spacing: 10) {
            Text(lucia ? "L" : "M").font(Quiet.sans(lucia ? 14 : 16, .bold))
                .foregroundStyle(Tour.color(0x1C1B20))
                .frame(width: lucia ? 32 : 36, height: lucia ? 32 : 36)
                .background(Tour.color(lucia ? 0xB9CBE8 : 0xE8B4A0), in: Circle()).accessibilityHidden(true)
            Text(lucia ? "Lucía" : "Maya").font(Quiet.sans(lucia ? 16 : 17, .semibold))
            Spacer()
        }.padding(.horizontal, 18).padding(.bottom, 10).padding(.top, lucia ? 10 : 0)
            .background(Quiet.paper).overlay(alignment: .bottom) {
                Quiet.divider.frame(height: 1)
            }
    }
}

struct FirstBubble: View {
    let text: String
    var mine = false
    var body: some View {
        Text(verbatim: text).font(Quiet.sans(16)).lineSpacing(2)
            .foregroundStyle(mine ? Quiet.onTeal : Quiet.ink)
            .padding(.horizontal, 13).padding(.vertical, 9)
            .background(mine ? Quiet.teal : Quiet.bubble, in: UnevenRoundedRectangle(
                topLeadingRadius: 18, bottomLeadingRadius: mine ? 18 : 4,
                bottomTrailingRadius: mine ? 4 : 18, topTrailingRadius: 18))
            .padding(mine ? .leading : .trailing, 56)
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }
}

struct FirstLive: View {
    let checks: SetupDetection
    let opened: () -> Void
    let accept: () -> Vault.CaptureContext?
    let back: () -> Void
    let next: () -> Void
    @Environment(PracticeCarry.self) private var carry
    @State private var draft = ""
    @State private var activated = false
    @State private var approvedOwner: Vault.CaptureContext?
    private var allowed: Bool { approvedOwner != nil && approvedOwner == checks.owner }
    @State private var sent = ""
    @State private var inserted = false
    @State private var offer = ""
    @State private var trouble = false
    @FocusState private var focused: Bool
    private var needsPermission: Bool { activated && checks.switched && !allowed }
    private var tip: String {
        if !sent.isEmpty || needsPermission { return "" }
        if !activated { return "Back to Maya. Tap the message box." }
        if !checks.switched { return "Hold the globe. Pick NextBubble." }
        if inserted { return "Change it or send it." }
        return offer.isEmpty ? "Type anything." : "Tap the suggestion."
    }

    var body: some View {
        VStack(spacing: 0) {
            FirstContact(lucia: false)
            if !tip.isEmpty {
                Text(tip).font(Quiet.sans(20, .semibold)).tracking(-0.2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18).padding(.top, 14).firstArrival().id(tip)
            }
            if trouble && !checks.switched {
                HStack {
                    Button("Check Full Access", action: back)
                    Spacer()
                    Button("Later", action: next)
                }.padding(.horizontal, 18).frame(minHeight: 44).font(Quiet.action).foregroundStyle(Quiet.deep)
            }
            ScrollView {
                VStack(spacing: 8) {
                    FirstBubble(text: carry.sample ?? "ok ok 😂 i’ll tell him").opacity(0.55)
                    FirstBubble(text: "wait are you still free saturday?").firstArrival(0.6)
                    if !sent.isEmpty {
                        FirstBubble(text: sent, mine: true)
                        FirstBubble(text: affirmative(sent) ? "yesss 8 🎉" : "ok got it!").firstArrival(1.1)
                    }
                }.padding(.vertical, 12).padding(.horizontal, 14)
            }.defaultScrollAnchor(.bottom)
            if !sent.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    Text("That’s live help.").font(Quiet.sans(26, .semibold)).tracking(-0.52)
                    Button("Next", action: next).buttonStyle(FirstButton())
                }.padding(.horizontal, 22).padding(.top, 24).padding(.bottom, 20)
                    .background {
                        UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
                            .fill(Quiet.paper).ignoresSafeArea(edges: .bottom)
                            .shadow(color: .black.opacity(0.08), radius: 15, y: -10)
                    }.firstArrival(1.9, rise: 60)
            } else {
                composer
                if needsPermission {
                    ScrollView {
                        LiveHelpPrompt(accept: {
                            approvedOwner = accept()
                        }, decline: next).frame(minHeight: 245)
                    }.frame(maxHeight: 252).background(Quiet.keys.ignoresSafeArea(edges: .bottom))
                } else if allowed {
                    strip
                }
            }
        }
        .background(Quiet.chat)
        .onAppear { opened() }
        .onChange(of: focused) { _, value in
            if value {
                activated = true
                #if ONBOARDING_TESTS
                _ = SetupDetection.advanceFixture(to: 3)
                #endif
            }
        }
        .onChange(of: checks.owner) { _, current in
            // A switch before the first approval leaves allowed false on both
            // sides. Never carry the previous person's draft into a new grant.
            guard current == nil || current != approvedOwner else { return }
            approvedOwner = nil
            draft = ""
            sent = ""
            offer = ""
            inserted = false
            activated = false
            focused = false
            trouble = false
        }
        .onChange(of: allowed) { _, isAllowed in
            if isAllowed { focused = true }
        }
        .onChange(of: needsPermission) { _, ask in if ask { focused = false } }
        .task(id: activated) {
            if activated {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                trouble = true
            }
        }
        .task(id: allowed ? draft : "") { await suggest() }
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField("Message", text: $draft, prompt: Text("Message").foregroundStyle(Quiet.muted), axis: .vertical)
                .font(Quiet.sans(16))
                .lineLimit(1...3).focused($focused)
                .accessibilityIdentifier("live.field")
                .background(SetupKeyboardAccess())
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
                .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Quiet.divider) }
                .background {
                    if !activated { RoundedRectangle(cornerRadius: 23).fill(Quiet.ring).padding(-3) }
                }
                .disabled(needsPermission)
            if allowed && draft.hasVisibleText {
                Button { sent = draft; focused = false } label: {
                    Image(systemName: "arrow.up").font(.system(size: 20, weight: .semibold))
                        .frame(width: 44, height: 44).foregroundStyle(Quiet.onTeal).background(Quiet.teal, in: Circle())
                        .modifier(Pulse(radius: 22))
                }.accessibilityLabel("Send").accessibilityIdentifier("live.send")
            }
        }.padding(.horizontal, 10).padding(.vertical, 8).background(Quiet.paper)
            .overlay(alignment: .top) { Quiet.divider.frame(height: 1) }
    }

    private var strip: some View {
        Group {
            if !offer.isEmpty && !inserted {
                Button {
                    inserted = true
                    draft = offer
                    focused = true
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("IN YOUR STYLE").font(Quiet.sans(11, .bold)).tracking(0.66).foregroundStyle(Quiet.deep)
                        Text(verbatim: offer).font(Quiet.sans(16))
                    }.padding(.horizontal, 12).padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        .background(Quiet.mint, in: RoundedRectangle(cornerRadius: 14))
                        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Quiet.teal, lineWidth: 1.5) }
                }.buttonStyle(.plain).accessibilityIdentifier("live.suggestion").modifier(Pulse()).firstArrival()
            } else {
                Text(inserted ? "In the box. Nothing sent." : "Ready when you are")
                    .font(Quiet.caption).foregroundStyle(Quiet.muted)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            }
        }.padding(8).background(Quiet.keys)
    }

    private func affirmative(_ draft: String) -> Bool {
        ["ye", "y", "yes", "yeah", "yep", "yeah, still on for saturday. what time?", "sure", "yup"].contains(
            draft.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    private func suggest() async {
        offer = ""
        if draft.isEmpty { inserted = false }
        let input = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard allowed, !inserted, !input.isEmpty, let owner = checks.owner else { return }
        do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
        guard let style = try? owner.withCurrent({ try TypingStyle.load() }) else { return }
        var vote = TypingStyle()
        if carry.owner == owner { carry.samples.forEach { vote.record($0) } }
        let cues = vote.cues.isEmpty ? style.activeCues : vote.cues
        var suggestion = affirmative(input) ? "Yeah, still on for Saturday. What time?" : input
        let route = Rehearsal.Route.current()
        if route != .offline, !affirmative(input), EditMemory.safe(input),
           let options = try? await Rehearsal.generate(.polish, scene: "Maya asks if I’m still free Saturday.",
                language: .en, base: .en, lines: [.init(mine: false, text: "wait are you still free saturday?")],
                draft: input, cues: cues, route: route, owner: owner),
           let option = options.first { suggestion = option.text }
        guard !Task.isCancelled, owner == (try? Vault.captureContext()) else { return }
        if cues.contains(.lowercase) {
            suggestion = affirmative(input) ? suggestion.lowercased() : suggestion.prefix(1).lowercased() + suggestion.dropFirst()
        }
        if cues.contains(.noPeriod), suggestion.last == "." { suggestion.removeLast() }
        offer = suggestion
    }
}
