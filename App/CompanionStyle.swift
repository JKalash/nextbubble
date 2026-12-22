import SwiftUI
import UniformTypeIdentifiers
import UIKit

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
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(PracticeCarry.self) private var carry
    @State private var owner: Vault.CaptureContext?
    @State private var typing = TypingStyle()
    @State private var memory = EditMemory()
    @State private var displayName = ""
    @State private var hasExamples = false
    @State private var selectedLanguage: String?
    @State private var message: String?
    @State private var undo: Undo?

    #if NEXTBUBBLE_HOSTED
    private enum ActiveSheet: Identifiable {
        case tryPrint, sharePrint
        var id: Int { hashValue }
    }
    @State private var activeSheet: ActiveSheet?
    private var portrait: VoicePortrait { typing.portrait ?? VoicePortrait() }
    private var learning: Bool { typing.enabled && typing.portrait?.enabled == true }
    private var canShare: Bool { !portrait.moves.isEmpty }
    #endif

    private struct Undo {
        let id = UUID()
        let title: String
        let typing: TypingStyle
        let edits: EditMemory
        let examples: String?
    }

    static func labels(_ typing: TypingStyle, _ edits: EditMemory) -> [WritingCue] {
        guard typing.portrait?.moves.isEmpty != false else { return [] }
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

    private var labels: [WritingCue] { Self.labels(typing, memory) }

    private var messageCount: Int {
        let historyCount = typing.portrait?.history?.count ?? 0
        return max(historyCount, typing.samples + memory.practice.samples + memory.pairs.count)
    }

    /// The switch is on when either permission is. Name the ones actually granted.
    private var learningDetail: LocalizedStringKey {
        switch (memory.enabled, typing.enabled) {
        case (true, true): "Learning from edits and typing"
        case (true, false): "Learning from edits only"
        case (false, true): "Learning from typing only"
        case (false, false): "Paused. What it already knows stays until you remove it."
        }
    }

    private var pageTitle: String {
        displayName.hasVisibleText
            ? String(localized: "\(displayName)’s Bubbleprint")
            : String(localized: "My Bubbleprint")
    }

    #if NEXTBUBBLE_HOSTED
    private var availableLanguages: [String] {
        var seen: [String] = []
        for move in portrait.moves {
            for code in move.codes {
                let base = String(code.prefix(2)).lowercased()
                if !seen.contains(base) { seen.append(base) }
            }
        }
        return seen
    }

    private var activeLanguage: String? {
        guard availableLanguages.count > 1 else { return nil }
        if let selectedLanguage, availableLanguages.contains(selectedLanguage) { return selectedLanguage }
        return availableLanguages.first
    }

    private var visibleMoves: [VoicePortrait.Move] {
        let baseMoves: [VoicePortrait.Move]
        if let lang = activeLanguage {
            baseMoves = portrait.moves.filter { move in
                let codes = move.codes.map { String($0.prefix(2)).lowercased() }
                return codes.isEmpty || codes.contains(lang)
            }
        } else {
            baseMoves = portrait.moves
        }
        let genericTopics: Set<String> = ["lowercase_starts", "sentence_case", "short_replies", "omit_periods", "final_periods", "conversational_rhythm"]
        let fresh = Set(portrait.newTopics ?? [])
        let sorted = baseMoves.sorted { a, b in
            let aNew = fresh.contains(a.topic)
            let bNew = fresh.contains(b.topic)
            if aNew != bNew { return aNew }
            let aScore = a.distinctiveness ?? (genericTopics.contains(a.topic) ? 0.2 : 0.6)
            let bScore = b.distinctiveness ?? (genericTopics.contains(b.topic) ? 0.2 : 0.6)
            if aScore != bScore { return aScore > bScore }
            return false
        }
        let quoted = sorted.filter { $0.evidence?.hasVisibleText == true }
        return quoted.isEmpty ? sorted : quoted
    }

    private var visibleVocabulary: [VoicePortrait.Word] {
        guard let lex = portrait.lexicon else { return [] }
        let all = lex.phrases + lex.substitutions + lex.emoji
        return all.filter { $0.applies(to: activeLanguage) && $0.value.hasVisibleText }
    }

    private var heroSentence: String {
        if let lang = activeLanguage, lang != availableLanguages.first {
            if let first = visibleMoves.first { return first.pattern }
        }
        if let sig = portrait.signature, sig.hasVisibleText { return sig }
        if let first = visibleMoves.first { return first.pattern }
        return ""
    }

    private var metaLine: String {
        var parts: [String] = []
        if messageCount > 0 {
            parts.append(messageCount == 1
                         ? String(localized: "From 1 message")
                         : String(localized: "From \(messageCount) messages"))
        }
        let langNames = availableLanguages.compactMap { code -> String? in
            Locale.current.localizedString(forLanguageCode: code)?.capitalized
        }
        if !langNames.isEmpty {
            parts.append(ListFormatter.localizedString(byJoining: langNames))
        }
        return parts.joined(separator: " · ")
    }

    private func autonym(for code: String) -> String {
        let locale = Locale(identifier: code)
        return locale.localizedString(forLanguageCode: code)?.capitalized(with: locale) ?? code.uppercased()
    }
    #endif

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold)).frame(width: 18)
                    Text("Home").font(Quiet.action)
                }
                .foregroundStyle(Quiet.muted).frame(minHeight: 44).contentShape(Rectangle())
            }
            Spacer()
            #if NEXTBUBBLE_HOSTED
            if canShare {
                Button { activeSheet = .sharePrint } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Quiet.teal)
                        .frame(width: 44, height: 44)
                        .background(Quiet.card, in: Circle())
                        .shadow(color: Quiet.divider, radius: 0, y: 1)
                }
                .accessibilityLabel("Share my Bubbleprint")
                .accessibilityIdentifier("bubbleprint.share")
            }
            #endif
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .background(Quiet.paper)
    }

    #if NEXTBUBBLE_HOSTED
    @ViewBuilder private var heroCard: some View {
        let hasMoves = !portrait.moves.isEmpty
        if hasMoves {
            VStack(spacing: 16) {
                BubbleprintMark(seed: portrait.seed, details: portrait.markDetails)
                    .frame(width: 176, height: 176)
                    .accessibilityHidden(true)
                if availableLanguages.count > 1 {
                    HStack(spacing: 4) {
                        ForEach(availableLanguages, id: \.self) { code in
                            let on = activeLanguage == code
                            Button {
                                withAnimation(reduce ? nil : .easeInOut(duration: 0.18)) {
                                    selectedLanguage = code
                                }
                            } label: {
                                Text(verbatim: autonym(for: code))
                                    .font(Quiet.sans(14, .semibold))
                                    .foregroundStyle(on ? Quiet.deep : Quiet.deep.opacity(0.72))
                                    .padding(.horizontal, 16).frame(minHeight: 34)
                                    .background(on ? Quiet.card : Color.clear, in: Capsule())
                                    .shadow(color: on ? .black.opacity(0.08) : .clear, radius: 2, y: 1)
                            }
                        }
                    }
                    .padding(4)
                    .background(Quiet.deep.opacity(0.08), in: Capsule())
                }
                if heroSentence.hasVisibleText {
                    Text(verbatim: heroSentence)
                        .font(Tour.meaning(22))
                        .foregroundStyle(Quiet.deep)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 6)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 24)
            .frame(maxWidth: .infinity)
            .background(Quiet.mint, in: RoundedRectangle(cornerRadius: 28))
        } else {
            VStack(spacing: 14) {
                BubbleprintMark(seed: portrait.seed, details: 0)
                    .frame(width: 120, height: 120)
                    .accessibilityHidden(true)
                Text(portrait.pending.count >= 3
                     ? "Reading your writing with AI…"
                     : "Chat with someone or send a few texts to build your Bubbleprint.")
                    .font(Quiet.text)
                    .foregroundStyle(Quiet.deep)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20).padding(.vertical, 24)
            .frame(maxWidth: .infinity)
            .background(Quiet.mint, in: RoundedRectangle(cornerRadius: 28))
        }
    }

    private var conclusionList: some View {
        let fresh = Set(portrait.newTopics ?? [])
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("What it’s learned").font(Quiet.headline).foregroundStyle(Quiet.ink)
                Spacer()
                Text("Most you first").font(Quiet.caption).foregroundStyle(Quiet.muted)
            }.padding(.top, 6)

            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(visibleMoves) { item in
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 6) {
                            if fresh.contains(item.topic) {
                                let chipText = item.sourcePersona.flatMap { $0.hasVisibleText ? String(localized: "New · from your chat with \($0)") : nil }
                                    ?? String(localized: "New")
                                Text(verbatim: chipText)
                                    .font(Quiet.sans(12, .semibold)).foregroundStyle(Quiet.deep)
                                    .padding(.horizontal, 9).padding(.vertical, 3)
                                    .background(Quiet.mint, in: Capsule())
                            }
                            Text(verbatim: item.pattern)
                                .font(Quiet.sans(16, .semibold))
                                .foregroundStyle(Quiet.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)
                            if let quote = item.evidence, quote.hasVisibleText {
                                Text(verbatim: "“\(quote)”")
                                    .font(Tour.meaning(17))
                                    .foregroundStyle(Quiet.clay)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 16).padding(.vertical, 14)

                        Button { removeConclusion(item) } label: {
                            Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Quiet.muted).frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Remove")
                        .accessibilityValue(Text(verbatim: item.pattern))
                    }
                    .background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
                    .shadow(color: Quiet.divider, radius: 0, y: 1)
                }

                ForEach(Array(visibleVocabulary.enumerated()), id: \.offset) { _, word in
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Words that are yours: \(word.label)")
                                .font(Quiet.sans(16, .semibold))
                                .foregroundStyle(Quiet.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            if let use = word.use, use.hasVisibleText {
                                Text(verbatim: "“\(use)”")
                                    .font(Tour.meaning(17))
                                    .foregroundStyle(Quiet.clay)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 16).padding(.vertical, 14)

                        Button { removeVocabulary(word) } label: {
                            Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Quiet.muted).frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Remove")
                        .accessibilityValue(Text(verbatim: word.label))
                    }
                    .background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
                    .shadow(color: Quiet.divider, radius: 0, y: 1)
                }
            }
        }
    }
    #endif

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: pageTitle).companionTitle()
                        #if NEXTBUBBLE_HOSTED
                        if metaLine.hasVisibleText {
                            Text(verbatim: metaLine).font(Quiet.caption).foregroundStyle(Quiet.muted)
                        }
                        #else
                        if messageCount > 0 {
                            Text(messageCount == 1 ? String(localized: "From 1 message") : String(localized: "From \(messageCount) messages"))
                                .font(Quiet.caption).foregroundStyle(Quiet.muted)
                        }
                        #endif
                    }

                    #if NEXTBUBBLE_HOSTED
                    heroCard

                    NavigationLink(value: CompanionRoute.teach) {
                        Text(portrait.moves.isEmpty ? "Start with a chat" : "Refine with a chat")
                            .companionCapsule(height: 56)
                    }.accessibilityIdentifier("bubbleprint.teach")

                    if learning && !portrait.moves.isEmpty {
                        Button { activeSheet = .tryPrint } label: {
                            let linkTitle = displayName.hasVisibleText
                                ? String(localized: "Try it: text \(displayName)")
                                : String(localized: "Try it: text yourself")
                            Text(verbatim: linkTitle)
                                .font(Quiet.action).foregroundStyle(Quiet.teal)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.accessibilityIdentifier("bubbleprint.try")
                    }

                    if !visibleMoves.isEmpty || !visibleVocabulary.isEmpty {
                        conclusionList
                    }

                    if learning { PortraitRefresh(owner: owner, onFinish: reload) }
                    #else
                    NavigationLink(value: CompanionRoute.teach) {
                        Text("Start with a chat").companionCapsule(height: 56)
                    }.accessibilityIdentifier("bubbleprint.teach")

                    if !labels.isEmpty {
                        VStack(spacing: 8) {
                            ForEach(labels, id: \.self) { cue in
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(cue.title).font(Quiet.sans(16, .semibold))
                                        Text("“\(cue.illustration)”").font(Tour.meaning(16)).foregroundStyle(Quiet.clay)
                                    }
                                    Spacer()
                                    Button { forget(cue) } label: {
                                        Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(Quiet.muted).frame(width: 44, height: 44)
                                    }.accessibilityLabel("Remove")
                                }
                                .padding(.leading, 16).padding(.vertical, 12)
                                .background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
                                .shadow(color: Quiet.divider, radius: 0, y: 1)
                            }
                        }
                    }
                    #endif

                    let isLearningOn = typing.enabled || memory.enabled
                    Toggle(isOn: Binding(get: { isLearningOn }, set: setLearning)) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Keep learning as I type").font(Quiet.headline)
                            Text(learningDetail)
                                .font(Quiet.sans(13, relativeTo: .caption)).foregroundStyle(Quiet.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityIdentifier("style.learning")
                    .disabled(owner == nil)
                    .tint(Quiet.teal)
                    .padding(.horizontal, 18).padding(.vertical, 14)
                    .frame(minHeight: 64)
                    .background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
                    .shadow(color: Quiet.divider, radius: 0, y: 1)
                    .padding(.top, 4)

                    if messageCount > 0 || hasExamples || memory.hasPracticePreference || typing.portrait != nil {
                        Button("Forget my Bubbleprint") { forget(nil) }
                            .font(Quiet.sans(15, .semibold)).foregroundStyle(Quiet.danger)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    if let message { Text(message).font(Quiet.text).foregroundStyle(Quiet.danger) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 30)
            }
        }
        .frame(maxWidth: 570).frame(maxWidth: .infinity)
        .foregroundStyle(Quiet.ink)
        .background(Quiet.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .buttonStyle(.plain)
        #if NEXTBUBBLE_HOSTED
        .sheet(item: $activeSheet, onDismiss: reload) { sheet in
            if let owner {
                switch sheet {
                case .tryPrint:
                    PrintTry(owner: owner, seed: portrait.seed, details: portrait.markDetails)
                case .sharePrint:
                    PrintShare(portrait: typing.portrait, fallbackLabels: labels, owner: owner)
                }
            }
        }
        #endif
        .safeAreaInset(edge: .bottom) {
            if let undo { CompanionUndo(text: undo.title) { restore(undo) } }
        }
        .task(id: undo?.id) {
            guard undo != nil else { return }
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            undo = nil
        }
        .onAppear { reload() }
        #if NEXTBUBBLE_HOSTED
        .onChange(of: owner) {
            activeSheet = nil
        }
        #endif
        .onDisappear {
            #if NEXTBUBBLE_HOSTED
            if portrait.newTopics?.isEmpty == false {
                updatePortrait { $0.newTopics = [] }
            }
            #endif
            updates.refresh(labels, for: owner, acknowledge: true)
            undo = nil
        }
        .onChange(of: phase) { _, value in
            if value == .active { reload() } else { undo = nil }
        }
    }

    #if NEXTBUBBLE_HOSTED
    private func removeConclusion(_ item: VoicePortrait.Move) {
        guard let owner else { return }
        undo = nil
        do {
            let oldTyping = try owner.withCurrent { try TypingStyle.load() }
            let oldEdits = try owner.withCurrent { try EditMemory.load() }
            let backup = Undo(title: String(localized: "Removed. It won’t be used again."),
                              typing: oldTyping, edits: oldEdits, examples: nil)
            try TypingStyle.update(owner: owner) { current in
                guard var currentPortrait = current.portrait else { return }
                currentPortrait.change(item.topic, to: nil)
                current.portrait = currentPortrait
            }
            undo = backup
            message = nil
        } catch { message = error.localizedDescription }
        reload()
    }

    private func removeVocabulary(_ word: VoicePortrait.Word) {
        guard let owner else { return }
        undo = nil
        do {
            let oldTyping = try owner.withCurrent { try TypingStyle.load() }
            let oldEdits = try owner.withCurrent { try EditMemory.load() }
            let backup = Undo(title: String(localized: "Removed. It won’t be used again."),
                              typing: oldTyping, edits: oldEdits, examples: nil)
            try TypingStyle.update(owner: owner) { current in
                guard var currentPortrait = current.portrait else { return }
                currentPortrait.removeWord(word, negative: false)
                current.portrait = currentPortrait
            }
            undo = backup
            message = nil
        } catch { message = error.localizedDescription }
        reload()
    }

    private func updatePortrait(_ change: (inout VoicePortrait) -> Void) {
        guard let owner else { return }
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

    private func reload() {
        do {
            let context = try Vault.captureContext()
            try context.withCurrent {
                let prefs = try Vault.load()
                typing = try TypingStyle.load()
                memory = try EditMemory.load()
                hasExamples = !prefs.myTexts.isEmpty
                displayName = prefs.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                owner = context
            }
        } catch {
            owner = nil
            typing = TypingStyle()
            memory = EditMemory()
            hasExamples = false
            displayName = ""
            undo = nil
            message = error.localizedDescription
        }
    }

    private func setLearning(_ on: Bool) {
        guard let owner else { return }
        undo = nil
        do {
            try ActivityLearning.set(on, for: owner)
            #if NEXTBUBBLE_HOSTED
            if on && owner.hasLogin && owner.consent {
                do { try PortraitLearning.enable(owner) }
                catch {
                    try ActivityLearning.set(false, for: owner)
                    throw error
                }
            }
            #endif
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
                let backup = Undo(title: cue != nil
                                  ? String(localized: "Removed. It won’t be used again.")
                                  : String(localized: "Your Bubbleprint is empty."),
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
                #if NEXTBUBBLE_HOSTED
                if cue == nil, owner.hasLogin {
                    try BubbleprintLinks.requestRevocation(owner)
                    Task { try? await BubbleprintLinks.retryRevocation(owner) }
                }
                #endif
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

#if NEXTBUBBLE_HOSTED
private extension UTType {
    static let bubbleprint = UTType(exportedAs: "com.jkalash.nextbubble.bubbleprint", conformingTo: .json)
}

private struct PrintDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.bubbleprint]
    let data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct PrintTry: View {
    let owner: Vault.CaptureContext
    var seed: String = "preview"
    var details: Int = 0
    var preview: VoicePortrait? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var displayName = ""
    @State private var askingName = false
    @State private var nameDraft = ""
    @State private var draft = ""
    @State private var messages: [ChatBubble] = []
    @State private var pending: UUID?
    @State private var errorText: String?
    @FocusState private var focus: Bool

    private struct ChatBubble: Identifiable {
        let id = UUID()
        let isTwin: Bool
        let text: String
    }

    private var twinName: String {
        if let previewName = preview?.sharedName?.trimmingCharacters(in: .whitespacesAndNewlines), !previewName.isEmpty {
            return previewName
        }
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "You") : trimmed
    }

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Quiet.ink).frame(width: 40, height: 40)
                }.accessibilityLabel("Close")
                BubbleprintMark(seed: preview?.seed ?? seed, details: preview?.markDetails ?? details)
                    .frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: twinName).font(Tour.heading(17))
                    Text(preview != nil ? "Preview · learns nothing here" : "Your Bubbleprint · learns nothing here")
                        .font(Quiet.caption).foregroundStyle(Quiet.muted).lineLimit(1)
                }
                Spacer(minLength: 4)
                if displayName.isEmpty && preview == nil {
                    Button("Add name") {
                        nameDraft = ""
                        askingName.toggle()
                    }
                    .font(Quiet.sans(13.5, .semibold))
                    .foregroundStyle(Quiet.deep)
                    .padding(.horizontal, 12).frame(minHeight: 34)
                    .background(Quiet.mint, in: Capsule())
                    .accessibilityIdentifier("twin.addName")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)

            if askingName {
                HStack(spacing: 8) {
                    TextField("First name", text: $nameDraft)
                        .font(Quiet.sans(15))
                        .submitLabel(.done).onSubmit { saveName(nameDraft) }
                        .padding(.horizontal, 14).frame(minHeight: 40)
                        .background(Quiet.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(Quiet.divider, lineWidth: 1))
                    Button("Save") { saveName(nameDraft) }
                        .font(Quiet.sans(14, .semibold)).foregroundStyle(Quiet.onTeal)
                        .padding(.horizontal, 16).frame(minHeight: 40)
                        .background(Quiet.teal, in: Capsule())
                        .disabled(!nameDraft.hasVisibleText)
                        .opacity(nameDraft.hasVisibleText ? 1 : 0.45)
                }
                .padding(.horizontal, 16).padding(.bottom, 10)
            }
        }
        .background(Quiet.paper)
    }

    private func bubbleRow(_ item: ChatBubble) -> some View {
        let alignment: Alignment = item.isTwin ? .trailing : .leading
        return Text(verbatim: item.text)
            .font(Quiet.sans(16)).lineSpacing(2)
            .foregroundStyle(item.isTwin ? Quiet.onTeal : Quiet.ink)
            .padding(.vertical, 9).padding(.horizontal, 13)
            .background(item.isTwin ? Quiet.teal : Quiet.bubble,
                        in: UnevenRoundedRectangle(
                            topLeadingRadius: 18,
                            bottomLeadingRadius: item.isTwin ? 18 : 5,
                            bottomTrailingRadius: item.isTwin ? 5 : 18,
                            topTrailingRadius: 18))
            .frame(maxWidth: 290, alignment: alignment)
            .frame(maxWidth: .infinity, alignment: alignment)
            .accessibilityIdentifier(item.isTwin ? "bubbleprint.result" : "bubbleprint.sent")
            .id(item.id)
    }

    private var chatTranscript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 10) {
                    if messages.isEmpty {
                        VStack(spacing: 8) {
                            Text("Text \(twinName) like a friend would.")
                                .font(Quiet.sans(17, .semibold)).foregroundStyle(Quiet.ink)
                            Text("Ask a favour, make a plan, or say something awkward. It answers in whatever language you write.")
                                .font(Quiet.text).foregroundStyle(Quiet.muted)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.top, 56).padding(.horizontal, 28)
                    }
                    ForEach(messages) { item in bubbleRow(item) }
                    if pending != nil {
                        HStack {
                            Spacer()
                            ProgressView().padding(.vertical, 8).padding(.horizontal, 14)
                                .background(Quiet.bubble, in: Capsule())
                        }.id("typing")
                    }
                    if let errorText {
                        Text(errorText).font(Quiet.caption).foregroundStyle(Quiet.danger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.padding(16)
            }
            .background(Quiet.chat)
            .onChange(of: messages.count) { _, _ in
                if let last = messages.last?.id { proxy.scrollTo(last, anchor: .bottom) }
            }
            .onChange(of: pending) { _, value in
                if value != nil { proxy.scrollTo("typing", anchor: .bottom) }
            }
        }
    }

    private var chatComposer: some View {
        HStack(spacing: 8) {
            TextField("Text \(twinName)", text: $draft)
                .font(Quiet.sans(16)).focused($focus)
                .submitLabel(.send).onSubmit { send(draft) }
                .padding(.horizontal, 16).frame(minHeight: 44)
                .background(Quiet.card, in: Capsule())
                .overlay(Capsule().strokeBorder(Quiet.divider, lineWidth: 1))
                // Name the field itself, not the marker view behind it.
                .accessibilityIdentifier("bubbleprint.input")
                .background(SetupKeyboardAccess())
            Button { send(draft) } label: {
                Image(systemName: "arrow.up").font(.system(size: 16, weight: .semibold))
                    .frame(width: 44, height: 44).foregroundStyle(Quiet.onTeal)
                    .background(draft.hasVisibleText && pending == nil ? Quiet.teal : Quiet.line, in: Circle())
            }
            .disabled(!draft.hasVisibleText || pending != nil)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 14)
        .background(Quiet.paper)
        .overlay(alignment: .top) { Quiet.divider.frame(height: 1) }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Quiet.divider.frame(height: 1)
            chatTranscript
            chatComposer
        }
        .background(Quiet.paper.ignoresSafeArea())
        .foregroundStyle(Quiet.ink)
        .buttonStyle(.plain)
        .onAppear { loadName() }
        .task(id: pending) {
            guard let id = pending else { return }
            defer { if pending == id { pending = nil } }
            errorText = nil
            do {
                let preferences = try owner.withCurrent { try Vault.load() }
                let revision = try owner.withCurrent { try TypingStyle.load().portrait?.revision }
                guard owner.consent, owner.hasLogin, preview != nil || revision != nil else {
                    throw TranslateIssue(LiveService.signIn)
                }
                var thread = ChatThread()
                for item in messages {
                    thread.add(item.isTwin ? .me : .them, item.text, language: nil)
                }
                let latest = messages.last?.text
                let detectedLang = latest.flatMap { LanguageDetector.confidentLanguage(in: $0) } ?? preferences.primary
                var client = AIClient(settings: preferences)
                client.writingDraft = true
                client.tryBubbleprint = true
                client.previewBubbleprint = preview
                let coaching = try await client.coaching(for: thread, language: detectedLang, latest: latest,
                                                         thinkFirst: false, guidance: false)
                try Task.checkCancellation()
                guard pending == id, revision == (try owner.withCurrent { try TypingStyle.load().portrait?.revision }) else { return }
                if let first = coaching.replies.first {
                    messages.append(ChatBubble(isTwin: true, text: first.reply))
                } else if coaching.read.hasVisibleText {
                    messages.append(ChatBubble(isTwin: true, text: coaching.read))
                }
            } catch is CancellationError {} catch {
                if pending == id && !Task.isCancelled { errorText = error.localizedDescription }
            }
        }
    }

    private func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasVisibleText, pending == nil else { return }
        draft = ""
        focus = false
        messages.append(ChatBubble(isTwin: false, text: trimmed))
        pending = UUID()
    }

    private func loadName() {
        displayName = (try? owner.withCurrent { try Vault.load().displayName }) ?? ""
    }

    private func saveName(_ value: String) {
        let clean = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !clean.isEmpty else { return }
        displayName = clean
        askingName = false
        try? owner.withCurrent {
            var prefs = try Vault.load()
            prefs.displayName = clean
            try Vault.save(prefs)
        }
    }
}

