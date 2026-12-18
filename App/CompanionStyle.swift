import SwiftUI

extension WritingCue {
    var title: String {
        switch self {
        case .lowercase: String(localized: "lowercase")
        case .sentenceCase: String(localized: "Capitals")
        case .noPeriod: String(localized: "no full stops")
        case .periods: String(localized: "full stops")
        case .brief: String(localized: "short")
        case .shorthand: String(localized: "abbreviations")
        case .emphatic: String(localized: "expressive punctuation")
        case .emoji: String(localized: "emoji")
        case .noEmoji: String(localized: "few emoji")
        case .arabizi: String(localized: "Arabizi")
        }
    }

    // Ordinary typing is reduced to counters. Do not retain or reconstruct a user's text.
    fileprivate var illustration: String {
        switch self {
        case .lowercase: String(localized: "hey, are you still coming?")
        case .sentenceCase: String(localized: "Hey, are you still coming?")
        case .noPeriod: String(localized: "i’ll be there")
        case .periods: String(localized: "I’ll be there.")
        case .brief: String(localized: "works for me")
        case .shorthand: String(localized: "omw rn")
        case .emphatic: String(localized: "really??")
        case .emoji: String(localized: "oops 😅")
        case .noEmoji: String(localized: "sounds good")
        case .arabizi: String(localized: "kifak?")
        }
    }
}

struct CompanionStyle: View {
    @Environment(StyleUpdates.self) private var updates
    @State private var owner: Vault.CaptureContext?
    @State private var typing = TypingStyle()
    @State private var memory = EditMemory()
    @State private var hasExamples = false
    @State private var expanded: WritingCue?
    @State private var message: String?
    @State private var undo: Undo?
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(PracticeCarry.self) private var carry

    #if NEXTBUBBLE_HOSTED
    @State private var showConsent = false
    @State private var editing: VoicePortrait.Move?
    @State private var edit = ""
    @State private var showAll = false
    @State private var refreshing = false
    private var portrait: VoicePortrait { typing.portrait ?? VoicePortrait() }
    private var learning: Bool { typing.enabled && typing.portrait?.enabled == true }

