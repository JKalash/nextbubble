import SwiftUI

// Ephemeral until the user chooses to keep this exercise. Only the user's
// three replies support the sketch. Neither side of the demonstration is a
// writing sample. A correction is recorded separately as an explicit edit.
struct PracticeBubbleprint: Codable {
    private(set) var initial = VoicePortrait()
    let report: VoicePortrait.Report
    let lines: [String]
    var correction: EditMemory.Pair?

    struct SaveOutcome {
        let added: [VoicePortrait.Move]
        let reinforced: [VoicePortrait.Move]
        let seed: String
        let details: Int
    }

    @discardableResult
    func save(for owner: Vault.CaptureContext, cloud: Bool = false, additiveOnly: Bool = false, language: ChatLanguage? = nil, personaName: String? = nil) throws -> SaveOutcome {
        if let correction {
            try EditMemory.update(owner: owner) { $0.learn(correction) }
        }
        var addedMoves: [VoicePortrait.Move] = []
        var reinforcedMoves: [VoicePortrait.Move] = []
        var resultSeed = initial.seed
        var resultDetails = 0
        try TypingStyle.update(owner: owner) { style in
            guard style.enabled else { return }
            let basicTopics: Set<String> = ["lowercase_starts", "sentence_case", "short_replies", "omit_periods", "final_periods", "conversational_rhythm"]
            let existingMoves = style.portrait?.moves ?? []
            let existingByTopic = Dictionary(uniqueKeysWithValues: existingMoves.map { ($0.topic, $0) })
            let onlyBasicExisting = !existingMoves.isEmpty && existingMoves.allSatisfy { basicTopics.contains($0.topic) }
            let incomingHasRicher = report.moves.contains { !basicTopics.contains($0.topic) }
            let preserveSignature = !existingMoves.isEmpty && !(onlyBasicExisting && incomingHasRicher)
            var portrait = style.portrait ?? initial
            portrait.enabled = true
            if cloud {
                for line in lines { portrait.collect(line, practice: true) }
            }
            var taggedReport = report
            if let lang = language?.rawValue {
                for i in taggedReport.moves.indices where taggedReport.moves[i].language == nil {
                    taggedReport.moves[i].language = lang
                }
            }
            if let personaName, personaName.hasVisibleText {
                for i in taggedReport.moves.indices {
                    taggedReport.moves[i].sourcePersona = personaName
                }
            }
            portrait.merge(taggedReport, lines: lines, preservingSignature: preserveSignature, additiveOnly: additiveOnly)
            let touched = Set(portrait.newTopics ?? [])
            for move in portrait.moves where touched.contains(move.topic) {
                if existingByTopic[move.topic] != nil { reinforcedMoves.append(move) }
                else { addedMoves.append(move) }
            }
            if let correction {
                if portrait.plain == report.plain && portrait.styled == report.styled { portrait.styled = correction.after }
            }
            portrait.enabled = cloud
            if !cloud { portrait.discardPending() }
            resultSeed = portrait.seed
            resultDetails = portrait.markDetails
            style.portrait = portrait
        }
        return SaveOutcome(added: addedMoves, reinforced: reinforcedMoves, seed: resultSeed, details: resultDetails)
    }

    static func local(_ lines: [String], language: ChatLanguage, allowPartial: Bool = false) -> Self? {
        guard let report = VoicePortrait.localSketch(lines: lines, language: language, allowPartial: allowPartial) else { return nil }
        return Self(report: report, lines: lines)
    }