private struct PrintShareCard: View {
    let seed: String
    let details: Int
    let title: String
    let sentence: String
    let quotes: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                BubbleprintMark(seed: seed, details: details, animated: false)
                    .frame(width: 84, height: 84)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: "NEXTBUBBLE")
                        .font(Quiet.sans(12, .bold)).tracking(0.8)
                        .foregroundStyle(Quiet.teal)
                    Text(verbatim: title)
                        .font(Quiet.sans(20, .semibold)).tracking(-0.3)
                        .foregroundStyle(Quiet.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if sentence.hasVisibleText {
                Text(verbatim: sentence)
                    .font(Tour.meaning(19))
                    .foregroundStyle(Quiet.deep)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .trailing, spacing: 7) {
                ForEach(quotes.indices, id: \.self) { i in
                    if quotes[i].hasVisibleText {
                        Text(verbatim: quotes[i])
                            .font(Quiet.sans(14))
                            .foregroundStyle(Quiet.onTeal)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Quiet.teal,
                                        in: UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16,
                                                                   bottomTrailingRadius: 5, topTrailingRadius: 16))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Quiet.card, in: RoundedRectangle(cornerRadius: 26))
        .shadow(color: .black.opacity(0.08), radius: 14, y: 6)
    }
}

/// Vertical 9:16 editorial poster (rendered at 3x -> 1080x1920) for Instagram Stories & WhatsApp Status.
private struct StoryShareCard: View {
    let seed: String
    let details: Int
    let title: String
    let sentence: String
    let quotes: [String]

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.965, green: 0.949, blue: 0.918), Color(red: 0.886, green: 0.941, blue: 0.918)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            VStack(spacing: 0) {
                HStack(spacing: 7) {
                    Circle().fill(Quiet.teal).frame(width: 8, height: 8)
                    Text(verbatim: "NEXTBUBBLE")
                        .font(Quiet.sans(11, .bold)).tracking(1.6)
                        .foregroundStyle(Quiet.deep)
                }
                .padding(.top, 42)

                Spacer(minLength: 16)

                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Spacer()
                        BubbleprintMark(seed: seed, details: details, animated: false)
                            .frame(width: 136, height: 136)
                        Spacer()
                    }

                    VStack(alignment: .center, spacing: 6) {
                        Text(verbatim: title)
                            .font(Quiet.sans(22, .bold)).tracking(-0.4)
                            .foregroundStyle(Quiet.ink)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        if sentence.hasVisibleText {
                            Text(verbatim: sentence)
                                .font(Tour.meaning(19))
                                .foregroundStyle(Quiet.deep)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity)

                    if !quotes.isEmpty {
                        VStack(alignment: .trailing, spacing: 8) {
                            ForEach(quotes.indices, id: \.self) { i in
                                if quotes[i].hasVisibleText {
                                    Text(verbatim: quotes[i])
                                        .font(Quiet.sans(14))
                                        .foregroundStyle(Quiet.onTeal)
                                        .padding(.horizontal, 13).padding(.vertical, 8)
                                        .background(Quiet.teal,
                                                    in: UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16,
                                                                               bottomTrailingRadius: 5, topTrailingRadius: 16))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.top, 4)
                    }
                }
                .padding(24)
                .background(Quiet.card, in: RoundedRectangle(cornerRadius: 28))
                .shadow(color: .black.opacity(0.08), radius: 20, y: 10)
                .padding(.horizontal, 22)

                Spacer(minLength: 16)

                VStack(spacing: 3) {
                    Text("Find out how you text")
                        .font(Quiet.sans(13, .semibold)).foregroundStyle(Quiet.deep)
                    Text(verbatim: "nextbubble.app")
                        .font(Quiet.sans(12, .medium)).foregroundStyle(Quiet.muted)
                }
                .padding(.bottom, 40)
            }
        }
        .frame(width: 360, height: 640)
    }
}

