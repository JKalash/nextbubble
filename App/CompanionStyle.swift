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
    @State private var recovery = ""
    @State private var signedFile: Data?
    @State private var readOnly = false
    @State private var previewPrint = false
    @State private var editSignature = false
    @State private var clearWriting = false
    @State private var rebuild = false
    @State private var avoiding = false
    @State private var avoidDraft = ""

    @ViewBuilder private var overview: some View {
        if let print = typing.portrait, !print.moves.isEmpty {
            VStack(spacing: 12) {
                BubbleprintMark(seed: print.seed, details: print.markDetails)
                    .frame(width: 108, height: 108)
                    .scaleEffect(print.newTopics?.isEmpty == false ? 1.06 : 1)
                    .animation(reduce ? nil : .spring(duration: 0.6), value: print.newTopics)
                    .accessibilityHidden(true)
                if let signature = print.signature, signature.hasVisibleText {
                    Text(verbatim: signature).font(Tour.meaning(22)).foregroundStyle(Quiet.deep)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    edit = print.signature ?? ""
                    editSignature = true
                } label: {
                    Label("Edit signature", systemImage: "pencil").font(Quiet.action).foregroundStyle(Quiet.deep)
                        .frame(minHeight: 44)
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
                    if print.newTopics?.isEmpty == false {
                        Text("New in your Bubbleprint").font(Quiet.headline)
                    } else { Text("Explore my patterns").font(Quiet.headline) }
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
                            let language = item.codes.map { Locale.current.localizedString(forLanguageCode: $0) ?? $0 }.joined(separator: ", ")
                            let context = [language.isEmpty ? nil : language, item.scope]
                                .compactMap { $0 }.joined(separator: " · ")
                            if !context.isEmpty { Text(verbatim: context).font(Quiet.label).foregroundStyle(Quiet.clay) }
                            HStack {
                                if portrait.newTopics?.contains(item.topic) == true {
                                    Text("New").font(Quiet.label).foregroundStyle(Quiet.deep)
                                }
                                if item.custom != true {
                                    Text(item.strength == "habit" ? String(localized: "Habit") :
                                         (item.strength == "emerging" ? String(localized: "Emerging") : String(localized: "Once")))
                                        .font(Quiet.caption).foregroundStyle(Quiet.muted)
                                }
                            }
                            Text(verbatim: item.pattern).font(Quiet.headline).multilineTextAlignment(.leading)
                            if let quote = item.evidence {
                                Text(verbatim: "“" + quote + "”").font(Tour.meaning(18)).foregroundStyle(Quiet.deep)
                            }
                        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .padding(.leading, 16).padding(.vertical, 12).contentShape(Rectangle())
                    }.accessibilityHint("Edit")
                    if item.custom != true {
                        Button {
                            updatePortrait { $0.setLocked(item.topic, item.locked != true) }
                        } label: {
                            Image(systemName: item.locked == true ? "lock.fill" : "lock.open")
                                .font(.footnote.weight(.medium)).frame(width: 44, height: 44)
                        }.accessibilityLabel(Text(item.locked == true ? String(localized: "Unlock") : String(localized: "Lock")))
                            .accessibilityValue(Text(verbatim: item.pattern))
                    }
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

    private func vocabularyRows(_ words: [VoicePortrait.Word], negative: Bool) -> some View {
        ForEach(Array(words.enumerated()), id: \.offset) { _, word in
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: word.label).font(Quiet.text)
                    if let use = word.use, use.hasVisibleText {
                        Text(verbatim: use).font(Quiet.caption).foregroundStyle(Quiet.muted)
                    }
                    if !word.languageCodes.isEmpty {
                        let languages = word.languageCodes.map { Locale.current.localizedString(forLanguageCode: $0) ?? $0 }
                        Text(verbatim: languages.joined(separator: ", ")).font(Quiet.caption).foregroundStyle(Quiet.clay)
                    }
                }
                Spacer()
                Button {
                    updatePortrait { $0.removeWord(word, negative: negative) }
                } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }.accessibilityLabel("Forget").accessibilityValue(Text(verbatim: word.label))
            }
        }
    }

    private var vocabulary: some View {
        let lex = portrait.lexicon ?? VoicePortrait.Lexicon()
        return DisclosureGroup("Words and phrases") {
            VStack(alignment: .leading, spacing: 8) {
                vocabularyRows(lex.substitutions + lex.phrases + lex.emoji, negative: false)
                if !lex.avoid.isEmpty {
                    Text("Words to avoid").font(Quiet.headline)
                    vocabularyRows(lex.avoid, negative: true)
                }
                if learning {
                    Button { avoidDraft = ""; avoiding = true } label: {
                        Label("Add a word to avoid", systemImage: "plus").frame(minHeight: 44)
                    }
                }
            }
        }.font(Quiet.action).tint(Quiet.deep)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(Quiet.card, in: RoundedRectangle(cornerRadius: 18))
            .alert("Add a word to avoid", isPresented: $avoiding) {
                TextField("Word or phrase", text: $avoidDraft)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Save") {
                    let entry = avoidDraft
                    updatePortrait { $0.avoidWord(entry) }
                    avoidDraft = ""
                }.disabled(!VoicePortrait.canAvoid(avoidDraft.trimmingCharacters(in: .whitespacesAndNewlines)))
                Button("Cancel", role: .cancel) { avoidDraft = "" }
            }
    }

    private var portraitSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            overview
            if showAll || portrait.moves.isEmpty {
                patternList
                if learning || portrait.lexicon != nil { vocabulary }
            }
            if refreshing { ProgressView() }
            if learning { PortraitRefresh(owner: owner, onFinish: reload) }
            if let count = portrait.history?.count, count > 0 {
                DisclosureGroup {
                    if learning && !portrait.practiceSnapshot(rebuilding: true).batch().isEmpty {
                        Button("Rebuild from my writing") { rebuild = true }.frame(minHeight: 44)
                    }
                    Button("Clear evidence", role: .destructive) { clearWriting = true }
                        .frame(minHeight: 44).foregroundStyle(Quiet.danger)
                } label: {
                    HStack { Text("Evidence on this iPhone"); Text(count, format: .number) }.font(Quiet.action)
                }
                .confirmationDialog("Keep my patterns and delete the writing behind them", isPresented: $clearWriting, titleVisibility: .visible) {
                    Button("Clear evidence", role: .destructive) { updatePortrait { $0.clearEvidence() } }
                }
                .confirmationDialog("Rebuild from my writing", isPresented: $rebuild, titleVisibility: .visible) {
                    Button("Rebuild from my writing") {
                        Task {
                            refreshing = true
                            defer { refreshing = false; reload() }
                            do { try await PortraitLearning.refresh(rebuilding: true) }
                            catch { message = error.localizedDescription }
                        }
                    }
                }
            }
            let samples = portrait.practiceSnapshot().nextSamples()
            if learning && !samples.isEmpty {
                DisclosureGroup("Next sample") {
                    ForEach(samples, id: \.text) { sample in
                        Text(verbatim: sample.text).font(Quiet.text)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                    }
                    Button("Clear sample") {
                        updatePortrait { $0.discardPending() }
                    }.frame(minHeight: 44)
                }.font(Quiet.caption)
            }
        }
        .sheet(isPresented: $tryPrint) {
            if let owner { PrintTry(owner: owner) }
        }
        .sheet(isPresented: $sharePrint) {
            if let print = typing.portrait, let owner { PrintShare(portrait: print, owner: owner) }
        }
        .sheet(isPresented: $editSignature) {
            PrintPage(title: "Edit signature") {
                TextField("Edit signature", text: $edit, axis: .vertical)
                    .lineLimit(2...5).padding(14).background(Quiet.card, in: RoundedRectangle(cornerRadius: 16))
                Text(verbatim: "\(edit.utf16.count)/140").font(Quiet.caption).foregroundStyle(Quiet.muted)
                Button {
                    updatePortrait { $0.setSignature(edit) }
                    editSignature = false
                } label: { Text("Save").companionCapsule() }
                    .disabled(edit.utf16.count > 140 || edit.contains(where: \.isNewline) || ClipboardFilter.containsPrivateValue(edit))
            }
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
        DisclosureGroup("Open a Bubbleprint") {
            BubbleprintReader { item in
                backup = item
                readOnly = true
                ownBackup = false
                confirmingRestore = true
            }
            Button("Open a file") { readingFile = true }
                .font(Quiet.action).foregroundStyle(Quiet.deep).frame(minHeight: 44)
        }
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
                    let record = BubbleprintRecovery.split(bytes)
                    readOnly = record.proof == nil || !owner.hasLogin
                    signedFile = readOnly ? nil : bytes
                    recovery = ""
                    backup = try VoicePortrait.importData(record.document)
                    ownBackup = false
                    confirmingRestore = true
                } catch { message = String(localized: "Couldn’t open this Bubbleprint.") }
            }
            .sheet(isPresented: $confirmingRestore, onDismiss: { backup = nil; ownBackup = false; recovery = ""; signedFile = nil }) {
                if let backup {
                    PrintPage(title: "View only") {
                        BubbleprintMark(seed: backup.seed).frame(width: 100, height: 100)
                        if let owner, owner.hasLogin && owner.consent {
                            Button { previewPrint = true } label: { Text("Try my Bubbleprint").companionCapsule() }
                                .sheet(isPresented: $previewPrint) { PrintTry(owner: owner, preview: backup) }
                        }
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
                        if !readOnly {
                            SecureField("Recovery code", text: $recovery)
                                .textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
                                .padding(14).background(Quiet.card, in: RoundedRectangle(cornerRadius: 16))
                            Text("Use the code and account that created this backup.").font(Quiet.caption)
                            if verified {
                                Toggle("This is my own backup", isOn: $ownBackup).tint(Quiet.teal).font(Quiet.headline)
                            }
                            if ownBackup && verified {
                                Text("Restoring replaces your patterns and clears pending drafts.")
                                    .font(Quiet.text).foregroundStyle(Quiet.muted)
                                Button { restorePrint() } label: { Text("Restore").companionCapsule() }
                            }
                        }
                    }
                }
            }
    }

    private var verified: Bool {
        guard !readOnly, let signedFile, let owner,
              let account = try? owner.withCurrent({ LiveSession.current()?.account.accountID }) else { return false }
        return BubbleprintRecovery.verifies(signedFile, code: recovery, account: account)
    }

    private func restorePrint() {
        guard ownBackup, verified, let owner, let signedFile,
              let original = try? VoicePortrait.importData(BubbleprintRecovery.split(signedFile).document) else { return }
        var restored = original
        restored.pending = []
        restored.enabled = false
        restored.revision = UUID()
        defer { confirmingRestore = false; reload() }
        do {
            let previous = typing.portrait
            let current = try TypingStyle.update(owner: owner) { style in
                guard style.portrait == previous else { return }
                restored.enabled = style.enabled && owner.consent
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
    private var count: Int { typing.samples + memory.practice.samples + memory.pairs.count }

    var body: some View {
        CompanionInner {
            Text("My Bubbleprint").companionTitle()
            if count > 0 && typing.portrait?.moves.isEmpty != false {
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
            NavigationLink(value: CompanionRoute.teach) {
                Text("Teach it how you text").companionCapsule(height: 54)
            }.accessibilityIdentifier("bubbleprint.teach")
            Toggle(isOn: Binding(get: { typing.enabled || memory.enabled }, set: setLearning)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Learn from my activity").font(Quiet.headline)
                    #if NEXTBUBBLE_HOSTED
                    Text("Practice replies and patterns can go to OpenAI. Typing counts and saved edits stay on this iPhone.")
                        .font(Quiet.sans(13, relativeTo: .caption)).foregroundStyle(Quiet.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    #else
                    Text("Local counts and saved edits.")
                        .font(Quiet.sans(13)).foregroundStyle(Quiet.muted)
                    #endif
                }
            }
            .accessibilityIdentifier("style.learning").disabled(owner == nil).tint(Quiet.teal).padding(.horizontal, 18).padding(.vertical, 14)
            .frame(minHeight: 64).background(Quiet.card, in: RoundedRectangle(cornerRadius: 20)).padding(.top, 14)
            NavigationLink("Saved edits and examples", value: CompanionRoute.voice)
                .font(Quiet.action).foregroundStyle(Quiet.deep).frame(minHeight: 44)
            #if NEXTBUBBLE_HOSTED
            restoreLink
            if let owner, owner.hasLogin { BubbleprintLinkList(owner: owner).id(sharePrint) }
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
            avoiding = false
            avoidDraft = ""
            editSignature = false
            previewPrint = false
            tryPrint = false
            sharePrint = false
            confirmingRestore = false
            readingFile = false
            backup = nil
            signedFile = nil
            recovery = ""
            editing = nil
        }
        .onChange(of: phase) { _, value in
            if value != .active { editing = nil; edit = "" }
        }
        #endif
        .onDisappear {
            #if NEXTBUBBLE_HOSTED
            if showAll, portrait.newTopics?.isEmpty == false { updatePortrait { $0.newTopics = [] } }
            #endif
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
                #if NEXTBUBBLE_HOSTED
                if cue == nil, owner.hasLogin {
                    try BubbleprintLinks.requestRevocation(owner)
                    Task {
                        do { try await BubbleprintLinks.retryRevocation(owner) }
                        catch { message = String(localized: "Links may still work. Retry in Manage shared links.") }
                    }
                }
                #endif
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
    var preview: VoicePortrait?
    @Environment(\.dismiss) private var dismiss
    @State private var displayName = ""
    @State private var editingName = false
    @State private var nameDraft = ""
    @State private var draft = ""
    @State private var target: ChatLanguage?
    @State private var messages: [ChatBubble] = []
    @State private var pending: UUID?
    @State private var errorText: String?
    @FocusState private var focus: Bool

    private struct ChatBubble: Identifiable {
        let id = UUID()
        let fromUser: Bool
        let text: String
        let meaning: String?
    }

    private var twinName: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "Your Bubbleprint") : trimmed
    }

    private var starters: [String] {
        ["Still free Friday?", "Wait what happened?", "Can you cover for me tomorrow?"]
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    BubbleprintMark(seed: preview?.seed ?? "preview").frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(verbatim: twinName).font(Tour.heading(17))
                            Button {
                                nameDraft = displayName
                                editingName = true
                            } label: {
                                Text(displayName.isEmpty ? "Add your name" : "Edit")
                                    .font(Quiet.caption).foregroundStyle(Quiet.deep)
                            }
                        }
                        Text(preview != nil ? "Previewing Bubbleprint" : "Chatting with your Bubbleprint")
                            .font(Quiet.caption).foregroundStyle(Quiet.muted)
                    }
                    Spacer()
                    Picker("Choose a language", selection: $target) {
                        Text("My language").tag(Optional<ChatLanguage>.none)
                        ForEach(ChatLanguage.allCases) { lang in
                            Text(verbatim: lang.displayName).tag(Optional(lang))
                        }
                    }.labelsHidden().pickerStyle(.menu)
                }
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(Quiet.paper)
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 10) {
                            if messages.isEmpty {
                                VStack(spacing: 12) {
                                    Text("Text \(twinName) to see how your Bubbleprint replies.")
                                        .font(Quiet.text).foregroundStyle(Quiet.muted)
                                        .multilineTextAlignment(.center)
                                    VStack(spacing: 8) {
                                        ForEach(starters, id: \.self) { prompt in
                                            Button { send(prompt) } label: {
                                                Text(verbatim: prompt).font(Quiet.text)
                                                    .padding(.horizontal, 14).padding(.vertical, 10)
                                                    .background(Quiet.card, in: Capsule())
                                            }
                                        }
                                    }
                                }.padding(.top, 36).padding(.horizontal, 20)
                            }
                            ForEach(messages) { item in
                                VStack(alignment: item.fromUser ? .trailing : .leading, spacing: 4) {
                                    Text(verbatim: item.text).font(Quiet.sans(16))
                                        .foregroundStyle(item.fromUser ? Quiet.paper : Quiet.ink)
                                        .padding(.vertical, 10).padding(.horizontal, 14)
                                        .background(item.fromUser ? Quiet.teal : Quiet.card,
                                                    in: RoundedRectangle(cornerRadius: 18))
                                        .accessibilityIdentifier(item.fromUser ? "bubbleprint.sent" : "bubbleprint.result")
                                    if let meaning = item.meaning, meaning.hasVisibleText {
                                        Text(verbatim: meaning).font(Tour.meaning(15)).foregroundStyle(Quiet.deep)
                                            .padding(.horizontal, 6)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: item.fromUser ? .trailing : .leading)
                                .id(item.id)
                            }
                            if pending != nil {
                                HStack {
                                    ProgressView().padding(.vertical, 8).padding(.horizontal, 14)
                                        .background(Quiet.card, in: Capsule())
                                    Spacer()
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
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        TextField("Message \(twinName)", text: $draft)
                            .font(Quiet.sans(16)).focused($focus)
                            .submitLabel(.send).onSubmit { send(draft) }
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .background(Quiet.card, in: Capsule())
                            .accessibilityIdentifier("bubbleprint.input")
                        Button { send(draft) } label: {
                            Image(systemName: "arrow.up").font(.system(size: 16, weight: .semibold))
                                .frame(width: 44, height: 44).foregroundStyle(Quiet.paper)
                                .background(Quiet.teal, in: Circle())
                        }
                        .disabled(!draft.hasVisibleText || pending != nil)
                        .opacity(draft.hasVisibleText && pending == nil ? 1 : 0.45)
                        .accessibilityLabel("Send")
                    }
                    Text(preview != nil
                         ? "Sends this chat and selected patterns to OpenAI. It won’t change your keyboard."
                         : "Sends this chat and relevant patterns to OpenAI.")
                        .font(Quiet.caption).foregroundStyle(Quiet.muted).padding(.leading, 6)
                }
                .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 12)
                .background(Quiet.paper)
            }
            .buttonStyle(.plain)
            .navigationTitle("Try my Bubbleprint")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if !messages.isEmpty {
                        Button("Clear") { messages = []; pending = nil; errorText = nil }
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .alert("Your name", isPresented: $editingName) {
                TextField("First name", text: $nameDraft)
                Button("Save") { saveName(nameDraft) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Shown on your Bubbleprint chat. Stored only on this iPhone.")
            }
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
                    var thread = ChatThread(name: twinName, app: "NextBubble")
                    for item in messages {
                        thread.append(Turn(speaker: item.fromUser ? .them : .me, text: item.text))
                    }
                    let latest = messages.last?.text
                    var client = AIClient(settings: preferences)
                    client.writingDraft = true
                    client.tryBubbleprint = true
                    client.previewBubbleprint = preview
                    let replyLang = target ?? preferences.primary
                    let coaching = try await client.coaching(for: thread, language: replyLang, latest: latest,
                                                             thinkFirst: false, guidance: false)
                    try Task.checkCancellation()
                    guard pending == id, revision == (try owner.withCurrent { try TypingStyle.load().portrait?.revision }) else { return }
                    if let first = coaching.replies.first {
                        let meaning = replyLang == preferences.primary ? nil : first.meaning
                        messages.append(ChatBubble(fromUser: false, text: first.text, meaning: meaning))
                    } else if let note = coaching.read, note.hasVisibleText {
                        messages.append(ChatBubble(fromUser: false, text: note, meaning: nil))
                    }
                } catch is CancellationError {} catch {
                    if pending == id && !Task.isCancelled { errorText = error.localizedDescription }
                }
            }
        }.tint(Quiet.teal)
    }

    private func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasVisibleText, pending == nil else { return }
        draft = ""
        focus = false
        messages.append(ChatBubble(fromUser: true, text: trimmed, meaning: nil))
        pending = UUID()
    }

    private func loadName() {
        displayName = (try? owner.withCurrent { try Vault.load().displayName }) ?? ""
    }

    private func saveName(_ value: String) {
        let clean = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        displayName = clean
        try? owner.withCurrent {
            var prefs = try Vault.load()
            prefs.displayName = clean
            try Vault.save(prefs)
        }
    }
}