    #if NEXTBUBBLE_HOSTED
    static func sketch(_ lines: [String], language: ChatLanguage, owner: Vault.CaptureContext, route: Rehearsal.Route) async throws -> Self? {
        guard lines.count == 3, Set(lines).count == 3, lines.allSatisfy(EditMemory.safe),
              ClipboardFilter.privateExampleIndices(lines).isEmpty,
              !ClipboardFilter.containsPrivateValue(lines.joined(separator: "\n")) else { return nil }
        let data: Data
        if route == .sponsored {
            let payload: AIClient.Object = ["kind":"reply", "practice":"bubbleprint", "language":language.rawValue,
                                            "primary":language.rawValue, "voiceStudy":lines]
            data = try await PracticeAttestation.shared.submit(JSONSerialization.data(withJSONObject: payload), owner: owner)
        } else {
            guard route == .account, owner.hasLogin, owner.consent else { return nil }
            let client = try owner.withCurrent { AIClient(settings: try Vault.load(), voice: nil) }
            let proof = try await client.renewedAccess()
            let request = try owner.withCurrent {
                let style = try TypingStyle.load()
                var prior = style.portrait ?? VoicePortrait()
                if !style.enabled { prior.enabled = false }
                let input = prior.practiceRequest(lines: lines, language: language.rawValue)
                return try client.approvedRequest(input, proof: proof)
            }
            let (body, response) = try await client.session.data(for: request)
            try client.check(response, body: body, request: request)
            try client.verifySession()
            data = body
        }
        try Task.checkCancellation()
        struct Envelope: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String }
                let message: Message
            }
            let choices: [Choice]
        }
        return try owner.withCurrent {
            guard data.count <= 262144,
                  let raw = try JSONDecoder().decode(Envelope.self, from: data).choices.first?.message.content else { return nil }
            var report = try JSONDecoder().decode(VoicePortrait.Report.self, from: Data(raw.utf8))
            // A maintenance operation on an older trait is not a discovery
            // from these three answers. Leave it to a full refresh.
            report.moves.removeAll { $0.operation == "retire" || $0.operation == "weaken" }
            guard !report.moves.isEmpty, report.moves.allSatisfy({ move in
                guard let quote = move.evidence, quote.hasVisibleText, move.custom == nil else { return false }
                return lines.contains(where: { $0.contains(quote) })
            }) else { return nil }
            return Self(report: report, lines: lines)
        }
    }
    #endif
}

// This walkthrough alone may cross the sign-in boundary. Never load a
// guest archive into an account or carry over a signed-in user's practice.
@MainActor @Observable final class PracticeCarry {
    // A one-use receipt for this walkthrough. Store only an opaque ID in
    // defaults. The approved sketch lives in the same protected guest scope
    // as the other writing data. Never restore an unrelated guest archive.
    private struct Receipt: Codable {
        let id: String
        let date: Date
        let epoch: UUID?
        var sketch: PracticeBubbleprint?
    }
    private static let key = "maya-agreement-v1"
    private var receiptKey: String { FirstRun.key("mayaReceipt") }
    private var receipt: Receipt?
    var agreedOwner: Vault.CaptureContext?
    func agree(_ owner: Vault.CaptureContext) throws {
        #if NEXTBUBBLE_HOSTED
        guard !owner.hasLogin else { agreedOwner = owner; return }
        let fresh = Receipt(id: UUID().uuidString, date: Date(), epoch: owner.practiceEpoch)
        try owner.withCurrent { try Vault.save(fresh, account: Self.key) }
        receipt = fresh
        UserDefaults.standard.set(fresh.id, forKey: receiptKey)
        #endif
        agreedOwner = owner
    }

    func checkpoint(_ sketch: PracticeBubbleprint?, for guest: Vault.CaptureContext) throws {
        guard var current = receipt, agreedOwner == guest else { return }
        current.sketch = sketch
        try guest.withCurrent { try Vault.save(current, account: Self.key) }
        receipt = current
    }

    func restore(_ guest: Vault.CaptureContext) {
        #if NEXTBUBBLE_HOSTED
        guard !guest.hasLogin, let id = UserDefaults.standard.string(forKey: receiptKey),
              let stored = try? guest.withCurrent({ try Vault.load(Receipt.self, account: Self.key) }),
              stored.id == id else { return }
        guard stored.epoch == guest.practiceEpoch,
              (0...1800).contains(Date().timeIntervalSince(stored.date)) else {
            endAgreement()
            return
        }
        receipt = stored
        agreedOwner = guest
        guard let sketch = stored.sketch else { return }
        owner = guest
        self.guest = true
        bubbleprint = sketch
        authored = sketch.lines
        samples = authored.compactMap(DraftStyle.practice)
        #endif
    }

    func endAgreement() {
        UserDefaults.standard.removeObject(forKey: receiptKey)
        receipt = nil
        agreedOwner = nil
        #if NEXTBUBBLE_HOSTED
        try? Vault.removePracticeReceipt(account: Self.key)
        #endif
    }

    var bubbleprint: PracticeBubbleprint?
    var authored: [String] = []
    var sample: String?
    var samples: [DraftStyle] = []
    var edits: [EditMemory.Pair] = []
    var feedback: PracticeFeedback?
    var offered = false
    var guest = false
    var owner: Vault.CaptureContext?

    // Only the account screen can advance the exercise across a successful
    // sign-in or consent change. Other profile changes invalidate it.
    #if NEXTBUBBLE_HOSTED
    func advance(from previous: Vault.CaptureContext?, to expected: LiveSession?) {
        guard owner != nil else { return }
        guard owner == previous, let expected,
              let current = try? Vault.captureContext(), current.hasLogin,
              let active = try? current.withCurrent({ try StoreAccess.current(expected) }),
              active.consentID == expected.consentID, active.pendingDeletion != true else {
            clear()
            return
        }
        owner = current
        sample = nil
    }
    #endif