private struct PrintShare: View {
    let portrait: VoicePortrait?
    let owner: Vault.CaptureContext
    let ownerName: String?
    let seed: String
    let details: Int
    let title: String
    let sentence: String
    let quotes: [String]

    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var shared: (BubbleprintLinks.Link, URL)?
    @State private var storyImage: UIImage?
    @State private var linkUnavailable = false
    @State private var statusMessage: String?
    @State private var errorText: String?

    init(portrait: VoicePortrait?, fallbackLabels: [WritingCue] = [], owner: Vault.CaptureContext) {
        self.portrait = portrait
        self.owner = owner
        self.seed = portrait?.seed ?? "preview"
        self.details = portrait?.markDetails ?? 0
        let name = ((try? owner.withCurrent { try Vault.load().displayName }) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.ownerName = name.hasVisibleText ? name : nil
        self.title = name.hasVisibleText
            ? String(localized: "\(name)’s Bubbleprint")
            : String(localized: "My Bubbleprint")
        if let portrait, !portrait.moves.isEmpty {
            self.sentence = portrait.signature ?? portrait.moves.first?.pattern ?? ""
            let realQuotes = portrait.moves.compactMap(\.evidence).filter(\.hasVisibleText)
            self.quotes = Array((realQuotes.isEmpty ? portrait.moves.map(\.pattern) : realQuotes).prefix(3))
        } else {
            self.sentence = fallbackLabels.prefix(4).map(\.title).joined(separator: " · ")
            self.quotes = Array(fallbackLabels.prefix(3).map(\.illustration))
        }
    }

    private var canCreateLink: Bool {
        owner.hasLogin && portrait?.moves.isEmpty == false && !linkUnavailable
    }

    private var cardView: PrintShareCard {
        PrintShareCard(seed: seed, details: details,
                       title: title, sentence: sentence, quotes: quotes)
    }

    private var storyView: StoryShareCard {
        StoryShareCard(seed: seed, details: details,
                       title: title, sentence: sentence, quotes: quotes)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Capsule().fill(Quiet.line).frame(width: 40, height: 5).padding(.top, 10)
                cardView
                Text(shared != nil
                     ? "Your link is live. Friends can view this card or try texting your Bubbleprint — never your messages."
                     : (canCreateLink
                        ? "Send a link so friends can see this card and try texting your Bubbleprint. Never your messages."
                        : "Share this card to Stories or chat. Only what’s on the card is shared, never your messages."))
                    .font(Quiet.sans(14)).foregroundStyle(Quiet.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                if let (record, url) = shared {
                    HStack(spacing: 10) {
                        ShareLink(item: url, message: Text("This is how I text 😅 What does yours say?")) {
                            HStack(spacing: 6) {
                                Image(systemName: "link").font(.system(size: 15, weight: .semibold))
                                Text("Share link")
                            }.companionCapsule(height: 52)
                        }
                        Button {
                            UIPasteboard.general.url = url
                            statusMessage = String(localized: "Link copied — paste it in a chat or Story sticker.")
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "doc.on.doc").font(.system(size: 14, weight: .semibold))
                                Text("Copy link")
                            }
                            .font(Quiet.sans(15, .semibold))
                            .foregroundStyle(Quiet.ink)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Quiet.card, in: Capsule())
                            .shadow(color: Quiet.divider, radius: 0, y: 1)
                        }
                    }
                    if let storyImage {
                        let img = Image(uiImage: storyImage)
                        ShareLink(item: img, preview: SharePreview(title, image: img)) {
                            HStack(spacing: 8) {
                                Image(systemName: "sparkles.rectangle.stack").font(.system(size: 15, weight: .semibold))
                                Text("Share for Stories")
                            }
                            .font(Quiet.sans(15, .semibold))
                            .foregroundStyle(Quiet.deep)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Quiet.mint, in: Capsule())
                        }
                    }
                    Button {
                        Task { await stopSharing(record.id) }
                    } label: {
                        Text("Stop sharing")
                            .font(Quiet.sans(14, .semibold))
                            .foregroundStyle(Quiet.danger)
                            .padding(.top, 4)
                    }.disabled(busy)
                } else if canCreateLink {
                    Button {
                        Task { await createAndShare() }
                    } label: {
                        HStack(spacing: 8) {
                            if busy { ProgressView().tint(Quiet.paper) }
                            else { Image(systemName: "square.and.arrow.up").font(.system(size: 16, weight: .semibold)) }
                            Text("Share link")
                        }.companionCapsule(height: 54)
                    }
                    .disabled(busy)
                    if let storyImage {
                        let img = Image(uiImage: storyImage)
                        ShareLink(item: img, preview: SharePreview(title, image: img)) {
                            HStack(spacing: 8) {
                                Image(systemName: "sparkles.rectangle.stack").font(.system(size: 15, weight: .semibold))
                                Text("Share for Stories")
                            }
                            .font(Quiet.sans(15, .semibold))
                            .foregroundStyle(Quiet.deep)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Quiet.mint, in: Capsule())
                        }
                    }
                } else if let storyImage {
                    let img = Image(uiImage: storyImage)
                    ShareLink(item: img, preview: SharePreview(title, image: img)) {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles.rectangle.stack").font(.system(size: 16, weight: .semibold))
                            Text("Share for Stories")
                        }.companionCapsule(height: 54)
                    }
                }

                if let statusMessage {
                    Text(statusMessage).font(Quiet.caption).foregroundStyle(Quiet.deep)
                        .multilineTextAlignment(.center)
                }
                if let errorText {
                    Text(errorText).font(Quiet.caption).foregroundStyle(Quiet.muted)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 28)
            .frame(maxWidth: 520).frame(maxWidth: .infinity)
        }
        .background(Quiet.paper.ignoresSafeArea())
        .foregroundStyle(Quiet.ink)
        .buttonStyle(.plain)
        .presentationDetents([.large])
        .task {
            let renderer = ImageRenderer(content: storyView
                .environment(\.dynamicTypeSize, .large).environment(\.colorScheme, .light))
            renderer.scale = 3
            storyImage = renderer.uiImage
        }
    }

    private func createAndShare() async {
        guard let portrait else { linkUnavailable = true; return }
        busy = true
        defer { busy = false }
        errorText = nil
        statusMessage = nil
        do {
            let data = try portrait.exportData(
                including: Set(portrait.moves.compactMap { $0.evidence != nil ? $0.topic : nil }),
                name: ownerName
            )
            let result = try await BubbleprintLinks.create(data, days: 30, owner: owner)
            shared = result
            presentSystemShare(url: result.1)
        } catch BubbleprintEnvelope.Failure.tooLarge {
            linkUnavailable = true
            errorText = String(localized: "Share the Story card below instead.")
        } catch {
            linkUnavailable = true
            errorText = String(localized: "Encrypted links aren’t available right now. You can share the Story card below instead.")
        }
    }

    private func stopSharing(_ id: String) async {
        busy = true
        defer { busy = false }
        do {
            try await BubbleprintLinks.revoke(id, owner: owner)
            shared = nil
            errorText = nil
            statusMessage = String(localized: "Stopped. The link no longer opens.")
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func presentSystemShare(url: URL) {
        presentSystemShare(items: [String(localized: "This is how I text 😅 What does yours say?"), url])
    }

    private func presentSystemShare(items: [Any]) {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let root = scene.keyWindow?.rootViewController else { return }
        var top = root
        while let presented = top.presentedViewController { top = presented }
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        top.present(activity, animated: true)
    }
}

/// Universal Link viewer for `https://nextbubble.app/p/<id>#<key>`.
struct SharedBubbleprintSheet: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var portrait: VoicePortrait?
    @State private var errorText: String?
    @State private var loading = true
    @State private var tryPreview = false

    private var owner: Vault.CaptureContext? { try? Vault.captureContext() }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if loading {
                        ProgressView().padding(.top, 60)
                        Text("Opening Bubbleprint…").font(Quiet.text).foregroundStyle(Quiet.muted)
                    } else if let portrait {
                        let quotes = portrait.moves.compactMap(\.evidence).filter(\.hasVisibleText)
                        let cardTitle = portrait.sharedName.map { String(localized: "\($0)’s Bubbleprint") }
                            ?? String(localized: "Shared Bubbleprint")
                        let tryLabel = portrait.sharedName.map { String(localized: "Try texting as \($0)") }
                            ?? String(localized: "Try this Bubbleprint")
                        PrintShareCard(
                            seed: portrait.seed,
                            details: portrait.markDetails,
                            title: cardTitle,
                            sentence: portrait.signature ?? portrait.moves.first?.pattern ?? "",
                            quotes: Array((quotes.isEmpty ? portrait.moves.map(\.pattern) : quotes).prefix(3))
                        )
                        if let owner, owner.hasLogin && owner.consent {
                            Button { tryPreview = true } label: {
                                Text(tryLabel).companionCapsule(height: 54)
                            }
                            .sheet(isPresented: $tryPreview) {
                                PrintTry(owner: owner, seed: portrait.seed, details: portrait.markDetails, preview: portrait)
                            }
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            Text("What it’s learned").font(Quiet.headline)
                            ForEach(portrait.moves) { move in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: move.pattern).font(Quiet.sans(15.5, .semibold))
                                    if let quote = move.evidence, quote.hasVisibleText {
                                        Text(verbatim: "“\(quote)”").font(Tour.meaning(16)).foregroundStyle(Quiet.clay)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(Quiet.card, in: RoundedRectangle(cornerRadius: 18))
                                .shadow(color: Quiet.divider, radius: 0, y: 1)
                            }
                        }
                        Text("Read only. Nothing was added to your keyboard.")
                            .font(Quiet.caption).foregroundStyle(Quiet.muted)
                    } else {
                        Text(errorText ?? String(localized: "This link has expired or couldn’t be opened."))
                            .font(Quiet.text).foregroundStyle(Quiet.muted)
                            .multilineTextAlignment(.center)
                            .padding(.top, 48)
                    }
                }
                .padding(20).frame(maxWidth: 520).frame(maxWidth: .infinity)
            }
            .background(Quiet.paper.ignoresSafeArea())
            .foregroundStyle(Quiet.ink)
            .buttonStyle(.plain)
            .navigationTitle("Shared Bubbleprint")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(Quiet.teal)
        .task(id: url) {
            loading = true
            errorText = nil
            do {
                portrait = try await BubbleprintLinks.read(url.absoluteString)
            } catch {
                errorText = String(localized: "This link has expired or couldn’t be opened.")
            }
            loading = false
        }
    }
}