private struct PrintCard: View {
    let seed: String
    let rings: Int
    let words: String
    let name: String
    let details: [String]
    var body: some View {
        VStack(spacing: 18) {
            Text("My Bubbleprint").font(Quiet.action).foregroundStyle(Quiet.deep)
            if name.hasVisibleText { Text(verbatim: name).font(Quiet.title).foregroundStyle(Quiet.ink) }
            BubbleprintMark(seed: seed, details: rings).frame(width: 128, height: 128).accessibilityHidden(true)
            Text(verbatim: words).font(Tour.meaning(24)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).foregroundStyle(Quiet.ink)
            VStack(spacing: 8) {
                ForEach(details.indices, id: \.self) { i in
                    if details[i].hasVisibleText {
                        Text(verbatim: details[i]).font(Quiet.text).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true).foregroundStyle(Quiet.deep)
                    }
                }
            }
            Text(verbatim: "NextBubble").font(Quiet.kicker).foregroundStyle(Quiet.deep)
        }.padding(28).frame(maxWidth: .infinity).background(Quiet.mint)
    }
}

private struct PrintShare: View {
    let portrait: VoicePortrait
    let owner: Vault.CaptureContext
    @State private var words: String
    @State private var name = ""
    @State private var details: [String]
    private var card: PrintCard {
        PrintCard(seed: portrait.seed, rings: portrait.markDetails, words: words, name: name, details: details)
    }
    private var cardText: [String] { [name, words] + details }
    @State private var picture: UIImage?
    @State private var copied = false
    @State private var approvedQuotes = Set<String>()
    @State private var recovery = BubbleprintRecovery.newCode()
    @State private var signed = false
    @State private var savedCode = false
    @State private var exporting = false
    @State private var document: PrintDocument?
    @State private var errorText: String?