    private var portraitSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let plain = portrait.plain, let styled = portrait.styled, !portrait.moves.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Same thought, your way").font(Quiet.action)
                    Text(verbatim: plain).font(Quiet.text).foregroundStyle(Quiet.muted)
                    Text(verbatim: styled).font(Tour.meaning(21)).foregroundStyle(Quiet.deep)
                }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Quiet.mint, in: RoundedRectangle(cornerRadius: 22))
            }
            ForEach(Array(portrait.moves.prefix(showAll ? VoicePortrait.limit : 4))) { item in
                HStack(alignment: .top, spacing: 4) {
                    Button {
                        edit = item.pattern
                        editing = item
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: item.pattern).font(Quiet.headline).multilineTextAlignment(.leading)
                            if let quote = item.evidence {
                                Text(verbatim: "“" + quote + "”").font(Tour.meaning(18)).foregroundStyle(Quiet.deep)
                            }
                        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .padding(.leading, 16).padding(.vertical, 12).contentShape(Rectangle())
                    }.accessibilityHint("Edit")
                    Button { change(item.topic, to: nil) } label: {
                        Image(systemName: "xmark").font(.footnote.weight(.medium)).frame(width: 44, height: 44)
                    }.accessibilityLabel("Forget").accessibilityValue(Text(verbatim: item.pattern))
                }.background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
            }
            if portrait.moves.count > 4 {
                Button(showAll ? String(localized: "Show less") : String(localized: "Show all")) { showAll.toggle() }
                    .font(Quiet.action).foregroundStyle(Quiet.deep).frame(minHeight: 44)
            }
            if learning && portrait.moves.count < VoicePortrait.limit {
                Button {
                    edit = ""
                    editing = .init(topic: UUID().uuidString, pattern: "")
                } label: {
                    Label("Add a preference", systemImage: "plus").font(Quiet.action).frame(minHeight: 44)
                }.foregroundStyle(Quiet.deep)
            }
            Toggle("Learn with OpenAI", isOn: Binding(get: { learning }, set: { enabled in
                if enabled { showConsent = true }
                else { updatePortrait { $0.enabled = false; $0.pending = []; $0.revision = UUID() } }
            })).tint(Quiet.teal).font(Quiet.headline)
                .disabled(owner == nil)
            if refreshing { ProgressView() }
            else if learning && portrait.moves.isEmpty {
                Text("Your first patterns appear after a few different drafts.").font(Quiet.caption).foregroundStyle(Quiet.muted)
            }
            if learning && !portrait.pending.isEmpty {
                DisclosureGroup("Next sample") {
                    ForEach(portrait.pending, id: \.text) { sample in
                        Text(verbatim: sample.text).font(Quiet.text).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button("Clear sample") {
                        updatePortrait { $0.pending = []; $0.revision = UUID() }
                    }.frame(minHeight: 44)
                }.font(Quiet.caption)
            }
        }
        .alert("Learn with OpenAI", isPresented: $showConsent) {
            if let owner, owner.hasLogin && owner.consent {
                Button("Turn on") {
                    do { try PortraitLearning.enable(owner); reload() }
                    catch { message = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if owner?.consent == true {
                Text("Sends up to 12 of your drafts, even unsent ones, to OpenAI at a time. Uses one daily guidance request per update. Your patterns guide replies, translations and polish.")
            } else { Text("Open NextBubble to sign in and allow live replies.") }
        }
        .sheet(item: $editing) { item in
            NavigationStack {
                Form {
                    TextField("How you text", text: $edit, axis: .vertical).lineLimit(2...5)
                    Text("Used with OpenAI when writing for you.").font(Quiet.caption)
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editing = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            change(item.topic, to: edit.trimmingCharacters(in: .whitespacesAndNewlines))
                            editing = nil
                        }.disabled(!edit.hasVisibleText || edit.utf16.count > 240 ||
                            edit.contains(where: \.isNewline) || ClipboardFilter.containsPrivateValue(edit) ||
                            VoiceLearning.scrub(edit) != edit)
                    }
                }
            }.presentationDetents([.medium, .large])
        }
    }

    private func change(_ topic: String, to text: String?) {
        updatePortrait { $0.change(topic, to: text) }
    }

    private func updatePortrait(_ change: (inout VoicePortrait) -> Void) {
        guard let owner else { return }
        undo = nil
        do {
            try TypingStyle.update(owner: owner) { current in
                guard var currentPortrait = current.portrait else { return }
                change(&currentPortrait)
                current.portrait = currentPortrait
            }
        } catch { message = error.localizedDescription }
        reload()
    }
    #endif

    private struct Undo {
        let id = UUID()
        let title: String
        let typing: TypingStyle
        let edits: EditMemory
        let examples: String?
    }

    static func labels(_ typing: TypingStyle, _ edits: EditMemory) -> [WritingCue] {
        let combined = Set(typing.cues + edits.practice.cues)
        var labels = [WritingCue.lowercase, .sentenceCase, .periods, .noPeriod, .brief, .shorthand,
                      .emphatic, .emoji, .noEmoji, .arabizi].filter { combined.contains($0) }
        for pair in [[WritingCue.lowercase, .sentenceCase], [.periods, .noPeriod], [.emoji, .noEmoji]] {
            if pair.allSatisfy(combined.contains) {
                labels.removeAll { pair.contains($0) && !typing.cues.contains($0) }
            }
        }
        return labels
    }

    private var labels: [WritingCue] { typing.portrait == nil ? Self.labels(typing, memory) : [] }
    private var count: Int { typing.samples + memory.practice.samples + memory.pairs.count }

    var body: some View {
        CompanionInner {
            Text("How you text").companionTitle()
            if count > 0 {
                Text(count == 1 ? String(localized: "From 1 message") : String(localized: "From \(count) messages")).font(Quiet.text)
                    .foregroundStyle(Quiet.muted).padding(.top, -6)
            }
            #if NEXTBUBBLE_HOSTED
            portraitSection
            #endif
            VStack(spacing: 8) {
                ForEach(labels, id: \.self) { cue in
                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            withAnimation(reduce ? nil : .easeInOut(duration: 0.22)) {
                                expanded = expanded == cue ? nil : cue
                            }
                        } label: {
                            HStack {
                                Text(cue.title).font(Tour.meaning(22))
                                Spacer()
                                if updates.new.contains(cue) {
                                    Text("New").font(Quiet.sans(12, .semibold)).foregroundStyle(Quiet.deep)
                                        .padding(.horizontal, 8).padding(.vertical, 2).background(Quiet.mint, in: Capsule())
                                }
                            }
                                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                                .contentShape(Rectangle())
                        }.accessibilityValue(Text(expanded == cue ? String(localized: "Expanded") : String(localized: "Collapsed")))
                        if expanded == cue {
                            HStack(spacing: 10) {
                                Text("Example · “\(cue.illustration)”").font(Quiet.text).foregroundStyle(Quiet.muted)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Button("Forget") { forget(cue) }
                                    .font(Quiet.sans(14, .semibold)).foregroundStyle(Quiet.danger)
                                    .padding(.horizontal, 16).frame(minHeight: 44).background(Quiet.stone, in: Capsule())
                            }.padding(.bottom, 14)
                        }
                    }.padding(.horizontal, 18).background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
                }
            }.padding(.top, 8)
            if labels.isEmpty && typing.portrait?.moves.isEmpty != false {
                NavigationLink(value: CompanionRoute.teach) {
                    Text("Teach it how you text").companionCapsule(height: 54)
                }
            }
            Toggle(isOn: Binding(get: { typing.enabled || memory.enabled }, set: setLearning)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Learn from my activity").font(Quiet.headline)
                    Text("Local counts and saved edits.")
                        .font(Quiet.sans(13)).foregroundStyle(Quiet.muted)
                }
            }
            .accessibilityIdentifier("style.learning").disabled(owner == nil).tint(Quiet.teal).padding(.horizontal, 18).padding(.vertical, 14)
            .frame(minHeight: 64).background(Quiet.card, in: RoundedRectangle(cornerRadius: 20)).padding(.top, 14)
            NavigationLink("Saved edits and examples", value: CompanionRoute.voice)
                .font(Quiet.action).foregroundStyle(Quiet.deep).frame(minHeight: 44)
            if count > 0 || hasExamples || memory.hasPracticePreference || typing.portrait != nil {
                Button("Forget all of it") { forget(nil) }.font(Quiet.sans(14, .semibold)).foregroundStyle(Quiet.danger)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            if let message { Text(message).font(Quiet.text) }
        }
        .safeAreaInset(edge: .bottom) {
            if let undo { CompanionUndo(text: undo.title) { restore(undo) } }
        }
        .task(id: undo?.id) {
            guard undo != nil else { return }
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            undo = nil
        }
        .onAppear { reload() }
        #if NEXTBUBBLE_HOSTED
        .task(id: phase) {
            guard phase == .active else { editing = nil; edit = ""; return }
            refreshing = true
            defer { refreshing = false; reload() }
            do { try await PortraitLearning.refresh() }
            catch is CancellationError {} catch { message = error.localizedDescription }
        }
        #endif
        .onDisappear {
            updates.refresh(labels, for: owner, acknowledge: true)
            undo = nil
        }
        .onChange(of: phase) { _, value in
            if value == .active { reload() } else { undo = nil }
        }
    }

    private func reload() {
        do {
            let context = try Vault.captureContext()
            try context.withCurrent {
                typing = try TypingStyle.load()
                memory = try EditMemory.load()
                hasExamples = !(try Vault.load()).myTexts.isEmpty
                owner = context
            }
        } catch {
            owner = nil
            typing = TypingStyle()
            memory = EditMemory()
            hasExamples = false
            undo = nil
            message = error.localizedDescription
        }
    }

    private func setLearning(_ on: Bool) {
        guard let owner else { return }
        undo = nil
        do {
            try ActivityLearning.set(on, for: owner)
            if !on { carry.clear() }
            message = nil
        } catch { message = error.localizedDescription }
        reload()
    }

    private func forget(_ cue: WritingCue?) {
        guard let owner else { return }
        undo = nil
        do {
            try owner.withCurrent {
                let oldTyping = try TypingStyle.load()
                let oldEdits = try EditMemory.load()
                var preferences = try Vault.load()
                let backup = Undo(title: cue.map { String(localized: "Forgot \($0.title).") } ?? String(localized: "Forgotten."),
                                  typing: oldTyping, edits: oldEdits, examples: cue == nil ? preferences.myTexts : nil)
                try TypingStyle.update(owner: owner) { value in
                    if let cue { value.forgetPattern(cue) }
                    else { value = TypingStyle(); value.setEnabled(oldTyping.enabled) }
                }
                try EditMemory.update(owner: owner) { value in
                    if let cue { value.forgetPattern(cue) }
                    else { value = EditMemory(); value.setEnabled(oldEdits.enabled) }
                }
                if cue == nil {
                    preferences.myTexts = ""
                    try Vault.save(preferences)
                }
                carry.clear()
                undo = backup
                expanded = nil
                message = nil
            }
        } catch { message = error.localizedDescription }
        reload()
    }

    private func restore(_ previous: Undo) {
        guard let owner else { return }
        undo = nil
        do {
            try owner.withCurrent {
                var preferences = try Vault.load()
                guard try TypingStyle.load() == typing, try EditMemory.load() == memory,
                      previous.examples == nil || preferences.myTexts.isEmpty else {
                    throw TranslateIssue("Your style changed. Couldn’t undo.")
                }
                try TypingStyle.update(owner: owner) { value in
                    guard value == typing else { return }
                    value = previous.typing
                    value.setEnabled(previous.typing.enabled)
                }
                try EditMemory.update(owner: owner) { value in
                    guard value == memory else { return }
                    value = previous.edits
                    value.prune()
                    value.setEnabled(previous.edits.enabled)
                }
                if let examples = previous.examples {
                    preferences.myTexts = examples
                    try Vault.save(preferences)
                }
            }
        } catch { message = error.localizedDescription }
        reload()
    }
}