/// Move to a new iPhone: Private backup & restore, moved from My Bubbleprint into Account.
struct BubbleprintBackupSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var owner: Vault.CaptureContext?
    @State private var portrait: VoicePortrait?
    @State private var includeQuotes = true
    @State private var signed = false
    @State private var recovery = BubbleprintRecovery.newCode()
    @State private var savedCode = false
    @State private var exporting = false
    @State private var document: PrintDocument?
    @State private var importing = false
    @State private var backup: VoicePortrait?
    @State private var signedFile: Data?
    @State private var restoreCode = ""
    @State private var ownBackup = false
    @State private var statusText: String?
    @State private var errorText: String?

    private var verified: Bool {
        guard let signedFile, let owner,
              let account = try? owner.withCurrent({ LiveSession.current()?.account.accountID }) else { return false }
        return BubbleprintRecovery.verifies(signedFile, code: restoreCode, account: account)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Back up your Bubbleprint").font(Quiet.headline)
                        if let portrait, !portrait.moves.isEmpty {
                            if portrait.moves.contains(where: { $0.evidence != nil }) {
                                Toggle("Include original quotes", isOn: $includeQuotes).tint(Quiet.teal)
                            }
                            Text("Anyone with the file can read it. Save it somewhere private.")
                                .font(Quiet.caption).foregroundStyle(Quiet.muted)
                            if owner?.hasLogin == true {
                                Toggle("Allow restore to my account", isOn: $signed).tint(Quiet.teal)
                                if signed {
                                    Text("Save the recovery code separately. You’ll need it to restore this file.")
                                        .font(Quiet.caption).foregroundStyle(Quiet.muted)
                                    Text(verbatim: recovery).font(.system(.footnote, design: .monospaced))
                                        .textSelection(.enabled).privacySensitive()
                                    Toggle("I saved the code", isOn: $savedCode).tint(Quiet.teal)
                                }
                            }
                            Button { exportBackup(portrait) } label: {
                                Text("Export my Bubbleprint").companionCapsule()
                            }
                            .disabled(signed && !savedCode)
                            .opacity(signed && !savedCode ? 0.45 : 1)
                        } else {
                            Text("No Bubbleprint saved on this iPhone yet.").font(Quiet.text).foregroundStyle(Quiet.muted)
                        }
                    }
                    .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Quiet.card, in: RoundedRectangle(cornerRadius: 22))

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Restore from a backup").font(Quiet.headline)
                        Text("Open a backup file you saved earlier.")
                            .font(Quiet.caption).foregroundStyle(Quiet.muted)
                        Button { importing = true } label: {
                            Text("Choose backup file").font(Quiet.action).foregroundStyle(Quiet.deep)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(Quiet.mint, in: Capsule())
                        }.disabled(owner == nil)

                        if let backup {
                            Divider()
                            if let sig = backup.signature {
                                Text(verbatim: sig).font(Tour.meaning(18)).foregroundStyle(Quiet.deep)
                            }
                            if signedFile != nil {
                                SecureField("Recovery code", text: $restoreCode)
                                    .textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
                                    .padding(14).background(Quiet.paper, in: RoundedRectangle(cornerRadius: 14))
                                if verified {
                                    Toggle("This is my own backup", isOn: $ownBackup).tint(Quiet.teal)
                                    if ownBackup {
                                        Button { restoreBackup() } label: { Text("Restore").companionCapsule() }
                                    }
                                }
                            } else {
                                Text("This file is view-only and wasn’t signed for restore.").font(Quiet.caption).foregroundStyle(Quiet.muted)
                            }
                        }
                    }
                    .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Quiet.card, in: RoundedRectangle(cornerRadius: 22))

                    if let statusText { Text(statusText).font(Quiet.text).foregroundStyle(Quiet.deep) }
                    if let errorText { Text(errorText).font(Quiet.text).foregroundStyle(Quiet.danger) }
                }
                .padding(20).frame(maxWidth: 520).frame(maxWidth: .infinity)
            }
            .foregroundStyle(Quiet.ink).background(Quiet.paper.ignoresSafeArea())
            .buttonStyle(.plain)
            .navigationTitle("Move to a new iPhone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(Quiet.teal)
        .onAppear { reload() }
        .fileExporter(isPresented: $exporting, document: document, contentType: .bubbleprint,
                      defaultFilename: "My Bubbleprint") { outcome in
            document = nil
            recovery = BubbleprintRecovery.newCode()
            savedCode = false
            if case .failure(let issue) = outcome { errorText = issue.localizedDescription }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.bubbleprint, .json]) { result in
            guard case .success(let url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                guard let owner, owner == (try Vault.captureContext()) else { throw TranslateIssue(LiveService.signIn) }
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                let maxBytes = 8 * 1024 * 1024
                guard let bytes = try handle.read(upToCount: maxBytes + 1), bytes.count <= maxBytes else {
                    throw TranslateIssue("Couldn’t open this Bubbleprint.")
                }
                let record = BubbleprintRecovery.split(bytes)
                signedFile = (record.proof == nil || !owner.hasLogin) ? nil : bytes
                restoreCode = ""
                ownBackup = false
                backup = try VoicePortrait.importData(record.document)
                errorText = nil
                statusText = nil
            } catch { errorText = String(localized: "Couldn’t open this Bubbleprint.") }
        }
    }

    private func reload() {
        owner = try? Vault.captureContext()
        portrait = try? owner?.withCurrent { try TypingStyle.load().portrait }
    }

    private func exportBackup(_ portrait: VoicePortrait) {
        guard let owner else { return }
        do {
            let selectedQuotes = includeQuotes ? Set(portrait.moves.compactMap { $0.evidence != nil ? $0.topic : nil }) : []
            let data = try portrait.exportData(including: selectedQuotes)
            guard data.count <= BubbleprintEnvelope.maxPlain else { throw BubbleprintEnvelope.Failure.tooLarge }
            if signed {
                guard savedCode, let account = try owner.withCurrent({ LiveSession.current()?.account.accountID })
                else { throw TranslateIssue(LiveService.signIn) }
                document = try PrintDocument(BubbleprintRecovery.sign(data, code: recovery, account: account))
            } else {
                document = PrintDocument(data)
            }
            errorText = nil
            exporting = true
        } catch { errorText = error.localizedDescription }
    }

    private func restoreBackup() {
        guard ownBackup, verified, let owner, let signedFile,
              let original = try? VoicePortrait.importData(BubbleprintRecovery.split(signedFile).document) else { return }
        var restored = original
        restored.pending = []
        restored.enabled = false
        restored.revision = UUID()
        do {
            try TypingStyle.update(owner: owner) { style in
                restored.enabled = style.enabled && owner.consent
                style.portrait = restored
            }
            backup = nil
            self.signedFile = nil
            restoreCode = ""
            ownBackup = false
            errorText = nil
            statusText = String(localized: "Your Bubbleprint was restored.")
            reload()
        } catch { errorText = error.localizedDescription }
    }
}
#endif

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
            Button("Undo", action: action).font(Quiet.action)
                .foregroundStyle(Tour.color(0x5FC3A8)).frame(minHeight: 44)
        }.padding(.horizontal, 18).padding(.vertical, 4)
            .foregroundStyle(Quiet.paper).background(Quiet.ink, in: RoundedRectangle(cornerRadius: 18))
            .padding(16)
    }
}