    init(portrait: VoicePortrait, owner: Vault.CaptureContext) {
        self.owner = owner
        self.portrait = portrait
        // Never construct a public card from examples or saved edits.
        let signature = portrait.signature ?? ""
        let quoted = portrait.moves.compactMap(\.evidence).contains { signature.localizedCaseInsensitiveContains($0) }
        _words = State(initialValue: quoted ? "" : signature)
        let quotes = portrait.moves.compactMap(\.evidence)
        let statements = portrait.moves.lazy.filter { move in
            move.custom != true && move.pattern.count <= 100 &&
                !quotes.contains(where: { move.pattern.localizedCaseInsensitiveContains($0) })
        }.prefix(4).map(\.pattern)
        _details = State(initialValue: Array(statements))
    }

    var body: some View {
        PrintPage(title: "Share my Bubbleprint") {
            card.clipShape(RoundedRectangle(cornerRadius: 28))
            TextField("Edit the words on your card", text: $words, axis: .vertical)
                .font(Quiet.text).lineLimit(2...5)
                .padding(14).background(Quiet.card, in: RoundedRectangle(cornerRadius: 16))
            DisclosureGroup("Card details") {
                VStack(spacing: 10) {
                    TextField("Your name (optional)", text: $name)
                    ForEach(details.indices, id: \.self) { index in
                        HStack {
                            TextField("Edit the words on your card", text: $details[index], axis: .vertical)
                            Button { details[index] = "" } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                                .accessibilityLabel("Forget")
                        }
                    }
                    if details.count < 6 {
                        Button { details.append("") } label: {
                            Label("Add a preference", systemImage: "plus").frame(minHeight: 44)
                        }
                    }
                }.font(Quiet.text).padding(14).background(Quiet.card, in: RoundedRectangle(cornerRadius: 16))
            }.font(Quiet.action)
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
            BubbleprintPublisher(portrait: portrait, owner: owner)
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
                    if owner.hasLogin {
                        Toggle("Allow restore to my account", isOn: $signed).tint(Quiet.teal)
                        if signed {
                            Text("Save the recovery code separately. You’ll need it to restore this file.").font(Quiet.caption)
                            Text(verbatim: recovery).font(.system(.footnote, design: .monospaced))
                                .textSelection(.enabled).privacySensitive()
                            Toggle("I saved the code", isOn: $savedCode).tint(Quiet.teal)
                        }
                    }
                    Button {
                        do {
                            let data = try portrait.exportData(including: approvedQuotes)
                            guard data.count <= BubbleprintEnvelope.maxPlain else { throw BubbleprintEnvelope.Failure.tooLarge }
                            if signed {
                                guard savedCode, let account = try owner.withCurrent({ LiveSession.current()?.account.accountID })
                                else { throw TranslateIssue(LiveService.signIn) }
                                document = try PrintDocument(BubbleprintRecovery.sign(data, code: recovery, account: account))
                            } else { document = PrintDocument(data) }
                            errorText = nil
                            exporting = true
                        } catch BubbleprintEnvelope.Failure.tooLarge {
                            errorText = String(localized: "Couldn’t open this Bubbleprint.")
                        } catch { errorText = error.localizedDescription }
                    } label: { Text("Export my Bubbleprint").companionCapsule() }
                    .disabled(signed && !savedCode).opacity(signed && !savedCode ? 0.45 : 1)
                    if let errorText { Text(errorText).font(Quiet.text).foregroundStyle(Quiet.danger) }
                }.padding(.vertical, 12)
            }.font(Quiet.action)
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .bubbleprint,
                      defaultFilename: "My Bubbleprint") { outcome in
            document = nil
            approvedQuotes.removeAll()
            recovery = BubbleprintRecovery.newCode()
            savedCode = false
            if case .failure(let issue) = outcome { errorText = issue.localizedDescription }
        }
        .onChange(of: cardText) {
            picture = nil
            if words.count > 140 { words = String(words.prefix(140)) }
            if name.count > 50 { name = String(name.prefix(50)) }
            for index in details.indices where details[index].count > 100 {
                details[index] = String(details[index].prefix(100))
            }
        }
        .task(id: cardText) {
            guard words.hasVisibleText || details.contains(where: \.hasVisibleText) else { return }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            let renderer = ImageRenderer(content: card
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
        let snapshot = original.practiceSnapshot(rebuilding: rebuilding)
        guard !snapshot.pending.isEmpty else { return }
        let settings = try owner.withCurrent { try Vault.load() }
        guard let (lines, input) = snapshot.practiceStudy(language: settings.primary.rawValue) else { return }
        if !retry, !rebuilding, let cooldown, cooldown.grant == grant,
           cooldown.revision == original.revision, cooldown.until > Date() {
            throw TranslateIssue("Couldn’t update your Bubbleprint.")
        }
        running = true
        defer { running = false }
        let report: VoicePortrait.Report
        let usedLines: [String]
        do {
            let client = AIClient(settings: settings)
            let proof = try await client.renewedAccess()
            let request = try owner.withCurrent {
                let current = try TypingStyle.load()
                guard current.permission == grant, current.portrait == original,
                      snapshot.batch() == lines else { throw CancellationError() }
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
            report = try JSONDecoder().decode(VoicePortrait.Report.self, from: Data(raw.utf8))
            usedLines = lines
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // If this profile has no Bubbleprint yet and the server is unreachable
            // or outdated, build a grounded first impression on the phone instead
            // of leaving the user with an error.
            let sample = Array(lines.prefix(3))
            guard original.moves.isEmpty, !rebuilding,
                  let local = VoicePortrait.localSketch(lines: sample, language: settings.primary) else {
                throw error
            }
            report = local
            usedLines = sample
        }
        try TypingStyle.update(owner: owner, permission: grant) { latest in
            guard latest.portrait == original else { return }
            // Apply the rebuild only after a successful, grounded review.
            var result = snapshot
            result.merge(report, lines: usedLines)
            if !rebuilding || result.moves.contains(where: { !$0.protected }) { latest.portrait = result }
        }
        cooldown = nil
    }
}
#endif