extension Quiet {
    static let danger = pair(0xA3302A, 0xF08A80)
}

struct CompanionUndo: View {
    let text: String
    let action: () -> Void
    var body: some View {
        HStack {
            Text(text).font(Quiet.text)
            Spacer()
            Button("Undo", action: action).font(Quiet.action).frame(minHeight: 44)
        }.padding(.horizontal, 18).padding(.vertical, 4)
            .foregroundStyle(Quiet.paper).background(Quiet.ink, in: RoundedRectangle(cornerRadius: 18))
            .padding(16)
    }
}
#if NEXTBUBBLE_HOSTED
@MainActor enum PortraitLearning {
    private static var running = false
    private static var retryAfter = Date.distantPast

    static func enable(_ owner: Vault.CaptureContext, practice: [String] = []) throws {
        guard owner.hasLogin && owner.consent else { throw TranslateIssue(LiveService.signIn) }
        try TypingStyle.update(owner: owner) { style in
            style.setEnabled(true)
            var portrait = style.portrait ?? VoicePortrait()
            portrait.enabled = true
            portrait.revision = UUID()
            for line in practice { portrait.collect(line) }
            style.portrait = portrait
        }
    }

    static func refresh() async throws {
        guard !running, Date() >= retryAfter, !Task.isCancelled,
              let owner = try? Vault.captureContext(), owner.hasLogin, owner.consent,
              let style = try? owner.withCurrent({ try TypingStyle.load() }),
              let grant = style.permission, let snapshot = style.portrait else { return }
        let lines = snapshot.batch()
        guard !lines.isEmpty else { return }
        running = true
        defer { running = false }
        let client = AIClient(settings: try owner.withCurrent { try Vault.load() })
        let language = client.settings.primary.rawValue
        let input: AIClient.Object = ["kind":"guidance","primary":language,"language":language,
                                      "voiceStudy":lines,"existing":snapshot.moves.map { ["topic":$0.topic,"pattern":$0.pattern,"locked":$0.custom == true] }]
        let proof = try await client.renewedAccess()
        let request = try owner.withCurrent {
            let current = try TypingStyle.load()
            guard current.permission == grant, current.portrait == snapshot,
                  current.portrait?.batch() == lines else { throw CancellationError() }
            return try client.approvedRequest(input, proof: proof)
        }
        try Task.checkCancellation()
        retryAfter = Date().addingTimeInterval(600)
        let (data, response) = try await client.session.data(for: request)
        try LiveService.check(response, data, request: request)
        try Task.checkCancellation()
        try client.verifySession()
        struct Result: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String }
                let message: Message
            }
            let choices: [Choice]
        }
        guard let raw = try JSONDecoder().decode(Result.self, from: data).choices.first?.message.content else {
            throw TranslateIssue("Couldn’t read the reply. Try again.")
        }
        let report = try JSONDecoder().decode(VoicePortrait.Report.self, from: Data(raw.utf8))
        try TypingStyle.update(owner: owner, permission: grant) { latest in
            guard latest.portrait?.revision == snapshot.revision else { return }
            latest.portrait?.merge(report, lines: lines)
        }
        retryAfter = .distantPast
    }
}
#endif
