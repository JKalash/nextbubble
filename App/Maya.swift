import SwiftUI

private struct MayaEntrance: ViewModifier {
    let delay: Double
    var distance: CGFloat = 10
    var duration = 0.45
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var visible = false

    func body(content: Content) -> some View {
        content.opacity(visible || reduce ? 1 : 0)
            .offset(y: visible || reduce ? 0 : distance)
            .allowsHitTesting(visible || reduce).accessibilityHidden(!visible && !reduce)
            .task {
                guard !reduce else { visible = true; return }
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: duration)) { visible = true }
            }
    }
}

struct MayaStart: View {
    let start: () -> Void
    let skip: () -> Void
    var resume = false

    private var mark: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 64 * 8 / 28, style: .circular)
                .fill(Tour.color(0x1C1B20)).frame(width: 64, height: 64)
            Capsule().fill(Tour.color(0xF7F3EC)).frame(width: 64 * 11 / 28, height: 16)
                .offset(x: 64 * 6 / 28, y: 64 * 8 / 28)
            Capsule().fill(Tour.color(0x5FC3A8)).frame(width: 64 * 11 / 28, height: 16)
                .offset(x: 64 * 11 / 28, y: 64 * 13.5 / 28)
        }.accessibilityHidden(true)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: resume ? 10 : 22) {
            if resume {
                Text("Welcome back.").font(Tour.heading(34)).tracking(-0.68)
                    .modifier(MayaEntrance(delay: 0))
                Text("Pick up where you left off.").font(Quiet.sans(17)).foregroundStyle(Quiet.muted)
                    .modifier(MayaEntrance(delay: 0.4))
            } else {
                mark.offset(y: 3).modifier(MayaEntrance(delay: 0))
                let you = Text("you").font(Tour.meaning(38)).foregroundColor(Quiet.teal)
                VStack(alignment: .leading, spacing: -5) {
                    Text("Let’s learn")
                    Text("how \(you) text.")
                }.accessibilityElement(children: .combine)
                    .font(Tour.heading(38)).tracking(-0.95)
                    .accessibilityLabel("Let’s learn how you text.")
                    .accessibilityAddTraits(.isHeader)
                    .modifier(MayaEntrance(delay: 0.5))
            }
        }.fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .vertical) {
                hero
                ScrollView { hero }
            }.frame(maxHeight: .infinity)
            Button(action: start) {
                Text(resume ? String(localized: "Continue") : String(localized: "Start")).font(Tour.heading(17))
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .foregroundStyle(Quiet.paper).background(Quiet.ink, in: Capsule())
            }.accessibilityIdentifier("maya.start")
                .modifier(MayaEntrance(delay: resume ? 0.8 : 1.3))
            HStack {
                if !resume {
                    ExplanationLanguagePicker(compact: true)
                        .foregroundStyle(Quiet.muted)
                        .modifier(MayaEntrance(delay: 1.4))
                }
                Spacer(minLength: 4)
                Button("skip", action: skip).font(Quiet.sans(13))
                    .foregroundStyle(Quiet.line).padding(.horizontal, 4)
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .accessibilityIdentifier("tour.skip")
            }.padding(.top, 6)
        }.padding(.horizontal, 28).padding(.bottom, 18)
            .buttonStyle(.plain).foregroundStyle(Quiet.ink)
    }
}

/// The fictional transcript exists only while this chapter is on screen.
/// First-send permission covers this chat alone. Practice patterns and future
/// keyboard learning have their own opt-in after three authored messages.
struct MayaChat: View {
    let finish: () -> Void
    @Environment(PracticeCarry.self) private var carry
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var size
    @FocusState private var focus: Bool
    @State private var history: [Rehearsal.Line] = []
    @State private var lesson = PracticeDialogue.lesson(Preferences().primary)
    @State private var draft = ""
    @State private var typing = false
    @State private var review = false
    @State private var route = Rehearsal.Route.offline
    @State private var owner: Vault.CaptureContext?
    @State private var ask = false
    @State private var offerOffline = false
    @State private var failed = false
    @State private var requestedLearning = false
    @State private var session = UUID()
    private struct ReplyID: Equatable {
        let session: UUID
        let sent: UUID?
    }