    // A declined edit option also declines importing edits. Allow all only
    // enables future learning. Copying an exercise still needs its own tap.
    func applied(_ permissions: SetupPermissions) {
        if !permissions.edits { leaveSeparate() }
        else { offered = true }
    }

    func leaveSeparate() {
        clear()
        offered = true
    }

    func clear() {
        owner = nil
        sample = nil
        samples = []
        authored = []
        bubbleprint = nil
        edits = []
        feedback = nil
        offered = false
        guest = false
    }
}

struct VoiceStudio: View {
    @Environment(PracticeCarry.self) private var carry
    @State private var edits: [EditMemory.Pair] = []
    // nil is the writer's independent draft after choosing Neither. Only
    // the visible choice may contribute an edit or sample when saving.
    @State private var rewrites: [Int?: String] = [:]
    @State private var confirmClose = false
    @State private var writingOwn = false
    @State private var practiceKind: Rehearsal.Help?
    var setup: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var phase
    @FocusState private var writing: Bool

    private enum Page { case choose, chat, review }
    @State private var page = Page.choose
    @State private var scene = ""
    @State private var language = ChatLanguage.en
    @State private var base = ChatLanguage.en
    @State private var owner: Vault.CaptureContext?
    @State private var route = Rehearsal.Route.offline
    @State private var connecting = false
    private var live: Bool { route != .offline }
    @State private var lines: [Rehearsal.Line] = []
    @State private var samples: [DraftStyle] = []
    @State private var corrections: [(DraftStyle,DraftStyle)] = []
    @State private var draft = ""
    @State private var confirmDiscard = false
    @State private var original: String?
    @State private var inserted: String?
    @State private var ideaIndex = 0
    @State private var suggestions: [Rehearsal.Option] = []
    @State private var revealed = Set<UUID>()
    @State private var addingOther = false
    @State private var request: Rehearsal.Help?
    @State private var issue: String?
    @State private var retryPartner = false
    @State private var kept = false
    @State private var choice: Int?
    @State private var allowLearning = false
    private var count: Int { lines.filter(\.mine).count }
    private var text: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var role: String { scene.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var style: TypingStyle {
        var summary = TypingStyle()
        addObservations(to: &summary)
        return summary
    }
    private func addObservations(to summary: inout TypingStyle) {
        for sample in samples { summary.record(sample) }
        for (from, to) in corrections { summary.recordEdit(from: from, to: to) }
    }
    private var changes: Animation? { reduce ? nil : .spring(duration: 0.32, bounce: 0.12) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    if protectsDraft { confirmClose = true }
                    else { dismiss() }
                } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }.accessibilityLabel("Close practice")
                Spacer()
                Text(page == .chat ? "\(count) of 3 messages" : "NextBubble").font(Tour.body(14, .bold))
                Spacer()
                if page == .chat && count > 0 {
                    Button("Finish") {
                        // Undo can still restore the writer’s original after clearing a suggestion.
                        if !text.isEmpty || original?.isEmpty == false {
                            writing = false
                            confirmDiscard = true
                        } else { review() }
                    }
                    .font(Tour.body(14, .bold)).frame(minHeight: 44)
                    .accessibilityIdentifier("voice.finish").disabled(request != nil && request != .partner)
                } else { TourMark(size: 24).frame(width: 44) }
            }.padding(.horizontal, 12).padding(.top, 8)
            if let issue {
                HStack {
                    Text(issue).font(Tour.body(13)).foregroundStyle(Tour.peach)
                    if retryPartner {
                        Button("Try again") { retryPartner = false; self.issue = nil; request = .partner }
                            .font(Tour.body(13, .bold)).frame(minHeight: 44)
                            .accessibilityIdentifier("voice.retry")
                    }
                }.padding(.horizontal, 10).padding(.vertical, retryPartner ? 0 : 10)
                    .frame(maxWidth: .infinity).background(Tour.peachWash)
            }
            switch page {
            case .choose: choose
            case .chat: conversation
            case .review: reviewPanel
            }
        }
        .onboardingSurface()
        // The Finish button disappears when the alert opens the review.
        .alert("Discard this draft and finish?", isPresented: $confirmDiscard) {
            Button("Keep editing", role: .cancel) { writing = true }
            Button("Discard and finish", role: .destructive) {
                clearComposer()
                review()
            }
        } message: {
            Text("Only messages you’ve already added will count toward practice.")
        }
        .interactiveDismissDisabled(protectsDraft)
        .alert("Discard your writing and close?", isPresented: $confirmClose) {
            Button("Keep editing", role: .cancel) {}
            Button("Discard and close", role: .destructive) { dismiss() }
        } message: {
            Text("You’ll lose your unsaved practice. You can keep editing instead.")
        }
        .modifier(ConversationPrivacyCover())
        .onAppear {
            owner = try? Vault.captureContext()
            route = .current()
            base = (try? Vault.load().primary) ?? .en
            language = base
        }
        .onChange(of: phase) { _, value in
            if value == .active, owner != (try? Vault.captureContext()) { dismiss() }
        }
        #if NEXTBUBBLE_HOSTED
        .task(id: owner) {
            guard let owner, owner.hasLogin else { return }
            do { try await owner.waitForChange() } catch { return }
            if !Task.isCancelled { dismiss() }
        }
        #else
        .sheet(isPresented: $connecting, onDismiss: { route = .current() }) {
            NavigationStack {
                DeveloperConnectionView().toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { connecting = false } }
                }
            }.modifier(ConversationPrivacyCover())
        }
        #endif
        .task(id: request) {
            guard let request else { return }
            await respond(request)
        }
    }

    private var choose: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Who are you texting?").font(Tour.heading(33)).accessibilityAddTraits(.isHeader)
                Text(live ? "They’ll text first. You steer the conversation for three messages. Try a real dilemma with fictional details." :
                     "Write your own side of a conversation. Try a starting line below or make one up.")
                    .foregroundStyle(Tour.muted)
                TextField("Someone I met last weekend…", text: $scene)
                    .submitLabel(.done).padding(16).tourCard(18)
                    .accessibilityIdentifier("voice.scene")
                    .onChange(of: scene) { _, value in scene = String(value.unicodeScalars.prefix(160)) }
                sceneButton("A match in Madrid", "heart", .es)
                sceneButton("Someone I’ve just started seeing", "sparkles", base)
                sceneButton("A friend planning a night out", "moon.stars", base)
                sceneButton("My landlord in São Paulo", "key", .pt)
                HStack {
                    Text("They text in").font(Tour.body(14, .semibold))
                    Spacer()
                    Picker("Their language", selection: $language) {
                        ForEach(ChatLanguage.allCases) { Text($0.name).tag($0) }
                    }.labelsHidden().accessibilityLabel("Their language")
                }
                Text(route.disclosure).font(Tour.body(13)).foregroundStyle(Tour.muted)
                if live {
                    Text("Starting shares your scene, practice messages and style hints with AI. Drafts go when you ask for help. No saved chats. Use fictional details.")
                        .font(Tour.body(13)).foregroundStyle(Tour.muted)
                    Button("Start with AI") {
                        page = .chat
                        request = .partner
                    }.buttonStyle(TourPill()).disabled(!role.hasVisibleText).accessibilityIdentifier("voice.begin")
                }
                #if !NEXTBUBBLE_HOSTED
                if !live {
                    Button("Connect OpenAI") { connecting = true }.buttonStyle(TourPill())
                }
                #endif
                Button("Practice my wording offline") {
                    route = .offline
                    page = .chat
                    fallbackOpening()
                }.frame(maxWidth: .infinity, minHeight: 44).disabled(!role.hasVisibleText)
                    .accessibilityIdentifier("voice.offline")
            }.padding(22)
        }.scrollDismissesKeyboard(.interactively)
    }

    private func sceneButton(_ title: String, _ symbol: String, _ target: ChatLanguage) -> some View {
        Button {
            scene = title
            language = target
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 26).foregroundStyle(Tour.teal)
                Text(title).multilineTextAlignment(.leading)
                Spacer()
                if scene == title { Image(systemName: "checkmark.circle.fill").foregroundStyle(Tour.teal) }
            }
            .font(Tour.body(14, .semibold)).padding(14).frame(maxWidth: .infinity)
            .background(scene == title ? Tour.wash : Quiet.card, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(TourReadableButton()).accessibilityAddTraits(scene == title ? .isSelected : [])
    }

    private func fallbackOpening() {
        let opener: (String,String?)?
        switch (role, language) {
        case ("A match in Madrid", .es):
            opener = ("al final me he quedado sin planes 👀 tú qué haces?", "My plans fell through 👀 what are you up to?")
        case ("Someone I’ve just started seeing", .en):
            opener = ("you’ve been a little quiet. did I get the wrong idea about us?", nil)
        case ("A friend planning a night out", .en):
            opener = ("there’s one ticket left and it’s my payday. talk me out of it 😂", nil)
        case ("My landlord in São Paulo", .pt):
            opener = ("o encanador chegou mais cedo, posso abrir a porta?", "The plumber got here early. Can I open the door?")
        default: opener = nil
        }
        if let opener { lines.append(.init(mine: false, text: opener.0, meaning: opener.1)) }
    }

    private var conversation: some View {
        VStack(spacing: 10) {
            VStack(spacing: 4) {
                Text(role).font(Tour.heading(22)).lineLimit(2)
                Text(live ? "Practice · \(language.name) · AI" : "Practice · You write both sides")
                    .font(Tour.body(12)).foregroundStyle(Tour.muted)
            }
            ScrollViewReader { reader in
                GeometryReader { viewport in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            if lines.isEmpty && !live {
                                Text("What do you want to say? Or tap “Their line” to add the message you’re answering.")
                                    .foregroundStyle(Tour.muted)
                            }
                            ForEach(lines) { line in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(line.text)
                                        .foregroundStyle(line.mine ? Quiet.paper : Tour.ink)
                                        .padding(.horizontal, 15).padding(.vertical, 11)
                                        .background(line.mine ? Tour.deep : Quiet.card, in: RoundedRectangle(cornerRadius: 19))
                                        .accessibilityLabel((line.mine ? "You. " : "Them. ") + line.text)
                                    if let meaning = line.meaning {
                                        if revealed.contains(line.id) {
                                            Text(meaning).font(Tour.meaning(16)).foregroundStyle(Tour.peach)
                                        } else {
                                            Button {
                                                withAnimation(changes) { _ = revealed.insert(line.id) }
                                            } label: {
                                                Label("See meaning", systemImage: "eye")
                                                    .font(Tour.body(14, .semibold))
                                                    .frame(minHeight: 44)
                                                    .contentShape(Rectangle())
                                            }
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: line.mine ? .trailing : .leading)
                                .transition(reduce ? .opacity : .move(edge: .top).combined(with: .opacity))
                            }
                            if request != nil { TourDots().padding(12).tourCard() }
                            if !suggestions.isEmpty {
                                Spacer(minLength: 0)
                                preview.id("preview")
                            }
                            Color.clear.frame(height: 1).id("end")
                        }
                        .frame(minHeight: viewport.size.height, alignment: .top)
                        .padding(.horizontal, 18)
                    }.scrollDismissesKeyboard(.interactively)
                    .onChange(of: suggestions) { _, options in
                        if !options.isEmpty { reader.scrollTo("preview", anchor: .top) }
                    }
                    .onChange(of: ideaIndex) { _, _ in
                        if !suggestions.isEmpty { reader.scrollTo("preview", anchor: .top) }
                    }
                    .onChange(of: lines.count) { _, count in
                        // Keep the first incoming bubble and its button still.
                        guard count > 1 else { return }
                        withAnimation(changes) { reader.scrollTo("end", anchor: .bottom) }
                    }
                    .onChange(of: request) { _, action in
                        if action != nil && !lines.isEmpty { reader.scrollTo("end", anchor: .bottom) }
                    }
                    .onChange(of: writing) { _, _ in reader.scrollTo("end", anchor: .bottom) }
                }
            }
            if !style.cues.isEmpty {
                Text(style.cues.map(\.rawValue).joined(separator: " · ")).font(Tour.body(12, .semibold))
                    .foregroundStyle(Tour.deep).padding(10).background(Tour.wash, in: RoundedRectangle(cornerRadius: 15))
                    .accessibilityLabel("Your patterns. " + style.cues.map(\.rawValue).joined(separator: ", "))
            } else if count > 0 && !writing {
                Text("Only your own words count. Three messages can start to show patterns.")
                    .font(Tour.body(12)).foregroundStyle(Tour.muted).padding(.horizontal, 18)
            }
            if live && request == nil && suggestions.isEmpty {
                Text(coach).font(Tour.body(13, .medium)).foregroundStyle(Tour.deep)
                    .padding(.horizontal, 18).multilineTextAlignment(.center)
            }
            composer
        }
    }

    private var coach: String {
        if inserted != nil {
            return text == inserted ? "You can change any word before adding it. It goes to your practice partner." :
                "That edit is yours. You’ll decide what to keep at the end."
        }
        if !text.isEmpty {
            return language == base ? "Rewrite tidies up your words. You can undo it." : "Write in your own language, then try “Say it in \(language.name)”."
        }
        if count == 0 {
            if let opening = lines.last, opening.meaning != nil, !revealed.contains(opening.id) {
                return "Tap See meaning if you need it. Then answer in your own words."
            }
            return language == base ? "Start with what you’d actually text." : "Write your reply in your own language."
        }
        if count == 1 { return "Want a different angle? Try “I’m stuck” or type your own reply." }
        return "One last message. Say what you want to happen next."
    }

    private func insertPreview(_ value: String) {
        original = draft
        inserted = value
        draft = value
        suggestions = []
    }

    // Keep the full suggestion and meaning scrollable, even at large text
    // sizes. The original draft remains in the field until an explicit tap.
    @ViewBuilder private var preview: some View {
        if suggestions.count > 1 {
            IdeaCarousel(title: "Reply idea", prefix: "voice", index: $ideaIndex,
                         options: suggestions, insert: insertPreview)
        } else if let option = suggestions.first {
            Button { insertPreview(option.text) } label: {
                HStack {
                    optionText(option)
                    Spacer()
                    Text("Use").font(Quiet.action).foregroundStyle(Quiet.paper)
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .background(Quiet.teal, in: Capsule())
                }.padding(12).background(Tour.wash, in: RoundedRectangle(cornerRadius: 14))
            }.fixedSize(horizontal: false, vertical: true)
        }
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if !suggestions.isEmpty {
                Button(text.isEmpty ? "Write my own" : "Keep mine") {
                    suggestions = []
                    writing = true
                }.frame(minHeight: 44).foregroundStyle(Quiet.deep)
            } else if let original {
                Button("Undo", systemImage: "arrow.uturn.backward") {
                    draft = original
                    inserted = nil
                    self.original = nil
                }
            } else if live {
                HStack(spacing: 22) {
                    if text.isEmpty {
                        Button("I’m stuck", systemImage: "lightbulb") { ask(.ideas) }
                            .disabled(lines.isEmpty)
                    } else {
                        if language != base || LanguageDetector.confidentLanguage(in: text).map({ $0 != language }) == true {
                            Button("Say it in \(language.name)") { ask(.translate) }
                        }
                        Button("Rewrite", systemImage: "wand.and.stars") { ask(.polish) }
                    }
                }.frame(minHeight: 36)
            } else {
                Picker("Writing as", selection: $addingOther) {
                    Text("My message").tag(false)
                    Text("Their line").tag(true)
                }.pickerStyle(.segmented).disabled(!text.isEmpty || lines.count - count >= 5)
            }
            HStack(alignment: .bottom) {
                TextField(addingOther ? "What did they say?" : "Write it your way", text: $draft, axis: .vertical)
                    .focused($writing).lineLimit(1...4).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(12).background(Tour.bubble, in: RoundedRectangle(cornerRadius: 20))
                    .accessibilityIdentifier("voice.message")
                    .onChange(of: draft) { _, value in
                        suggestions = []
                        if value.unicodeScalars.count > 400 { draft = String(value.unicodeScalars.prefix(400)) }
                    }
                Button(action: submit) {
                    Image(systemName: "arrow.up").font(.headline).frame(width: 44, height: 44)
                        .foregroundStyle(Quiet.paper).background(text.isEmpty ? Tour.soft : Tour.teal, in: Circle())
                }.disabled(text.isEmpty).accessibilityLabel("Add to practice chat").accessibilityIdentifier("voice.send")
            }
        }
        .font(Tour.body(15, .medium)).disabled(request != nil)
        .padding(12).tourCard(24).padding(.horizontal, 10).padding(.bottom, 8)
    }

    private func optionText(_ option: Rehearsal.Option) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(option.text)
            if let meaning = option.meaning {
                Text(meaning).font(Tour.meaning(14)).foregroundStyle(Tour.peach)
            }
        }.multilineTextAlignment(.leading)
    }

    private func ask(_ help: Rehearsal.Help) {
        writing = false
        retryPartner = false
        issue = nil
        practiceKind = help
        request = help
    }

    private func submit() {
        guard !text.isEmpty, count < 3, request == nil else { return }
        let other = addingOther
        if !other {
            if let sample = DraftStyle.practice(original ?? text) { samples.append(sample) }
            if let inserted, let pair = EditMemory.Pair(source: .practice,
                language: practiceKind == .polish ? (LanguageDetector.confidentLanguage(in: text) ?? base) : language,
                before: inserted, after: text) {
                edits.append(pair)
            }
            if let inserted, EditMemory.safe(inserted), EditMemory.safe(text), let edit = StyleEdit(inserted), let updated = edit.match(text) {
                corrections.append((edit.before, updated))
            }
        }
        withAnimation(changes) { lines.append(.init(mine: !other, text: text, assisted: inserted != nil)) }
        clearComposer()
        if count == 3 { review() }
        else if live { request = .partner }
    }

    private func clearComposer() {
        original = nil
        inserted = nil
        draft = ""
        addingOther = false
        suggestions = []
    }

    private func review() {
        writing = false
        suggestions = []
        issue = nil
        page = .review
        request = live && count >= 3 ? .compare : nil
    }

    @MainActor private func respond(_ action: Rehearsal.Help) async {
        let input = action == .compare ? (lines.last(where: \.mine)?.text ?? "") : text
        do {
            guard let owner else { dismiss(); return }
            let result = try await Rehearsal.generate(action, scene: role, language: action == .compare ? base : language, base: base,
                                                       lines: lines, draft: input, cues: style.cues, route: route, owner: owner)
            guard !Task.isCancelled, request == action, let first = result.first else { return }
            if action == .partner {
                withAnimation(changes) {
                    lines.append(.init(mine: false, text: first.text, meaning: first.meaning))
                }
            } else if action == .compare && Set(result.map(\.text)).count == 1 {
                suggestions = result
                // The rewrite field edits this single result. There is no vote.
                choice = 0
            } else if action == .compare {
                suggestions = result.shuffled()
            } else {
                ideaIndex = 0
                suggestions = result
            }
        } catch {
            guard !Task.isCancelled, request == action else { return }
            if let reason = error as? Rehearsal.SponsorshipError {
                // Starting free practice never consents to spending account replies.
                route = .offline
                if lines.isEmpty { fallbackOpening() }
                let message = reason == .limit ? "The free practice limit was reached." : "Free practice is unavailable."
                issue = message + (action == .compare ? " Here’s what you wrote." : " Keep going offline. You write both sides.")
            } else if action == .partner {
                // Stay live. A failed reply is retried, never a switch to offline.
                retryPartner = true
                issue = "The reply didn’t arrive. Try again."
            } else if action == .compare {
                issue = "Couldn’t compare the two versions. Here’s what you wrote."
            } else {
                issue = "That didn’t work. Your draft is still here."
            }
        }
        request = nil
    }

    private var hasPracticeData: Bool {
        let decision = feedback
        return !samples.isEmpty || !edits.isEmpty || decision.hasPreference ||
            decision.sample != nil || decision.correction != nil
    }

    private var reviewPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                let same = suggestions.count == 2 && suggestions[0].text == suggestions[1].text
                Text(same ? "How would you say it?" : "What sounds like you?")
                    .font(Tour.heading(32)).accessibilityAddTraits(.isHeader)
                if request != nil { TourDots() }
                if same {
                    Text("You need a moment to check. Both drafts came out the same, so here’s just one.")
                        .foregroundStyle(Tour.muted).accessibilityIdentifier("voice.same")
                    optionText(suggestions[0]).padding(16).tourCard()
                    rewriteField
                } else if suggestions.count == 2 {
                    Text("A new message. You need a moment to check and will get back to them. Which is closer to how you’d say it?").foregroundStyle(Tour.muted)
                    ForEach(suggestions.indices, id: \.self) { index in
                        Button {
                            choice = index
                            writingOwn = true
                        } label: {
                            HStack {
                                optionText(suggestions[index])
                                Spacer()
                                Image(systemName: choice == index ? "checkmark.circle.fill" : "circle")
                            }.padding(16).tourCard()
                        }.disabled(kept).accessibilityAddTraits(choice == index ? .isSelected : [])
                    }
                    Button("Neither, let me write it") { choice = nil; writingOwn = true }.disabled(kept)
                        .accessibilityAddTraits(writingOwn && choice == nil ? .isSelected : [])
                    if writingOwn {
                        Text("How would you actually say it?").font(Tour.body(16, .bold))
                        rewriteField
                        if feedback.hasPreference {
                            Text("Your pick can reinforce patterns in your writing. A pick alone doesn’t save either option.")
                                .accessibilityIdentifier("voice.preference")
                                .font(Tour.body(13)).foregroundStyle(Tour.muted)
                        }
                    }
                } else if let last = lines.last(where: \.mine) {
                    Text(last.text).padding(16).tourCard()
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your writing so far").font(Tour.body(15, .bold))
                    if style.cues.isEmpty {
                        Text("No clear pattern yet. Learning from typing is a separate option in What it does.")
                    } else {
                        ForEach(style.cues, id: \.rawValue) { cue in
                            Label(cue.rawValue, systemImage: "checkmark")
                        }
                    }
                    if let pair = edits.last {
                        Text("You changed").font(Tour.body(13, .bold))
                        Text(pair.before).strikethrough()
                        Text(pair.after).font(Tour.body(16, .semibold))
                    }
                    if !rewrite.isEmpty {
                        Text("Your version").font(Tour.body(13, .bold))
                        Text(rewrite)
                        if feedback.sample?.arabizi == true && rewrite.contains(where: \.isNumber) {
                            Text("Only the writing pattern counts. This line won’t be saved as an edit.")
                                .font(Tour.body(13))
                        } else if !EditMemory.safe(rewrite) {
                            Text("We’ll leave this line out of learning because it may contain private details.")
                                .font(Tour.body(13))
                        }
                    }

                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Tour.wash, in: RoundedRectangle(cornerRadius: 22)).foregroundStyle(Tour.deep)
                Text("In any chat, copy their message for ideas or type your own draft to translate or polish it. Tap a suggestion to insert it. You decide when to send.")
                    .font(Tour.body(15)).foregroundStyle(Tour.muted)
                if kept {
                    Label(hasPracticeData ? "Habits saved to this profile" :
                          "Learning is on for future edits. No practice data saved.",
                          systemImage: "checkmark.circle.fill")
                } else {
                    Toggle("Learn from my edits", isOn: $allowLearning).font(Tour.body(15, .bold))
                        .accessibilityIdentifier("voice.optin")
                    Text("Keep practice patterns, preferences and up to 40 suggestions with your edits on this iPhone for up to 90 days, even if unsent. Style hints can go to AI for replies and Rewrite. Pause in What it does or delete in What it knows.")
                        .font(Tour.body(13)).foregroundStyle(Tour.muted)
                    if allowLearning {
                        Button(hasPracticeData ? "Save habits and turn on learning" : "Turn on edit learning", action: save)
                            .buttonStyle(TourPill(teal: true)).accessibilityIdentifier("voice.save").disabled(request != nil)
                    }
                }
                Button(setup == nil ? "Done" : "Set up my keyboard") {
                    if let setup {
                        carry.leaveSeparate()
                        if kept, let owner, owner == (try? Vault.captureContext()) {
                            carry.owner = owner
                            carry.sample = lines.last(where: { !$0.mine && EditMemory.safe($0.text) })?.text
                            #if NEXTBUBBLE_HOSTED
                            if !owner.hasLogin && hasPracticeData {
                                carry.guest = true
                                carry.samples = samples
                                carry.edits = edits
                                carry.feedback = savedFeedback
                            }
                            #endif
                        }
                        setup()
                    } else { dismiss() }
                }.buttonStyle(TourPill()).disabled((allowLearning && !kept) || request != nil)
                    .accessibilityIdentifier("voice.done")
                if !kept && !allowLearning {
                    Text("This chat won’t be saved to your profile. Existing settings won’t change.")
                        .font(Tour.body(12)).foregroundStyle(Tour.soft)
                }
            }.padding(22)
        }.scrollDismissesKeyboard(.interactively)
    }

    private var protectsDraft: Bool {
        guard !kept else { return false }
        switch page {
        case .choose: return false
        case .chat: return !text.isEmpty || original?.isEmpty == false || count > 0
        case .review: return rewrites.values.contains { $0.hasVisibleText }
        }
    }

    private func rewriteBinding(for selection: Int?) -> Binding<String> {
        Binding(get: { rewrites[selection] ?? "" },
                set: { rewrites[selection] = String($0.prefix(240)) })
    }

    @ViewBuilder private var rewriteField: some View {
        TextField("Write it your way", text: rewriteBinding(for: choice), axis: .vertical)
            .id(choice)
            .accessibilityIdentifier("voice.rewrite").lineLimit(1...4)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .padding(14).tourCard().disabled(kept)
        if !kept && rewrites.contains(where: { $0.key != choice && $0.value.hasVisibleText }) {
            Text("Only this choice counts. Switch back to see your other wording.")
                .font(Tour.body(13)).foregroundStyle(Tour.muted)
        }
        if feedback.correction != nil {
            Text(kept ? "Edit saved on this iPhone." : "Save habits below to remember this edit on your iPhone.")
                .font(Tour.body(13)).foregroundStyle(Tour.muted).accessibilityIdentifier("voice.correction")
        } else if rewrite.isEmpty {
            Text("Optional. Your version stays on this iPhone.")
                .font(Tour.body(13)).foregroundStyle(Tour.muted)
        } else if feedback.sample == nil {
            Text("This line won’t count as a new example.")
                .font(Tour.body(13)).foregroundStyle(Tour.muted)
        }
    }

    private var rewrite: String { (rewrites[choice] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    private var feedback: PracticeFeedback {
        PracticeFeedback(versions: suggestions.map(\.text), selected: choice, rewrite: rewrite, language: base)
    }
    @State private var savedFeedback: PracticeFeedback?
    private func save() {
        guard allowLearning, let owner, !kept, request == nil else { return }
        let decision = feedback
        do {
            try EditMemory.update(owner: owner) { value in
                value.setEnabled(true)
                value.learnPractice(samples, edits: edits, feedback: decision)
            }
            savedFeedback = decision
            kept = true
            issue = nil
        } catch { issue = "Couldn’t save habits. Try again or continue without saving." }
    }
}
