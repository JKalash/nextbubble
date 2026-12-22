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
    var needsAgreement = true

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
            if needsAgreement {
                Text("AI uses this chat to create your Bubbleprint. Live help automatically shares paused drafts, copied or selected text and text from screenshots you share.")
                    .font(Quiet.sans(13, relativeTo: .caption)).foregroundStyle(Quiet.muted)
                    .fixedSize(horizontal: false, vertical: true).padding(.bottom, 12)
                    .accessibilityIdentifier("maya.agreement")
                    .modifier(MayaEntrance(delay: 0.6))
            }
            Button(action: start) {
                Text(needsAgreement ? String(localized: "Agree & start") :
                    (resume ? String(localized: "Continue") : String(localized: "Start"))).font(Tour.heading(17))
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

/// The first-run agreement covers practice and live help. Keeping a writing
/// profile is a separate, deliberate action at the end of the exercise.
struct MayaChat: View {
    let finish: () -> Void
    var returning = false
    @AppStorage(FirstRun.key("practiceScene")) private var sceneIndex = 0
    @State private var newScene: String?
    @State private var readyToBegin = false
    @Environment(PracticeCarry.self) private var carry
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var size
    @FocusState private var focus: Bool
    @State private var history: [Rehearsal.Line] = []
    @State private var revealed: [UUID: Int] = [:]
    @State private var lesson = PracticeDialogue.lesson(Preferences().primary)
    @State private var draft = ""
    @State private var localOnly = false
    @State private var typing = false
    @State private var review = false
    @State private var partnerFailed = false
    @State private var retry = 0
    @State private var sketching = false
    @State private var sketch: PracticeBubbleprint?
    @State private var addedOutcome: PracticeBubbleprint.SaveOutcome?
    @State private var route = Rehearsal.Route.offline
    @State private var owner: Vault.CaptureContext?
    @State private var failed = false
    @State private var requestedLearning = false
    @State private var session = UUID()
    @State private var activePersona: PracticeDialogue.Persona?
    @State private var activeOpener: String?
    @State private var personaOrder: [Int] = Array(PracticeDialogue.personas.indices)
    @State private var choosingPersona = false
    private struct ReplyID: Equatable {
        let session: UUID
        let sent: UUID?
        let retry: Int
        let started: Bool
    }

    private let divider = Quiet.pair(0xECE5D9, 0x302D35)
    private let onTeal = Quiet.pair(0xFFFFFF, 0x0B2A22)
    private var answers: [String] { history.filter(\.mine).map(\.text) }
    private var text: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    // Match the server’s Unicode-scalar bound without editing the user's
    // draft. Truncation can split an emoji or reverse the last clause.
    private var tooLong: Bool { draft.unicodeScalars.prefix(401).count > 400 }
    private var canSend: Bool { ready && !tooLong && text.hasVisibleText }
    private var ready: Bool { history.last?.mine == false && answers.count < 3 && revealed.isEmpty }
    private var online: Bool { route != .offline }

    var body: some View {
        VStack(spacing: 0) {
            if choosingPersona {
                personaPicker
            } else if let addedOutcome, returning {
                AddedBubbleprintView(
                    outcome: addedOutcome,
                    language: activePersona?.language ?? lesson.language,
                    owner: owner,
                    seePrint: finish,
                    chatAnother: {
                        sceneIndex += 1
                        self.addedOutcome = nil
                        self.sketch = nil
                        self.history = []
                        self.draft = ""
                        self.review = false
                        self.sketching = false
                        self.activePersona = nil
                        self.activeOpener = nil
                        self.readyToBegin = false
                        self.choosingPersona = true
                    }
                )
            } else if let sketch {
                MayaReveal(sketch: sketch, language: lesson.language, adding: returning, decline: { decide(false) }) { accepted in
                    self.sketch = accepted
                    decide(true)
                }
            } else if sketching {
                VStack(spacing: 18) {
                    ProgressView()
                    Text(returning ? String(localized: "Adding to your Bubbleprint…") : String(localized: "Creating your Bubbleprint…")).font(Quiet.headline)
                    Button("Continue") {
                        #if NEXTBUBBLE_HOSTED
                        let lines = safeAnswers.filter(EditMemory.safe)
                        if returning, let owner, !lines.isEmpty,
                           let local = PracticeBubbleprint.local(lines, language: lesson.language, allowPartial: true) {
                            let cloud = owner.hasLogin && owner.consent
                            if let saved = try? local.save(for: owner, cloud: cloud, additiveOnly: true, language: lesson.language) {
                                addedOutcome = saved
                                sketching = false
                                return
                            }
                        } else if Set(lines).count == 3 {
                            sketch = PracticeBubbleprint.local(lines, language: lesson.language)
                        }
                        #endif
                        sketching = false
                        review = true
                    }
                        .buttonStyle(FirstButton(secondary: true)).padding(.top, 12)
                        .modifier(MayaEntrance(delay: 3))
                }.padding(26).frame(maxHeight: .infinity)
                .task { await sketchPractice() }
            } else {
                conversation
            }
        }
        .background(Quiet.paper).foregroundStyle(Quiet.ink).buttonStyle(.plain)
        .toolbar(returning ? .hidden : .automatic, for: .navigationBar)
        .onChange(of: session, initial: true) { _, _ in
            owner = try? Vault.captureContext()
            route = owner == nil ? .offline : Rehearsal.Route.current()
            if returning && online {
                #if ONBOARDING_TESTS
                let chosen = max(0, sceneIndex)
                let picked = PracticeDialogue.practicePersona(chosen)
                activePersona = picked
                newScene = picked.scene(chosen / PracticeDialogue.personas.count)
                sceneIndex = (chosen % PracticeDialogue.personas.count) + 1
                choosingPersona = false
                readyToBegin = true
                #else
                choosingPersona = true
                readyToBegin = false
                #endif
            } else {
                activePersona = nil
                newScene = nil
                choosingPersona = false
                readyToBegin = true
            }
        }
        .task(id: ReplyID(session: session, sent: history.last(where: { $0.mine })?.id, retry: retry, started: readyToBegin)) { if readyToBegin { await reply() } }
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
        .alert("Couldn’t save your learning settings.", isPresented: $failed) {
            Button("Try again") { decide(requestedLearning) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var conversation: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if returning {
                    Button {
                        history = []
                        draft = ""
                        typing = false
                        partnerFailed = false
                        readyToBegin = false
                        choosingPersona = true
                    } label: {
                        Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Quiet.muted).frame(width: 36, height: 44)
                    }.accessibilityLabel("Back")
                }
                let partnerName = activePersona?.name ?? "Maya"
                PersonaAvatar(persona: activePersona ?? PracticeDialogue.personas[0], size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: partnerName).font(Tour.heading(17)).accessibilityAddTraits(.isHeader)
                    if let role = activePersona?.role {
                        Text(verbatim: role).font(Quiet.caption).foregroundStyle(Quiet.muted).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if returning {
                    let hasReply = !answers.isEmpty
                    Button("Done") {
                        focus = false
                        if hasReply { sketching = true }
                        else {
                            history = []
                            readyToBegin = false
                            choosingPersona = true
                        }
                    }
                    .font(Quiet.sans(14, .semibold))
                    .foregroundStyle(hasReply ? Quiet.paper : Quiet.ink)
                    .padding(.horizontal, 14).frame(minHeight: 34)
                    .background(hasReply ? Quiet.ink : Quiet.stone, in: Capsule())
                    .accessibilityIdentifier("maya.done")
                }
            }.padding(.horizontal, returning ? 12 : 18).padding(.top, returning ? 6 : 0).padding(.bottom, 10)
                .modifier(MayaEntrance(delay: 0, distance: 0, duration: 0.6))
            divider.frame(height: 1)
            if returning {
                let remaining = max(0, 3 - answers.count)
                Text(remaining == 0 ? String(localized: "That’s three. Wrapping up…")
                     : (remaining == 1 ? String(localized: "1 reply to go · leave anytime")
                        : String(localized: "\(remaining) replies to go · leave anytime")))
                    .font(Quiet.caption).foregroundStyle(Quiet.muted)
                    .padding(.vertical, 8).frame(maxWidth: .infinity)
                    .background(Quiet.chat)
            }
            transcript
            if returning && !online && history.count <= 1 {
                VStack(spacing: 10) {
                    Text(String(localized: "Live replies are off", table: "Data")).font(Quiet.headline)
                    NavigationLink(value: CompanionRoute.account) {
                        Text("Account & plan").companionCapsule()
                    }
                }.padding(18)
            } else if partnerFailed {
                VStack(spacing: 10) {
                    Text("Maya couldn’t reply. Your message is still here.").font(Quiet.text)
                    Button("Try again") { partnerFailed = false; retry += 1 }
                        .buttonStyle(FirstButton()).accessibilityIdentifier("maya.retry")
                    Button("Continue without a reply") { partnerFailed = false; review = true }
                        .frame(minHeight: 44)
                }.padding(18)
            } else if review {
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
    }

    private var personaPicker: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Quiet.ink).frame(width: 44, height: 44)
                        .background(Quiet.card, in: Circle())
                        .shadow(color: Quiet.divider, radius: 0, y: 1)
                }.accessibilityLabel("Close")
                Spacer()
                Button {
                    withAnimation(reduce ? nil : .easeInOut(duration: 0.22)) {
                        personaOrder.shuffle()
                        sceneIndex += 1
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 13, weight: .semibold))
                        Text("New moments").font(Quiet.sans(14, .semibold))
                    }
                    .foregroundStyle(Quiet.deep)
                    .padding(.horizontal, 14).frame(minHeight: 38)
                    .background(Quiet.card, in: Capsule())
                    .shadow(color: Quiet.divider, radius: 0, y: 1)
                }.accessibilityIdentifier("persona.shuffle")
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 4)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Who’s texting you?").companionTitle()
                        Text("They text first. Reply the way you really would. Three replies and you’re done.")
                            .font(Quiet.text).foregroundStyle(Quiet.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }.padding(.bottom, 4)

                    ForEach(personaOrder, id: \.self) { idx in
                        let person = PracticeDialogue.personas[idx]
                        let previewLine = person.opener(sceneIndex)
                        Button { startWith(person, opener: previewLine) } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 12) {
                                    PersonaAvatar(persona: person, size: 56)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(verbatim: person.name).font(Quiet.sans(17, .semibold)).foregroundStyle(Quiet.ink)
                                        Text(verbatim: person.role).font(Quiet.caption).foregroundStyle(Quiet.muted)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Quiet.muted)
                                }
                                Text(verbatim: previewLine)
                                    .font(Quiet.sans(14.5)).foregroundStyle(Quiet.ink)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, 13).padding(.vertical, 9)
                                    .background(Quiet.bubble,
                                                in: UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 4,
                                                                           bottomTrailingRadius: 16, topTrailingRadius: 16))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(Quiet.card, in: RoundedRectangle(cornerRadius: 22))
                            .shadow(color: Quiet.divider, radius: 0, y: 1)
                        }
                        .accessibilityIdentifier("persona.\(person.id)")
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 30)
                .frame(maxWidth: 570).frame(maxWidth: .infinity)
            }
        }
        .background(Quiet.paper)
    }

    private func startWith(_ person: PracticeDialogue.Persona, opener: String) {
        activePersona = person
        activeOpener = opener
        lesson = PracticeDialogue.lesson(person.language)
        newScene = person.scene(sceneIndex)
        choosingPersona = false
        readyToBegin = true
    }

    private func sketchPractice() async {
        #if NEXTBUBBLE_HOSTED
        if let owner {
            let lines = safeAnswers.filter(EditMemory.safe)
            let chatLanguage = activePersona?.language ?? lesson.language
            var built: PracticeBubbleprint?
            if online && Set(lines).count == 3 {
                built = try? await PracticeBubbleprint.sketch(lines, language: chatLanguage, owner: owner, route: route)
            }
            guard !Task.isCancelled, sketching, owner == (try? Vault.captureContext()) else { return }
            if built == nil && !lines.isEmpty {
                built = PracticeBubbleprint.local(lines, language: chatLanguage, allowPartial: returning)
            }
            if returning {
                let samples = safeAnswers.compactMap(DraftStyle.practice)
                try? ActivityLearning.set(true, for: owner, samples: samples)
                let cloud = owner.hasLogin && owner.consent
                if let built, let outcome = try? built.save(for: owner, cloud: cloud, additiveOnly: true, language: chatLanguage, personaName: activePersona?.name) {
                    addedOutcome = outcome
                    sketching = false
                    return
                }
                let current = try? owner.withCurrent { try TypingStyle.load().portrait }
                addedOutcome = PracticeBubbleprint.SaveOutcome(
                    added: [],
                    reinforced: Array((current?.moves ?? []).prefix(2)),
                    seed: current?.seed ?? "preview",
                    details: current?.markDetails ?? 0
                )
                sketching = false
                return
            }
            sketch = built
        }
        #endif
        sketching = false
        review = true
    }

    private func reset() {
        readyToBegin = false
        failed = false
        requestedLearning = false
        partnerFailed = false
        history = []
        revealed = [:]
        draft = ""
        localOnly = false
        typing = false
        review = false
        sketching = false
        sketch = nil
        addedOutcome = nil
        activeOpener = nil
        carry.clear()
        session = UUID()
    }

    // Maya texts like a friend: each line of her turn is its own bubble,
    // revealed one at a time. The turn stays one history entry for the server.
    private struct Bubble { let id: String; let mine: Bool; let text: String }
    private var bubbles: [Bubble] {
        history.flatMap { line -> [Bubble] in
            let parts = line.mine ? [line.text] : line.text.components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return parts.prefix(revealed[line.id] ?? parts.count).enumerated().map {
                Bubble(id: "\(line.id)-\($0.offset)", mine: line.mine, text: $0.element)
            }
        }
    }

    private func appendMaya(_ text: String) async throws {
        let entry = Rehearsal.Line(mine: false, text: text)
        let count = text.components(separatedBy: "\n").filter { $0.hasVisibleText }.count
        guard count > 1, !reduce else { history.append(entry); return }
        revealed[entry.id] = 1
        history.append(entry)
        for shown in 2...count {
            typing = true
            try await Task.sleep(for: .seconds(0.7 + 0.25 * Double(shown % 3)))
            typing = false
            revealed[entry.id] = shown
        }
        revealed[entry.id] = nil
    }

    private var transcript: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(bubbles, id: \.id) { line in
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
                            .accessibilityLabel((line.mine ? String(localized: "You") + ", " : "\(activePersona?.name ?? "Maya"), ") + line.text)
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
        // A standalone session launched after skipping setup still needs a
        // clear action. Returning account owners and the tour already agreed.
        #if NEXTBUBBLE_HOSTED
        let agreed = owner?.consent == true || (owner != nil && carry.agreedOwner == owner)
        #else
        let agreed = carry.agreedOwner != nil
        #endif
        let firstShare = online && !agreed && answers.isEmpty && !localOnly
        let label = localOnly ? String(localized: "Send offline") : String(localized: "Send to AI")
        let placeholder = activePersona.map { String(localized: "Reply to \($0.name)") } ?? String(localized: "Reply like you would")
        return VStack(alignment: .leading, spacing: 6) {
            let field = TextField(placeholder, text: $draft)
                .focused($focus).textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.send).onSubmit(send)
                .onChange(of: draft) { localOnly = false }
                .font(Quiet.sans(16)).padding(.horizontal, 16).frame(minHeight: 44)
                .background(Quiet.card, in: Capsule())
                .overlay(Capsule().strokeBorder(divider, lineWidth: 1))
                // Name the field itself, not the marker view behind it.
                .accessibilityIdentifier("maya.message")
                .background(SetupKeyboardAccess())
            let action = Button(action: send) {
                if firstShare || localOnly {
                    Text(label).font(Quiet.sans(14, .semibold)).multilineTextAlignment(.center)
                        .padding(.horizontal, 12).padding(.vertical, 6).frame(minHeight: 44)
                        .foregroundStyle(onTeal).background(Quiet.teal, in: Capsule())
                } else {
                    Image(systemName: "arrow.up").font(.system(size: 16, weight: .semibold))
                        .frame(width: 44, height: 44).foregroundStyle(onTeal)
                        .background(Quiet.teal, in: Circle()).accessibilityLabel("Send")
                }
            }.disabled(!canSend).accessibilityIdentifier("maya.send")
            let layout = size.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 6))
                : AnyLayout(HStackLayout(spacing: 8))
            layout { field; action.layoutPriority(1) }
            if tooLong {
                Text("Shorten your reply to 400 characters.")
                    .font(Quiet.caption).foregroundStyle(Quiet.clay)
                    .padding(.leading, 6).accessibilityIdentifier("maya.lengthWarning")
            } else if localOnly {
                Text("This reply can only be used offline.")
                    .font(Quiet.caption).foregroundStyle(Quiet.clay).padding(.leading, 6)
                    .accessibilityIdentifier("maya.private")
            } else if firstShare {
                Text(shareNote).font(Quiet.sans(13, relativeTo: .caption)).foregroundStyle(Quiet.muted)
                    .fixedSize(horizontal: false, vertical: true).padding(.leading, 6)
                    .accessibilityIdentifier("maya.disclosure")
            } else if !online {
                Text("Sample chat. Maya’s replies are prewritten.")
                    .font(Quiet.sans(12, relativeTo: .caption)).foregroundStyle(Quiet.muted).padding(.leading, 6)
            }
        }.padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 14)
            .overlay(alignment: .top) { divider.frame(height: 1) }
    }

    private var shareNote: String {
        switch route {
        case .sponsored:
            return String(localized: "Maya uses this chat to reply and sketch your Bubbleprint. Use fictional details.")
        case .account:
            return String(localized: "Maya uses this chat to reply. Practice counts toward your daily replies.")
        case .direct:
            return String(localized: "Maya uses this chat to reply. Use fictional details.")
        case .offline:
            return ""
        }
    }

    private var needsOffline: Bool {
        online && (DraftStyle.practice(text) == nil || !ClipboardFilter.privateExampleIndices(answers + [text]).isEmpty)
    }

    private func send() {
        guard canSend else { return }
        // Check the whole thread again on both the button and keyboard return path.
        // Never send a later turn containing a locally handled message.
        if localOnly {
            route = .offline
            localOnly = false
        } else if needsOffline {
            localOnly = true
            return
        }
        history.append(.init(mine: true, text: text))
        draft = ""
        if answers.count >= 3 { focus = false }
    }

    private func partner(_ turn: Int) async -> String? {
        if turn == 0, let activeOpener { return activeOpener }
        guard (turn > 0 || newScene != nil), online, let owner else { return lesson.lines[turn] }
        let chatLanguage = activePersona?.language ?? lesson.language
        do {
            let options = try await Rehearsal.generate(.partner, scene: newScene ?? lesson.scene, language: chatLanguage,
                base: chatLanguage, lines: history, draft: "", cues: [], route: route, owner: owner)
            if let message = options.first { return message.text }
        } catch { return nil }
        return nil
    }

    private func reply() async {
        if history.isEmpty {
            if let persona = activePersona {
                lesson = PracticeDialogue.lesson(persona.language)
            } else {
                lesson = .current()
            }
            if returning && !online { return }
        }
        let turn = answers.count
        if returning && !online { review = true; focus = false; return }
        if returning && turn == 3 {
            sketching = true
            return
        }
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
            guard let message else {
                if turn == 3 { sketching = true }
                else { partnerFailed = true }
                return
            }
            try await appendMaya(message)
            if turn < 3 && returning {
                focus = true
            }
            if turn == 3 {
                if !reduce { try await Task.sleep(for: .seconds(1)) }
                if route == .sponsored || route == .account { sketching = true }
                else { review = true }
            }
        } catch { return }
    }

    private var safeAnswers: [String] {
        let messages = answers
        let excluded = ClipboardFilter.privateExampleIndices(messages)
        return messages.indices.compactMap { excluded.contains($0) || DraftStyle.practice(messages[$0]) == nil ? nil : messages[$0] }
    }

    private var decline: some View {
        Button { decide(false) } label: {
            Text("Don’t learn from me").font(Quiet.text).foregroundStyle(Quiet.muted)
                .frame(maxWidth: .infinity, minHeight: 44)
        }.accessibilityIdentifier("maya.decline")
    }

    private var accept: some View {
        Button { decide(true) } label: {
            Text("Continue").frame(maxWidth: .infinity, minHeight: 54)
                .foregroundStyle(Quiet.paper).background(Quiet.ink, in: Capsule())
        }.accessibilityIdentifier("maya.learn")
    }

    private var choices: some View {
        VStack(spacing: 4) { accept; decline }.font(Tour.heading(16))
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(online ? String(localized: "No clear pattern yet.") :
                 String(localized: "Sample complete.")).font(Tour.heading(22))
                .accessibilityIdentifier("maya.summary")
            // Learning is part of the agreement on the first screen. This is a
            // continue step with a quiet opt-out, never another permission question.
            Text("Your Bubbleprint grows as you text.").font(Tour.heading(20)).tracking(-0.2)
                .accessibilityIdentifier("maya.learningNote")
            choices.modifier(MayaEntrance(delay: 1.5))
        }.padding(.horizontal, 22).padding(.top, 22).padding(.bottom, 18)
    }

    private func decide(_ learn: Bool) {
        if returning && !learn { finish(); return }
        requestedLearning = learn
        guard let owner else { reset(); return }
        let samples = learn ? safeAnswers.compactMap(DraftStyle.practice) : []
        do {
            try ActivityLearning.set(learn, for: owner, samples: samples)
            try ActivityLearning.recordChoice(learn, for: owner)
            carry.clear()
            guard learn else { finish(); return }
            carry.owner = owner
            carry.samples = samples
            carry.sample = history.last.flatMap { line in
                let last = line.text.components(separatedBy: "\n").last ?? line.text
                return EditMemory.safe(last) ? last : nil
            }
            #if NEXTBUBBLE_HOSTED
            carry.authored = safeAnswers.filter(EditMemory.safe)
            if let sketch {
                let cloud = owner.hasLogin && owner.consent
                try sketch.save(for: owner, cloud: cloud)
                carry.bubbleprint = sketch
            }
            carry.guest = !owner.hasLogin && !samples.isEmpty
            if carry.guest { try carry.checkpoint(sketch, for: owner) }
            #endif
            finish()
        } catch { failed = true }
    }
}