    private let divider = Quiet.pair(0xECE5D9, 0x302D35)
    private let onTeal = Quiet.pair(0xFFFFFF, 0x0B2A22)
    private var answers: [String] { history.filter(\.mine).map(\.text) }
    private var text: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    // Match the server’s Unicode-scalar bound without editing the user's
    // draft. Truncation can split an emoji or reverse the last clause.
    private var tooLong: Bool { draft.unicodeScalars.prefix(401).count > 400 }
    private var canSend: Bool { ready && !tooLong && text.hasVisibleText }
    private var ready: Bool { history.last?.mine == false && answers.count < 3 }
    private var online: Bool { route != .offline }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("M").font(Quiet.sans(16, .bold)).foregroundStyle(Tour.color(0x1C1B20))
                    .frame(width: 36, height: 36).background(Tour.color(0xE8B4A0), in: Circle())
                    .accessibilityHidden(true)
                Text("Maya").font(Tour.heading(17)).accessibilityAddTraits(.isHeader)
                Spacer()
            }.padding(.horizontal, 18).padding(.bottom, 10)
                .modifier(MayaEntrance(delay: 0, distance: 0, duration: 0.6))
            divider.frame(height: 1)
            transcript
            if review {
                ViewThatFits(in: .vertical) {
                    summary.fixedSize(horizontal: false, vertical: true)
                    ScrollView { summary }
                }
                .background {
                    UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
                        .fill(Quiet.paper).ignoresSafeArea(edges: .bottom)
                        .shadow(color: .black.opacity(0.08), radius: 15, y: -10)
                }
                .modifier(MayaEntrance(delay: 0, distance: 60, duration: 0.5))
            } else if answers.count < 3 {
                composer
            }
        }
        .background(Quiet.paper).foregroundStyle(Quiet.ink).buttonStyle(.plain)
        .onChange(of: session, initial: true) { _, _ in
            owner = try? Vault.captureContext()
            route = owner == nil ? .offline : Rehearsal.Route.current()
        }
        .task(id: ReplyID(session: session, sent: history.last(where: { $0.mine })?.id)) { await reply() }
        .onChange(of: phase) { _, value in
            if value == .active, owner != (try? Vault.captureContext()) { reset() }
        }
        #if NEXTBUBBLE_HOSTED
        .task(id: owner) {
            guard let owner, owner.hasLogin else { return }
            do { try await owner.waitForChange() } catch { return }
            if !Task.isCancelled { reset() }
        }
        #endif
        .alert("This reply can only be used offline.", isPresented: $offerOffline) {
            Button("Edit reply", role: .cancel) { focus = true }
            Button("Stay offline") { route = .offline; send() }
        } message: {
            Text("Offline. Maya’s lines are pre-written.")
        }
        .alert("Let Maya reply with AI?", isPresented: $ask) {
            Button("Use AI") { send() }
            Button("Stay offline") { route = .offline; send() }
        } message: {
            Text("NextBubble sends this chat to OpenAI. Use fictional details. \(route.disclosure)")
        }
        .alert("Couldn’t save your learning settings.", isPresented: $failed) {
            Button("Try again") { decide(requestedLearning) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func reset() {
        failed = false
        requestedLearning = false
        history = []
        draft = ""
        ask = false
        offerOffline = false
        typing = false
        review = false
        carry.clear()
        session = UUID()
    }

    private var transcript: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(history) { line in
                        Text(verbatim: line.text).font(Quiet.sans(16)).lineSpacing(2)
                            .foregroundStyle(line.mine ? onTeal : Quiet.ink)
                            .padding(.vertical, 9).padding(.horizontal, 13)
                            .background(line.mine ? Quiet.teal : Quiet.bubble,
                                in: UnevenRoundedRectangle(topLeadingRadius: 18,
                                    bottomLeadingRadius: line.mine ? 18 : 4,
                                    bottomTrailingRadius: line.mine ? 4 : 18, topTrailingRadius: 18))
                            .frame(maxWidth: max(1, proxy.size.width - 28) * 0.78,
                                   alignment: line.mine ? .trailing : .leading)
                            .frame(maxWidth: .infinity, alignment: line.mine ? .trailing : .leading)
                            .accessibilityLabel((line.mine ? String(localized: "You") + ", " : "Maya, ") + line.text)
                            .modifier(MayaEntrance(delay: 0))
                    }
                    if typing && !reduce {
                        MayaDots().frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 16)
                .frame(minHeight: proxy.size.height, alignment: .bottom)
            }.defaultScrollAnchor(.bottom).scrollDismissesKeyboard(.interactively)
        }.background(Quiet.chat)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("Reply like you would", text: $draft)
                    .focused($focus).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.send).onSubmit(prepareSend)
                    .font(Quiet.sans(16)).padding(.horizontal, 16).frame(minHeight: 44)
                    .background(Quiet.card, in: Capsule())
                    .overlay(Capsule().strokeBorder(divider, lineWidth: 1))
                    .accessibilityIdentifier("maya.message")
                Button(action: prepareSend) {
                    Image(systemName: "arrow.up").font(.system(size: 16, weight: .semibold))
                        .frame(width: 44, height: 44).foregroundStyle(onTeal)
                        .background(Quiet.teal, in: Circle())
                }.disabled(!canSend)
                    .accessibilityLabel("Send").accessibilityIdentifier("maya.send")
            }
            if tooLong {
                Text("Shorten your reply to 400 characters.")
                    .font(Quiet.caption).foregroundStyle(Quiet.clay)
                    .padding(.leading, 6).accessibilityIdentifier("maya.lengthWarning")
            }
            Text(online ? String(localized: "Use fictional details here.") : String(localized: "Offline. Maya’s lines are pre-written."))
                .font(Quiet.sans(11.5, relativeTo: .caption)).foregroundStyle(Quiet.muted)
                .padding(.leading, 6)
        }.padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 14)
            .overlay(alignment: .top) { divider.frame(height: 1) }
    }

    private var needsOffline: Bool {
        online && (DraftStyle.practice(text) == nil || !ClipboardFilter.privateExampleIndices(answers + [text]).isEmpty)
    }

    private func prepareSend() {
        guard canSend else { return }
        if needsOffline { offerOffline = true; return }
        if online && answers.isEmpty { ask = true } else { send() }
    }

    private func send() {
        guard canSend else { return }
        guard !needsOffline else { offerOffline = true; return }
        history.append(.init(mine: true, text: text))
        draft = ""
        if answers.count >= 3 { focus = false }
    }

    private func partner(_ turn: Int) async -> String {
        guard turn > 0, online, let owner else { return lesson.lines[turn] }
        do {
            let options = try await Rehearsal.generate(.partner, scene: lesson.scene, language: lesson.language,
                base: lesson.language, lines: history, draft: "", cues: [], route: route, owner: owner)
            if let message = options.first { return message.text }
        } catch { if Task.isCancelled { return "" } }
        route = .offline
        return lesson.lines[turn]
    }

    private func reply() async {
        if history.isEmpty { lesson = .current() }
        let turn = answers.count
        guard turn <= 3 else { return }
        guard history.isEmpty || history.last?.mine == true else {
            if turn == 3 { review = true }
            return
        }
        do {
            async let result = partner(turn)
            if !reduce { try await Task.sleep(for: .seconds(turn == 0 ? 0.5 : 0.2)) }
            typing = true
            if !reduce { try await Task.sleep(for: .seconds(0.9)) }
            let message = await result
            try Task.checkCancellation()
            typing = false
            history.append(.init(mine: false, text: message))
            if turn == 3 {
                if !reduce { try await Task.sleep(for: .seconds(1)) }
                review = true
            }
        } catch { return }
    }

    private var safeAnswers: [String] {
        let messages = answers
        let excluded = ClipboardFilter.privateExampleIndices(messages)
        return messages.indices.compactMap { excluded.contains($0) || DraftStyle.practice(messages[$0]) == nil ? nil : messages[$0] }
    }

    // Describe just this exercise. Permanent cues still use the stricter
    // DraftStyle thresholds shared with the keyboard.
    private var labels: [String] {
        let lines = safeAnswers
        guard !lines.isEmpty else { return [] }
        var result: [String] = []
        if lines.filter({ $0.first?.isLowercase == true }).count >= 2 { result.append(String(localized: "lowercase")) }
        else if lines.filter({ $0.first?.isUppercase == true }).count >= 2 { result.append(String(localized: "Capitals")) }
        result.append(lines.contains { $0.hasSuffix(".") } ? String(localized: "full stops") : String(localized: "no full stops"))
        let words = lines.reduce(0) { $0 + $1.split(whereSeparator: \.isWhitespace).count }
        result.append(words <= 7 * lines.count ? String(localized: "short") : String(localized: "full sentences"))
        if let emoji = lines.joined().first(where: { VoiceBank.hasEmoji(String($0)) }) {
            result.append(String(emoji))
        }
        return result
    }

    private var decline: some View {
        Button { decide(false) } label: {
            Text("No thanks").frame(maxWidth: .infinity, minHeight: 54)
                .background(Quiet.stone, in: Capsule())
        }.accessibilityIdentifier("maya.decline")
    }

    private var accept: some View {
        Button { decide(true) } label: {
            Text("Keep learning").frame(maxWidth: .infinity, minHeight: 54)
                .foregroundStyle(Quiet.paper).background(Quiet.ink, in: Capsule())
        }.accessibilityIdentifier("maya.learn")
    }

    private var choices: some View {
        Group {
            if size > .xLarge {
                VStack(spacing: 8) { decline; accept }
            } else {
                GeometryReader { proxy in
                    HStack(spacing: 8) {
                        decline.frame(width: max(0, proxy.size.width - 8) / 2.4)
                        accept
                    }
                }.frame(height: 54)
            }
        }.font(Tour.heading(16))
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !labels.isEmpty {
                Text("Here’s you so far").font(Tour.heading(13)).foregroundStyle(Quiet.muted)
                MayaChips {
                    ForEach(Array(labels.enumerated()), id: \.offset) { index, label in
                        Text(verbatim: label).font(Tour.meaning(22)).foregroundStyle(Quiet.deep)
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .background(Quiet.mint, in: RoundedRectangle(cornerRadius: 20))
                            .modifier(MayaEntrance(delay: 0.4 + Double(index) * 0.25))
                    }
                }
            }
            Text("Keep learning how you text?").font(Tour.heading(20)).tracking(-0.2)
                .modifier(MayaEntrance(delay: 1.3))
            choices.modifier(MayaEntrance(delay: 1.5))
        }.padding(.horizontal, 22).padding(.top, 22).padding(.bottom, 18)
    }

    private func decide(_ learn: Bool) {
        requestedLearning = learn
        guard let owner else { reset(); return }
        let samples = learn ? safeAnswers.compactMap(DraftStyle.practice) : []
        do {
            try ActivityLearning.set(learn, for: owner, samples: samples)
            carry.clear()
            guard learn else { finish(); return }
            carry.owner = owner
            carry.samples = samples
            carry.sample = history.last.flatMap { EditMemory.safe($0.text) ? $0.text : nil }
            #if NEXTBUBBLE_HOSTED
            carry.guest = !owner.hasLogin && !samples.isEmpty
            #endif
            finish()
        } catch { failed = true }
    }
}

private struct MayaDots: View {
    @State private var active = false
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { i in
                Circle().fill(Quiet.muted).frame(width: 7, height: 7)
                    .opacity(active ? 1 : 0.25)
                    .animation(.easeInOut(duration: 0.5).repeatForever().delay(0.15 * Double(i)), value: active)
            }
        }.padding(.horizontal, 14).padding(.vertical, 12)
            .background(Quiet.bubble, in: Capsule())
            .accessibilityElement(children: .ignore).accessibilityLabel("Maya is typing")
            .onAppear { active = true }
    }
}
private struct MayaChips: Layout {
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
                y += height + 8
                x = 0
                height = 0
            }
            if let origin {
                view.place(at: CGPoint(x: origin.x + x, y: origin.y + y), proposal: .init(size))
            }
            height = max(height, size.height)
            x += size.width + 8
        }
        return CGSize(width: width, height: y + height)
    }
}