#if NEXTBUBBLE_HOSTED
/// Both surfaces re-read the current profile when a review completes. A
/// failed request leaves the previous result visible and can be retried.
struct PortraitRefresh: View {
    let owner: Vault.CaptureContext?
    let onFinish: () -> Void
    @Environment(\.scenePhase) private var phase
    @State private var failure = false
    @State private var retry = 0
    @State private var attempted = 0

    private struct Key: Equatable {
        let owner: Vault.CaptureContext?
        let phase: ScenePhase
        let retry: Int
    }

    var body: some View {
        VStack(spacing: 0) {
            if failure {
                Text("Couldn’t update your Bubbleprint.").font(Quiet.caption).foregroundStyle(Quiet.muted)
                Button("Try again") { retry += 1 }
                    .font(Quiet.action).foregroundStyle(Quiet.deep).frame(minHeight: 44)
                    .accessibilityIdentifier("bubbleprint.retry")
            }
        }
        .task(id: Key(owner: owner, phase: phase, retry: retry)) {
            failure = false
            guard phase == .active, let owner, owner.hasLogin else { return }
            let manual = attempted != retry
            attempted = retry
            do { try await PortraitLearning.refresh(for: owner, retry: manual) }
            catch is CancellationError { return }
            catch { if !Task.isCancelled { failure = true } }
            guard !Task.isCancelled, owner == (try? Vault.captureContext()) else { return }
            onFinish()
        }
    }
}