private struct AddedBubbleprintView: View {
    let outcome: PracticeBubbleprint.SaveOutcome
    let language: ChatLanguage
    let owner: Vault.CaptureContext?
    let seePrint: () -> Void
    let chatAnother: () -> Void
    @State private var dropped: Set<String> = []

    private var languageName: String {
        Locale.current.localizedString(forLanguageCode: language.rawValue)?.capitalized ?? language.name
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                BubbleprintMark(seed: outcome.seed, details: outcome.details)
                    .frame(width: 96, height: 96)
                    .padding(.top, 12)
                VStack(spacing: 6) {
                    Text("Added to your Bubbleprint")
                        .font(Quiet.sans(28, .semibold, relativeTo: .title))
                        .tracking(-0.5)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Text("Nothing was replaced. Remove anything that isn’t you.")
                        .font(Quiet.text).foregroundStyle(Quiet.muted)
                        .multilineTextAlignment(.center)
                }

                if !outcome.added.isEmpty {
                    VStack(spacing: 10) {
                        ForEach(outcome.added) { move in
                            if dropped.contains(move.topic) {
                                Text("Removed. It won’t come back from this chat.")
                                    .font(Quiet.caption).foregroundStyle(Quiet.muted)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(16)
                                    .background(Quiet.stone, in: RoundedRectangle(cornerRadius: 20))
                            } else {
                                HStack(alignment: .top, spacing: 10) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("New · \(languageName)")
                                            .font(Quiet.sans(12, .semibold)).foregroundStyle(Quiet.deep)
                                            .padding(.horizontal, 9).padding(.vertical, 3)
                                            .background(Quiet.mint, in: Capsule())
                                        Text(verbatim: move.pattern)
                                            .font(Quiet.sans(16, .semibold)).foregroundStyle(Quiet.ink)
                                            .fixedSize(horizontal: false, vertical: true)
                                        if let quote = move.evidence, quote.hasVisibleText {
                                            Text(verbatim: "“\(quote)”")
                                                .font(Tour.meaning(17)).foregroundStyle(Quiet.clay)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    Button { remove(move.topic) } label: {
                                        Image(systemName: "xmark").font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(Quiet.muted).frame(width: 44, height: 44)
                                    }.accessibilityLabel("Remove")
                                }
                                .padding(.leading, 16).padding(.vertical, 14).padding(.trailing, 4)
                                .background(Quiet.card, in: RoundedRectangle(cornerRadius: 22))
                                .shadow(color: Quiet.divider, radius: 0, y: 1)
                            }
                        }
                    }
                }

                if !outcome.reinforced.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("More sure now").font(Quiet.sans(14, .semibold)).foregroundStyle(Quiet.muted)
                        ForEach(outcome.reinforced) { move in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(Quiet.teal)
                                Text(verbatim: move.pattern).font(Quiet.sans(15)).foregroundStyle(Quiet.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .background(Quiet.card, in: RoundedRectangle(cornerRadius: 22))
                    .shadow(color: Quiet.divider, radius: 0, y: 1)
                }

                VStack(spacing: 8) {
                    Button(action: seePrint) {
                        Text("See my Bubbleprint").companionCapsule(height: 54)
                    }.accessibilityIdentifier("added.seePrint")
                    Button(action: chatAnother) {
                        Text("Chat with someone else").font(Quiet.action).foregroundStyle(Quiet.deep)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }.accessibilityIdentifier("added.another")
                }.padding(.top, 8)
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            .frame(maxWidth: 570).frame(maxWidth: .infinity)
        }
        .background(Quiet.paper)
    }

