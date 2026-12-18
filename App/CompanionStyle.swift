import SwiftUI
import UniformTypeIdentifiers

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

    @State private var tryPrint = false
    @State private var sharePrint = false
    @State private var readingFile = false
    @State private var backup: VoicePortrait?
    @State private var confirmingRestore = false
    @State private var ownBackup = false

    @ViewBuilder private var overview: some View {
        if let print = typing.portrait, !print.moves.isEmpty {
            VStack(spacing: 12) {
                BubbleprintMark(seed: print.seed).frame(width: 108, height: 108)
                    .accessibilityHidden(true)
                if let signature = print.signature, signature.hasVisibleText {
                    Text(verbatim: signature).font(Tour.meaning(22)).foregroundStyle(Quiet.deep)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
                if let plain = print.plain, let styled = print.styled {
                    VStack(alignment: .leading, spacing: 6) {
                        Divider().padding(.bottom, 6)
                        Text("Same thought, your way").font(Quiet.action)
                        Text(verbatim: plain).font(Quiet.text).foregroundStyle(Quiet.muted)
                        Text(verbatim: styled).font(Tour.meaning(20)).foregroundStyle(Quiet.deep)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(20).frame(maxWidth: .infinity)
                .background(Quiet.mint, in: RoundedRectangle(cornerRadius: 26))
            if learning {
                Button { tryPrint = true } label: {
                    Text("Try my Bubbleprint").companionCapsule()
                }.accessibilityIdentifier("bubbleprint.try")
            }
            Button { sharePrint = true } label: {
                Label("Share my Bubbleprint", systemImage: "square.and.arrow.up")
                    .font(Quiet.action).foregroundStyle(Quiet.deep)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.accessibilityIdentifier("bubbleprint.share")
            Button {
                withAnimation(reduce ? nil : .easeInOut(duration: 0.22)) { showAll.toggle() }
            } label: {
                HStack {
                    Text("Explore my patterns").font(Quiet.headline)
                    Spacer()
                    Text(print.moves.count, format: .number).font(Quiet.label).foregroundStyle(Quiet.muted)
                    Image(systemName: showAll ? "chevron.up" : "chevron.down")
                        .foregroundStyle(Quiet.deep).font(.footnote.weight(.semibold))
                }.padding(.horizontal, 16).frame(minHeight: 52)
                    .background(Quiet.card, in: RoundedRectangle(cornerRadius: 18))
            }.accessibilityValue(Text(showAll ? String(localized: "Expanded") : String(localized: "Collapsed")))
        }
    }

    private var patternList: some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            ForEach(portrait.moves) { item in
                HStack(alignment: .top, spacing: 4) {
                    Button {
                        edit = item.pattern
                        editing = item
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            let context = [item.language.map { Locale.current.localizedString(forLanguageCode: $0) ?? $0 }, item.scope]
                                .compactMap { $0 }.joined(separator: " · ")
                            if !context.isEmpty { Text(verbatim: context).font(Quiet.label).foregroundStyle(Quiet.clay) }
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
            if learning {
                Button {
                    edit = ""
                    editing = .init(topic: UUID().uuidString, pattern: "")
                } label: {
                    Label("Add a preference", systemImage: "plus").font(Quiet.action).frame(minHeight: 44)
                }.foregroundStyle(Quiet.deep)
            }
        }
    }

    private var portraitSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            overview
            if showAll || portrait.moves.isEmpty { patternList }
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
                        VStack(alignment: .leading, spacing: 4) {
                            if let before = sample.before {
                                Text(verbatim: before).strikethrough().font(Quiet.caption).foregroundStyle(Quiet.muted)
                            }
                            Text(verbatim: sample.text).font(Quiet.text)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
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
                Text("OpenAI receives up to 12 drafts per update, including unsent text, suggestions you edited and relevant patterns. Each update uses one guidance request.")
            } else { Text("Open NextBubble to sign in and allow live replies.") }
        }
        .sheet(isPresented: $tryPrint) {
            if let owner { PrintTry(owner: owner) }
        }
        .sheet(isPresented: $sharePrint) {
            if let print = typing.portrait { PrintShare(portrait: print) }
        }
        .sheet(item: $editing) { item in
            NavigationStack {
                Form {
                    TextField("Add a preference", text: $edit, axis: .vertical).lineLimit(2...5)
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

    private var restoreLink: some View {
        Button("Restore from a file") { readingFile = true }
            .font(Quiet.action).foregroundStyle(Quiet.deep).frame(minHeight: 44)
            .disabled(owner == nil)
            .fileImporter(isPresented: $readingFile, allowedContentTypes: [.bubbleprint, .json]) { result in
                guard case .success(let url) = result else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                do {
                    guard let owner, owner == (try Vault.captureContext()) else {
                        throw TranslateIssue(LiveService.signIn)
                    }
                    // Bound input before allocation. Files can come from untrusted sources.
                    let handle = try FileHandle(forReadingFrom: url)
                    defer { try? handle.close() }
                    let maxBytes = 8 * 1024 * 1024
                    guard let bytes = try handle.read(upToCount: maxBytes + 1), bytes.count <= maxBytes else {
                        throw TranslateIssue("Couldn’t open this Bubbleprint.")
                    }
                    backup = try VoicePortrait.importData(bytes)
                    ownBackup = false
                    confirmingRestore = true
                } catch { message = String(localized: "Couldn’t open this Bubbleprint.") }
            }
            .sheet(isPresented: $confirmingRestore, onDismiss: { backup = nil; ownBackup = false }) {
                if let backup {
                    PrintPage(title: "Restore my Bubbleprint") {
                        Text("Restoring replaces your patterns and clears pending drafts. OpenAI learning stays off until you enable it.")
                            .font(Quiet.text).foregroundStyle(Quiet.muted)
                        if let signature = backup.signature {
                            Text(verbatim: signature).font(Tour.meaning(22)).foregroundStyle(Quiet.deep)
                        }
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(backup.moves) { move in
                                Text(verbatim: move.pattern).font(Quiet.text)
                                if let quote = move.evidence {
                                    Text(verbatim: quote).font(Tour.meaning(18)).foregroundStyle(Quiet.deep)
                                }
                            }
                        }
                        Toggle("This is my own backup", isOn: $ownBackup).tint(Quiet.teal).font(Quiet.headline)
                        Button { restorePrint(backup) } label: {
                            Text("Restore").companionCapsule()
                        }.disabled(!ownBackup).opacity(ownBackup ? 1 : 0.45)
                    }
                }
            }
    }

    private func restorePrint(_ backup: VoicePortrait) {
        guard ownBackup, let owner else { return }
        var restored = backup
        restored.pending = []
        restored.enabled = false
        restored.revision = UUID()
        defer { confirmingRestore = false; reload() }
        do {
            let previous = typing.portrait
            let current = try TypingStyle.update(owner: owner) { style in
                guard style.portrait == previous else { return }
                style.portrait = restored
            }
            guard current.portrait?.revision == restored.revision else {
                throw TranslateIssue("Your typing preferences changed. Try again.")
            }
            undo = nil
            showAll = false
            message = nil
        } catch { message = error.localizedDescription }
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
        guard typing.portrait == nil else { return [] }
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
    private var count: Int { typing.samples + memory.practice.samples + memory.pairs.count }

    var body: some View {
        CompanionInner {
            Text("My Bubbleprint").companionTitle()
            if count > 0 && typing.portrait == nil {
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
            #if NEXTBUBBLE_HOSTED
            restoreLink
            #endif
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
        .onChange(of: owner) {
            tryPrint = false
            sharePrint = false
            confirmingRestore = false
            readingFile = false
            backup = nil
            editing = nil
        }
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

private struct PrintPage<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: LocalizedStringKey
    @ViewBuilder let content: Content
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { content }
                    .frame(maxWidth: 520, alignment: .leading).padding(20)
                    .frame(maxWidth: .infinity)
            }
            .foregroundStyle(Quiet.ink).background(Quiet.paper.ignoresSafeArea())
            .buttonStyle(.plain).scrollDismissesKeyboard(.interactively)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.tint(Quiet.teal)
    }
}

private struct PrintTry: View {
    let owner: Vault.CaptureContext
    @State private var draft = ""
    @State private var target: ChatLanguage?
    @State private var request: UUID?
    @State private var result = ""
    @State private var errorText: String?
    @FocusState private var focus: Bool

    var body: some View {
        PrintPage(title: "Try my Bubbleprint") {
            TextField("Type a message", text: $draft, axis: .vertical)
                .font(Quiet.text).lineLimit(4...9).focused($focus)
                .padding(18).background(Quiet.card, in: RoundedRectangle(cornerRadius: 18))
                .accessibilityIdentifier("bubbleprint.input")
            HStack {
                Text("Choose a language").font(Quiet.action)
                Spacer()
                Picker("Choose a language", selection: $target) {
                    Text("My words").tag(Optional<ChatLanguage>.none)
                    ForEach(ChatLanguage.allCases) { lang in
                        Text(verbatim: lang.displayName).tag(Optional(lang))
                    }
                }.labelsHidden().pickerStyle(.menu)
            }
            if !result.isEmpty {
                Text(verbatim: result).font(Tour.meaning(23)).foregroundStyle(Quiet.deep)
                    .textSelection(.enabled).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Quiet.mint, in: RoundedRectangle(cornerRadius: 20))
                    .accessibilityIdentifier("bubbleprint.result")
            }
            if let errorText { Text(errorText).font(Quiet.text).foregroundStyle(Quiet.danger) }
            Button {
                focus = false
                request = UUID()
            } label: {
                HStack {
                    if request != nil { ProgressView().tint(Quiet.paper) }
                    Text("Write it my way")
                }.companionCapsule()
            }.disabled(!draft.hasVisibleText || request != nil).opacity(draft.hasVisibleText ? 1 : 0.45)
            Text("Sends this draft and relevant patterns to OpenAI.").font(Quiet.caption).foregroundStyle(Quiet.muted)
        }
        .onChange(of: draft) { invalidate() }
        .onChange(of: target) { invalidate() }
        .task(id: request) {
            guard let id = request else { return }
            defer { if request == id { request = nil } }
            result = ""
            errorText = nil
            do {
                let preferences = try owner.withCurrent { try Vault.load() }
                let revision = try owner.withCurrent { try TypingStyle.load().portrait?.revision }
                guard owner.consent, owner.hasLogin, let revision else { throw TranslateIssue(LiveService.signIn) }
                var client = AIClient(settings: preferences)
                client.writingDraft = true
                client.tryBubbleprint = true
                let direction = Direction(from: preferences.primary, to: target ?? preferences.primary)
                let value = try await client.translate(draft, direction: direction, polish: target == nil) { _ in }
                try Task.checkCancellation()
                guard request == id, revision == (try owner.withCurrent { try TypingStyle.load().portrait?.revision }) else { return }
                result = value
            } catch is CancellationError {} catch {
                if request == id && !Task.isCancelled { errorText = error.localizedDescription }
            }
        }
    }

    private func invalidate() {
        request = nil
        result = ""
        errorText = nil
    }
}

private struct PrintCard: View {
    let seed: String
    let words: String
    var body: some View {
        VStack(spacing: 22) {
            Text("My Bubbleprint").font(Quiet.action).foregroundStyle(Quiet.deep)
            BubbleprintMark(seed: seed).frame(width: 128, height: 128).accessibilityHidden(true)
            Text(verbatim: words).font(Tour.meaning(24)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).foregroundStyle(Quiet.ink)
            Text(verbatim: "NextBubble").font(Quiet.kicker).foregroundStyle(Quiet.deep)
        }.padding(28).frame(maxWidth: .infinity).background(Quiet.mint)
    }
}

private struct PrintShare: View {
    let portrait: VoicePortrait
    @State private var words: String
    @State private var picture: UIImage?
    @State private var copied = false
    @State private var approvedQuotes = Set<String>()
    @State private var exporting = false
    @State private var document: PrintDocument?
    @State private var errorText: String?

    init(portrait: VoicePortrait) {
        self.portrait = portrait
        // Never construct a public card from examples or saved edits.
        let signature = portrait.signature ?? ""
        let quoted = portrait.moves.compactMap(\.evidence).contains { signature.localizedCaseInsensitiveContains($0) }
        _words = State(initialValue: quoted ? "" : signature)
    }

    var body: some View {
        PrintPage(title: "Share my Bubbleprint") {
            PrintCard(seed: portrait.seed, words: words).clipShape(RoundedRectangle(cornerRadius: 28))
            TextField("Edit the words on your card", text: $words, axis: .vertical)
                .font(Quiet.text).lineLimit(2...5)
                .padding(14).background(Quiet.card, in: RoundedRectangle(cornerRadius: 16))
            if let picture {
                let image = Image(uiImage: picture)
                ShareLink(item: image, preview: SharePreview("My Bubbleprint", image: image)) {
                    Label("Share image", systemImage: "square.and.arrow.up").companionCapsule()
                }
            }
            Text("Only the words on this card are shared.").font(Quiet.caption).foregroundStyle(Quiet.muted)
            Divider()
            DisclosureGroup("Copy my style") {
                VStack(alignment: .leading, spacing: 12) {
                    Text(verbatim: portrait.portablePrompt).font(Quiet.text)
                    Text("Review before copying. The clipboard will contain your style instructions for five minutes.")
                        .font(Quiet.caption).foregroundStyle(Quiet.muted)
                    Button {
                        UIPasteboard.general.setItems([["public.utf8-plain-text": portrait.portablePrompt,
                                                        KeyboardPracticeSample.draftMarker: Data([1])]],
                            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
                        copied = true
                    } label: {
                        Text(copied ? String(localized: "Copied") : String(localized: "Copy my style")).companionCapsule()
                    }
                }.padding(.vertical, 12)
            }.font(Quiet.action)
            Divider()
            DisclosureGroup("Private backup") {
                VStack(alignment: .leading, spacing: 12) {
                    if portrait.moves.contains(where: { $0.evidence != nil }) {
                        DisclosureGroup("Include original quotes") {
                            ForEach(portrait.moves) { move in
                                if let evidence = move.evidence {
                                    Toggle(isOn: Binding(get: { approvedQuotes.contains(move.topic) }, set: { include in
                                        if include { approvedQuotes.insert(move.topic) }
                                        else { approvedQuotes.remove(move.topic) }
                                    })) { Text(verbatim: evidence).font(Quiet.text) }.tint(Quiet.teal)
                                }
                            }
                        }
                    }
                    Text("Anyone with the file can read it. Save it somewhere private.").font(Quiet.caption).foregroundStyle(Quiet.muted)
                    Button {
                        do {
                            document = try PrintDocument(portrait.exportData(including: approvedQuotes))
                            exporting = true
                        } catch { errorText = error.localizedDescription }
                    } label: { Text("Export my Bubbleprint").companionCapsule() }
                    if let errorText { Text(errorText).font(Quiet.text).foregroundStyle(Quiet.danger) }
                }.padding(.vertical, 12)
            }.font(Quiet.action)
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .bubbleprint,
                      defaultFilename: "My Bubbleprint") { outcome in
            document = nil
            approvedQuotes.removeAll()
            if case .failure(let issue) = outcome { errorText = issue.localizedDescription }
        }
        .onChange(of: words) {
            picture = nil
            if words.count > 360 { words = String(words.prefix(360)) }
        }
        .task(id: words) {
            guard words.hasVisibleText else { return }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            let renderer = ImageRenderer(content: PrintCard(seed: portrait.seed, words: words)
                .frame(width: 360).environment(\.dynamicTypeSize, .large).environment(\.colorScheme, .light))
            renderer.scale = 3
            picture = renderer.uiImage
        }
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
                                      "voiceStudy":lines,"existing":snapshot.studyContext(lines: lines),
                                      "corrections":snapshot.corrections(for: lines)]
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