@MainActor enum PortraitLearning {
    private static var running = false
    private static var cooldown: (grant: UUID, revision: UUID, until: Date)?

    static func enable(_ owner: Vault.CaptureContext, practice: [String] = []) throws {
        guard owner.hasLogin && owner.consent else { throw TranslateIssue(LiveService.signIn) }
        try TypingStyle.update(owner: owner) { style in
            if !style.enabled { style.setEnabled(true) }
            var portrait = style.portrait ?? VoicePortrait()
            portrait.enabled = true
            portrait.revision = UUID()
            for line in practice { portrait.collect(line, practice: true) }
            style.portrait = portrait
        }
    }

    static func refresh(for expected: Vault.CaptureContext? = nil, rebuilding: Bool = false,
                        retry: Bool = false) async throws {
        guard let owner = try? Vault.captureContext(), owner.hasLogin,
              expected == nil || owner == expected else { return }
        try? await BubbleprintLinks.retryRevocation(owner)
        // Navigation can briefly overlap the Home and detail tasks.
        while running { try await Task.sleep(for: .milliseconds(100)) }
        try Task.checkCancellation()
        guard owner.consent else { return }
        let style = try owner.withCurrent { try TypingStyle.load() }
        guard let grant = style.permission, let original = style.portrait, original.enabled else { return }
        let snapshot = original.liveStudySnapshot(rebuilding: rebuilding)
        guard !snapshot.pending.isEmpty else { return }
        let settings = try owner.withCurrent { try Vault.load() }
        guard let (lines, input) = snapshot.liveStudy(language: settings.primary.rawValue) else { return }
        if !retry, !rebuilding, let cooldown, cooldown.grant == grant,
           cooldown.revision == original.revision, cooldown.until > Date() {
            throw TranslateIssue("Couldn’t update your Bubbleprint.")
        }
        running = true
        defer { running = false }
        let client = AIClient(settings: settings)
        let proof = try await client.renewedAccess()
        let request = try owner.withCurrent {
            let current = try TypingStyle.load()
            guard current.permission == grant, current.portrait == original else { throw CancellationError() }
            return try client.approvedRequest(input, proof: proof)
        }
        try Task.checkCancellation()
        cooldown = (grant, original.revision, Date().addingTimeInterval(600))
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
            guard latest.portrait == original else { return }
            var result = snapshot
            result.merge(report, lines: lines)
            if !rebuilding || result.moves.contains(where: { !$0.protected }) { latest.portrait = result }
        }
        cooldown = nil
    }
}
#endif