    private func remove(_ topic: String) {
        dropped.insert(topic)
        guard let owner else { return }
        _ = try? TypingStyle.update(owner: owner) { style in
            guard var portrait = style.portrait else { return }
            portrait.change(topic, to: nil)
            style.portrait = portrait
        }
    }
}

private struct PersonaAvatar: View {
    let persona: PracticeDialogue.Persona
    let size: CGFloat

    var body: some View {
        Group {
            if let image = UIImage(named: persona.imageName) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Circle().fill(Tour.color(persona.colorHex))
                    Text(verbatim: persona.initial)
                        .font(Quiet.sans(size * 0.44, .bold))
                        .foregroundStyle(Tour.color(0x1C1B20))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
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

private struct MayaReveal: View {
    let sketch: PracticeBubbleprint
    let language: ChatLanguage
    var adding = false
    let decline: () -> Void
    let keep: (PracticeBubbleprint) -> Void
    @State private var confirmed = false
    @State private var editing = false
    @State private var draft = ""
    @State private var correction: EditMemory.Pair?
    @Environment(\.dynamicTypeSize) private var size

    private var report: VoicePortrait.Report { sketch.report }
    private var edit: EditMemory.Pair? {
        let own = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard own != report.plain else { return nil }
        return EditMemory.Pair(source: .practice, language: language, before: report.styled, after: own)
    }

    var body: some View {
        FirstPage {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 16) {
                    BubbleprintMark(seed: sketch.initial.seed).frame(width: 72, height: 72)
                        .accessibilityHidden(true)
                    Text(adding ? String(localized: "Add to your Bubbleprint.") : String(localized: "Meet your Bubbleprint.")).font(Tour.heading(29)).tracking(-0.7)
                        .accessibilityAddTraits(.isHeader)
                }.firstArrival()
                Text(adding ? String(localized: "New observations from this chat — added alongside what you already have.") : String(localized: "A first impression from three messages.")).font(Quiet.caption)
                    .foregroundStyle(Quiet.muted).firstArrival(0.25)
                if let first = report.moves.first {
                    Text(verbatim: report.signature ?? first.pattern)
                        .font(Tour.meaning(23)).foregroundStyle(Quiet.deep).firstArrival(0.5)
                    if report.signature != nil && first.pattern != report.signature {
                        Text(verbatim: first.pattern).font(Quiet.text).firstArrival(0.8)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    if report.plain != report.styled {
                        Text("Plain").font(Quiet.caption).foregroundStyle(Quiet.muted)
                        Text(verbatim: report.plain).font(Quiet.text).padding(.bottom, 8)
                        Divider().padding(.bottom, 8)
                    }
                    Text(correction == nil ? String(localized: "With your Bubbleprint") : String(localized: "Your version"))
                        .font(Quiet.caption).foregroundStyle(Quiet.deep)
                    Text(verbatim: correction?.after ?? report.styled).font(Quiet.headline)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(18)
                .background(Quiet.card, in: RoundedRectangle(cornerRadius: 22)).firstArrival(1.05)
                if confirmed {
                    Text("Keep this Bubbleprint on your iPhone when you sign in. Learn from typing and edits on this device.")
                        .font(Quiet.caption).foregroundStyle(Quiet.muted)
                    Button(adding ? String(localized: "Add to my Bubbleprint") : String(localized: "Keep my Bubbleprint")) {
                        var result = sketch
                        result.correction = correction
                        keep(result)
                    }.buttonStyle(FirstButton()).accessibilityIdentifier("maya.learn")
                    editButton
                } else {
                    Text("Does that sound like you?").font(Quiet.headline).firstArrival(1.35)
                    let layout = size > .xLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        editButton
                        Button("That’s me") { confirmed = true }
                            .buttonStyle(FirstButton(size: 16)).accessibilityIdentifier("bubbleprint.yes")
                    }.firstArrival(1.55)
                }
                Button("No thanks", action: decline).font(Quiet.text)
                    .frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(Quiet.muted)
                    .accessibilityIdentifier("maya.decline").firstArrival(1.55)
            }
        }
        .sheet(isPresented: $editing) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 16) {
                    Text(verbatim: report.plain).font(Quiet.text).foregroundStyle(Quiet.muted)
                    TextField("Your version", text: $draft, axis: .vertical)
                        .lineLimit(2...5).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .font(Quiet.text).padding().background(Quiet.card, in: RoundedRectangle(cornerRadius: 16))
                        .accessibilityIdentifier("bubbleprint.version")
                    if draft.hasVisibleText && draft != report.styled && draft != report.plain && edit == nil {
                        Text("Shorten your edit or remove private details to save it.").font(Quiet.caption)
                    }
                    Spacer()
                }.padding(24).background(Quiet.paper).navigationTitle("Your version")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editing = false } }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") {
                                guard let edit else { return }
                                correction = edit
                                confirmed = true
                                editing = false
                            }.disabled(edit == nil).accessibilityIdentifier("bubbleprint.save")
                        }
                    }
            }.presentationDetents([.medium, .large])
        }
    }

    private var editButton: some View {
        Button("I’d change it") {
            draft = correction?.after ?? report.styled
            editing = true
        }.buttonStyle(FirstButton(secondary: true, size: 16)).accessibilityIdentifier("bubbleprint.edit")
    }
}
