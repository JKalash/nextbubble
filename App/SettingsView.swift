import SwiftUI

private struct CompanionSection<Content: View>: View {
    let title: String
    let color: Color
    @ViewBuilder let content: Content

    init(_ title: String, color: Color = Quiet.muted, @ViewBuilder content: () -> Content) {
        self.title = title
        self.color = color
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).textCase(.uppercase).font(Quiet.kicker).foregroundStyle(color)
                .padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Quiet.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}

private struct CompanionAction: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Quiet.headline).foregroundStyle(Quiet.ink)
                if let detail { Text(detail).font(Quiet.caption).foregroundStyle(Quiet.muted) }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(Quiet.caption).foregroundStyle(Quiet.ink).accessibilityHidden(true)
        }
        .frame(minHeight: 44).contentShape(Rectangle())
    }
}

private struct CompanionSwitch: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Quiet.headline).foregroundStyle(Quiet.ink)
                Text(detail).font(Quiet.caption).foregroundStyle(Quiet.muted)
            }
        }
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }
}

struct SettingsView: View {
    @Environment(\.scenePhase) private var phase
    @State private var automatic = false
    @State private var automaticScreens = false
    @State private var automaticSelections = false
    @State private var liveAvailable = false
    @State private var settingsOwner: Vault.CaptureContext?
    @State private var loaded = false
    @State private var edits = false
    @State private var typing = false
    @State private var learningLoaded = false
    @State private var error: String?
    @State private var learningError: String?

    private var availability: String {
        if !loaded { return "Check what the keyboard can send and what it can keep." }
        if liveAvailable {
            return "When you ask for help, the messages you choose go to OpenAI. Choose what else the keyboard may send or learn."
        }
        #if NEXTBUBBLE_HOSTED
        return "Live replies are unavailable. Check Account & plan. These choices apply when you turn on live replies."
        #else
        return "Live replies need an AI connection. These choices apply when you connect."
        #endif
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                QuietHeader(title: "What it does", detail: availability, color: Quiet.mint)
                CompanionSection("Automatically sent to OpenAI", color: Quiet.clay) {
                    CompanionSwitch(title: "Help when I copy or pause a draft",
                        detail: "While the keyboard is open, it sends new copies for replies and paused drafts for translation in chats in another language.",
                        isOn: Binding(get: { automatic }, set: setAutomatic))
                    Divider()
                    CompanionSwitch(title: "Help with highlighted text",
                        detail: "Sends text you select in another language for translation and reply ideas. You choose what to replace.",
                        isOn: Binding(get: { automaticSelections }, set: setSelections))
                    Divider()
                    CompanionSwitch(title: "Use clear screenshots without review",
                        detail: "After you share and choose Use in keyboard, clear messages go for reply ideas. You still check uncertain speakers and saved chats.",
                        isOn: Binding(get: { automaticScreens }, set: setScreens))
                        .disabled(!automatic)
                    if !automatic {
                        Text("Automatic screenshots need help with copies and drafts.")
                            .font(Quiet.caption).foregroundStyle(Quiet.muted)
                    } else if automaticScreens || automaticSelections {
                        Text("Turning off help with copies and drafts also turns off the other automatic options.")
                            .font(Quiet.caption).foregroundStyle(Quiet.muted)
                    }
                }
                .disabled(!loaded)
                if let error { Text(error).font(Quiet.caption).foregroundStyle(.red) }
                CompanionSection("Learn on this iPhone", color: Quiet.teal) {
                    CompanionSwitch(title: "Learn from my edits",
                        detail: "Keeps up to 40 suggestions and your changes for up to 90 days, even if unsent. Learn with OpenAI can also share both versions of your edits.",
                        isOn: Binding(get: { edits }, set: setEdits))
                        .accessibilityIdentifier("voice.edits")
                    Divider()
                    CompanionSwitch(title: "Learn from my typing",
                        detail: "With Full Access, counts habits in typing and corrections, even if unsent. Only counts are stored. Style hints can go with AI writing requests.",
                        isOn: Binding(get: { typing }, set: setTyping))
                        .accessibilityIdentifier("voice.learning")
                    Text("Turning either off pauses learning and use. See or delete saved patterns in What it knows.")
                        .font(Quiet.caption).foregroundStyle(Quiet.muted)
                }
                .disabled(!learningLoaded)
                if let learningError { Text(learningError).font(Quiet.caption).foregroundStyle(.red) }
                CompanionSection("Sharing and diagnostics") {
                    #if NEXTBUBBLE_HOSTED
                    NavigationLink(value: CompanionRoute.connection) {
                        CompanionAction(title: "Live replies", detail: "Review access in Account & plan")
                    }.buttonStyle(.plain)
                    Divider()
                    #endif
                    NavigationLink(value: CompanionRoute.privacy) {
                        CompanionAction(title: "Privacy and data", detail: "Data use, crash reports, usage and local counts")
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18).padding(.bottom, 24)
            .frame(maxWidth: 570).frame(maxWidth: .infinity)
        }
        .background(Quiet.paper.ignoresSafeArea())
        .tint(Quiet.teal)
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: refresh)
        .onChange(of: phase) { _, value in if value == .active { refresh() } }
    }

    private func refresh() {
        loaded = false
        learningLoaded = false
        settingsOwner = nil
        learningError = nil
        do {
            let context = try Vault.captureContext()
            let prefs = try context.withCurrent { try Vault.load() }
            settingsOwner = context
            automaticSelections = prefs.automaticSelections == true
            automatic = prefs.suggestsRepliesAutomatically
            automaticScreens = prefs.automaticScreenshotsSince != nil
            liveAvailable = prefs.liveRepliesAvailable
            loaded = true
            error = nil
            // A damaged learning store must not prevent someone from disabling
            // automatic network requests.
            do {
                try context.withCurrent {
                    edits = try EditMemory.load().enabled
                    typing = try TypingStyle.load().enabled
                }
                learningLoaded = true
            } catch {
                edits = false
                typing = false
                learningError = error.localizedDescription
            }
        } catch {
            automatic = false
            automaticScreens = false
            automaticSelections = false
            edits = false
            typing = false
            self.error = error.localizedDescription
        }
    }

    private func setEdits(_ enabled: Bool) {
        guard let settingsOwner, learningLoaded else { return }
        do {
            edits = try EditMemory.update(owner: settingsOwner) { $0.setEnabled(enabled) }.enabled
            learningError = nil
        } catch { learningError = error.localizedDescription }
    }

    private func setTyping(_ enabled: Bool) {
        guard let settingsOwner, learningLoaded else { return }
        do {
            typing = try TypingStyle.update(owner: settingsOwner) { $0.setEnabled(enabled) }.enabled
            learningError = nil
        } catch { learningError = error.localizedDescription }
    }

    // The Settings sheet can outlive a login or sharing grant. A switch
    // must apply only to the same profile that supplied its displayed value.
    private func updateSuggestions(_ update: (inout Preferences) -> Void) {
        guard let settingsOwner, loaded else { return }
        do {
            let current = try settingsOwner.updateSuggestions(update)
            automatic = current.suggestsRepliesAutomatically
            automaticSelections = current.automaticSelections == true
            automaticScreens = current.automaticScreenshotsSince != nil
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func setSelections(_ enabled: Bool) {
        updateSuggestions { $0.automaticSelections = enabled }
    }

    private func setScreens(_ enabled: Bool) {
        updateSuggestions { $0.automaticScreenshotsSince = enabled && $0.suggestsRepliesAutomatically ? Date() : nil }
    }

    private func setAutomatic(_ enabled: Bool) {
        updateSuggestions { $0.setAutomaticReplies(enabled, pasteboardVersion: UIPasteboard.general.changeCount) }
    }
}

private func voiceLabel(_ key: String) -> String {
    NSLocalizedString(key, tableName: "Voice", comment: "")
}

private struct ShortcutRow: View {
    let evidence: EditMemory.ShortcutEvidence
    let forget: (EditMemory.ShortcutEvidence) -> Void
    @State private var confirmation: EditMemory.ShortcutEvidence?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("“\(evidence.spelling.from)” → “\(evidence.spelling.to)”")
                .font(Tour.meaning(18)).foregroundStyle(Quiet.clay)
            Text(String(format: voiceLabel("Learned from %lld different drafts."), evidence.distinctDrafts))
                .font(Quiet.text)
            HStack {
                Text(voiceLabel("Up to 90 days per edit")).font(Quiet.caption).foregroundStyle(Quiet.muted)
                Spacer()
                Button { confirmation = evidence } label: {
                    Text(voiceLabel("Forget")).font(Quiet.label).padding(.horizontal, 14)
                        .frame(minHeight: 44).background(Quiet.stone, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(format: voiceLabel("Forget “%@”"), evidence.spelling.to))
            }
        }
        .alert(voiceLabel("Forget this shortcut?"), isPresented: Binding(
            get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }
        ), presenting: confirmation) { snapshot in
            Button(voiceLabel("Keep edits"), role: .cancel) {}
            Button(String(format: voiceLabel("Delete %lld supporting edits"), snapshot.edits.count), role: .destructive) { forget(snapshot) }
        } message: { _ in
            Text(voiceLabel("Each supporting edit will be deleted in full. Other habits learned from those edits may change too."))
        }
    }
}

/// Show the pattern first. The exact before-and-after texts stay collapsed.
private struct EditHistory: View {
    let group: String
    let pairs: [EditMemory.Pair]
    let remove: (UUID) -> Void
    @State private var expanded = false

    var body: some View {
        let title = "\(group) · \(pairs.count) " + (pairs.count == 1 ? voiceLabel("edit") : voiceLabel("edits"))
        Button { expanded.toggle() } label: {
            HStack {
                Text(title).font(Quiet.action)
                Spacer()
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(Quiet.caption).accessibilityHidden(true)
            }
            .foregroundStyle(Quiet.deep).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(expanded ? voiceLabel("Expanded") : voiceLabel("Collapsed"))
        if expanded {
            ForEach(pairs) { pair in
                VStack(alignment: .leading, spacing: 5) {
                    Divider()
                    Text(voiceLabel(pair.source.rawValue.capitalized)).font(Quiet.caption).foregroundStyle(Quiet.muted)
                    Text(verbatim: pair.before).foregroundStyle(Quiet.muted)
                    Text(verbatim: pair.after).fontWeight(.medium)
                    Button(role: .destructive) { remove(pair.id) } label: {
                        Text(voiceLabel("Delete edit")).frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.borderless)
                }
                .padding(.vertical, 4)
            }
        }
    }
}

struct VoiceSettingsView: View {
    var examplesOnly = false
    let showLearningControls: () -> Void
    @State private var habits = TypingStyle()
    @State private var memory = EditMemory()
    @State private var forgetEdits = false
    @State private var forgetPractice = false
    @State private var practice = false
    @State private var erase = false
    @Environment(\.scenePhase) private var phase
    @State private var owner: Vault.CaptureContext?
    @State private var examples = ""
    @State private var deleteExamples = false
    @State private var saved = ""
    @State private var chats: [SavedChat] = []
    @State private var error: String?
    @State private var loaded = false

    @State private var showPreviews = false
    @State private var pendingUntil: Date?

    @FocusState private var editingExamples: Bool

    var body: some View {
        // Reserve the button's height as soon as the field gets focus.
        // Adding an overlay on the first keystroke can cover the last line.
        VStack(spacing: 0) {
            ScrollViewReader { reader in
                voiceContent
                    .onChange(of: editingExamples) { _, focused in
                        if focused { reader.scrollTo("voice.examples", anchor: .center) }
                    }
                    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                        if editingExamples { reader.scrollTo("voice.examples", anchor: .center) }
                    }
            }
            if loaded && (editingExamples || examples != saved) {
                VStack(spacing: 8) {
                    if let error { Text(error).font(Quiet.caption).foregroundStyle(.red) }
                    Button(voiceLabel("Save examples")) { save(examples) }
                        .buttonStyle(TourPill(teal: true))
                        .disabled(examples == saved)
                }
                .padding(.horizontal, 18).padding(.vertical, 10)
                .frame(maxWidth: 570)
            }
        }
        .background(Quiet.paper.ignoresSafeArea())
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $practice, onDismiss: refresh) { VoiceStudio() }
        .onAppear(perform: refresh)
        .onDisappear { showPreviews = false }
        .onChange(of: phase) { _, value in
            if value == .active { refresh() } else { showPreviews = false }
        }
    }

    private var voiceContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if examplesOnly {
                    Text(voiceLabel("Saved edits and examples")).companionTitle()
                    if let error { Text(error).font(Quiet.caption).foregroundStyle(.red) }
                    if !memory.pairs.isEmpty || memory.hasPractice {
                        CompanionSection(voiceLabel("Your edits")) { learnedVoice }
                    }
                } else {
                    QuietHeader(title: "What it knows",
                        detail: "Saved on this iPhone. Short style hints can go with requests for help. A saved chat is only used when you choose it.",
                        color: Quiet.peach)
                    if let error { Text(error).font(Quiet.caption).foregroundStyle(.red) }
                    screenshot
                    CompanionSection("How you write · in every chat") {
                        Button { practice = true } label: {
                            CompanionAction(title: "Practice a conversation")
                        }.buttonStyle(.plain).disabled(!loaded)
                        if loaded {
                            Divider()
                            learnedVoice
                            typingSummary
                            Button(action: showLearningControls) {
                                CompanionAction(title: "Learning controls", detail: learningSummary)
                            }.buttonStyle(.plain)
                        }
                    }
                    people
                }
                manualExamples
            }
            .padding(.horizontal, 18).padding(.bottom, 24)
            .frame(maxWidth: 570).frame(maxWidth: .infinity)
        }
        .foregroundStyle(Quiet.ink)
        .tint(Quiet.teal)
        .scrollDismissesKeyboard(.interactively)
    }

    private var learningSummary: String {
        switch (memory.enabled, habits.enabled) {
        case (true, true): "Learning from edits and typing"
        case (true, false): "Learning from edits only"
        case (false, true): "Learning from typing only"
        case (false, false): "Learning is off"
        }
    }

    private var screenshot: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Right now · gone in minutes").textCase(.uppercase).font(Quiet.kicker)
                .foregroundStyle(Quiet.muted).accessibilityAddTraits(.isHeader)
            NavigationLink(value: CompanionRoute.capture) {
                if let pendingUntil {
                    CompanionAction(title: "Screenshot ready",
                        detail: "Review or discard by \(pendingUntil.formatted(date: .omitted, time: .shortened)).")
                } else {
                    CompanionAction(title: "Capture a conversation",
                        detail: "Screenshots are read on this iPhone. Unused messages expire after 10 minutes.")
                }
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 4)
        .task(id: pendingUntil) {
            guard let pendingUntil else { return }
            do { try await Task.sleep(for: .seconds(max(0, pendingUntil.timeIntervalSinceNow) + 0.1)) }
            catch { return }
            refreshCapture()
        }
    }

    private func refreshCapture() {
        pendingUntil = (try? ChatCaptureInbox.latest())?.capturedAt.addingTimeInterval(ChatCapture.lifetime)
    }

    @ViewBuilder private var typingSummary: some View {
        if habits.samples > 0 {
            Divider()
            Text("Typing · \(habits.samples) observations · " + (habits.enabled ? "Active" : "Paused"))
                .font(Quiet.action)
            Text(habits.cues.isEmpty ? "Still getting to know your style." :
                habits.cues.map(\.rawValue).joined(separator: " · ")).font(Quiet.caption)
            Button("Erase typing habits", role: .destructive) { erase = true }
                .frame(minHeight: 44)
                .confirmationDialog("Erase habits and stop learning?", isPresented: $erase) {
                    Button("Erase habits", role: .destructive) { changeHabits { $0 = TypingStyle() } }
                } message: { Text("Your saved examples and chats stay as they are.") }
        }
    }

    private var people: some View {
        CompanionSection("People · until you forget them") {
            NavigationLink(value: CompanionRoute.conversations) {
                CompanionAction(title: "Saved conversations", detail: "Read, edit or forget a conversation")
            }.buttonStyle(.plain)
            if chats.isEmpty {
                Text("Save a conversation to add wording just for them. Each chat stays separate, even when two people share a name.")
                    .font(Quiet.caption).foregroundStyle(Quiet.muted)
            } else {
                Text("Choose a person to add examples. The keyboard only uses them when you pick that conversation.")
                    .font(Quiet.caption).foregroundStyle(Quiet.muted)
                Button(showPreviews ? "Hide last messages" : "Show last messages") { showPreviews.toggle() }
                    .font(Quiet.action).frame(minHeight: 44)
                ForEach(chats) { chat in
                    Divider()
                    NavigationLink {
                        if let owner { ChatVoiceView(chat: chat, owner: owner) }
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(chat.name).fontWeight(.medium)
                                if showPreviews, let last = chat.thread.turns.last {
                                    Text(last.text).lineLimit(1).font(Quiet.caption).foregroundStyle(Quiet.muted)
                                }
                            }
                            Spacer(minLength: 0)
                            let count = chat.wording?.count ?? 0
                            Text(count == 0 ? "Add examples" : count == 1 ? "1 example" : "\(count) examples")
                                .font(Quiet.label).foregroundStyle(Quiet.teal)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private var manualExamples: some View {
        CompanionSection(voiceLabel("Examples you added yourself")) {
            if loaded && saved.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(voiceLabel("What would you text back?")).font(Quiet.headline)
                    Text(voiceLabel("Noor asks “are you still coming tonight??” You’re exhausted. Write what you’d actually send, in any mix of languages."))
                        .font(Quiet.text).foregroundStyle(Quiet.muted)
                }
            }
            Text(voiceLabel("Saved examples can go to OpenAI with live replies and draft translations. Use wording that fits any chat. Add up to 40 messages, one per line. Leave out passwords and codes."))
                .font(Quiet.caption).foregroundStyle(Quiet.muted)
                .fixedSize(horizontal: false, vertical: true)
            TextField(voiceLabel("Your own wording"), text: $examples, axis: .vertical)
                .focused($editingExamples)
                .accessibilityIdentifier("voice.examples")
                .id("voice.examples")
                .lineLimit(3...8).textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(12).background(Quiet.paper, in: RoundedRectangle(cornerRadius: 12))
                .disabled(!loaded)
            if !saved.isEmpty && examples == saved {
                Button(voiceLabel("Delete my examples"), role: .destructive) { deleteExamples = true }
                    .frame(minHeight: 44)
                    .alert(voiceLabel("Delete the examples you added for every chat?"), isPresented: $deleteExamples) {
                        Button(voiceLabel("Delete examples"), role: .destructive) { save("") }
                        Button(voiceLabel("Keep examples"), role: .cancel) {}
                    } message: {
                        Text(voiceLabel("This leaves saved conversations, wording for individual people and automatic learning unchanged."))
                    }
            }
        }
    }

    @ViewBuilder private var learnedVoice: some View {
        if memory.pairs.isEmpty && !memory.hasPractice && habits.samples == 0 {
            Text("No writing patterns yet. You can turn on learning in My Bubbleprint.")
                .font(Quiet.text).foregroundStyle(Quiet.muted)
        }
        if memory.hasPracticePatterns {
            Text(voiceLabel("Practice · ") + (memory.practice.cues.isEmpty ? voiceLabel("Still learning") :
                memory.practice.cues.map(\.title).joined(separator: " · "))).font(Quiet.caption)
            if memory.hasPracticePreference {
                Text(voiceLabel("A practice choice can reinforce a pattern you already use in that language. A pick alone never saves a message."))
                    .font(Quiet.caption).accessibilityIdentifier("voice.preference.saved")
            }
        }
        if memory.hasPracticeEdits {
            Button(voiceLabel("Forget practice edits and patterns"), role: .destructive) { forgetPractice = true }
                .confirmationDialog(voiceLabel("Forget everything learned in practice?"), isPresented: $forgetPractice) {
                    Button(voiceLabel("Delete practice learning"), role: .destructive) { changeMemory { $0.removePractice() } }
                } message: {
                    Text(voiceLabel("This removes your practice edits, choices and patterns. Edits made in the keyboard stay saved."))
                }
        } else if memory.hasPracticePatterns {
            Button(voiceLabel("Forget practice patterns"), role: .destructive) { changeMemory { $0.removePractice() } }
        }
        let groups = Dictionary(grouping: memory.pairs, by: \.group)
        ForEach(groups.keys.sorted(), id: \.self) { name in
            if let pairs = groups[name], let example = pairs.first {
                Group {
                    if let preference = memory.reactionPreference(language: example.language, mixed: example.mixed) {
                        Label(preference == .noEmoji ? voiceLabel("Suggest fewer emoji") : voiceLabel("Use emoji when they fit"),
                              systemImage: "face.smiling")
                            .font(Tour.meaning(18)).foregroundStyle(Quiet.clay)
                        Text(voiceLabel("You changed emoji at the end of at least two different suggestions. This can guide replies and Rewrite."))
                            .font(Quiet.caption).foregroundStyle(.secondary)
                    }
                    let shortcuts = memory.shortcutEvidence(language: example.language, mixed: example.mixed)
                    ForEach(shortcuts, id: \.spelling.from) { shortcut in
                        ShortcutRow(evidence: shortcut) { snapshot in
                            var removed = false
                            changeMemory {
                                removed = $0.forget(snapshot, language: example.language, mixed: example.mixed)
                            }
                            if error == nil && !removed {
                                error = voiceLabel("Your edits changed. Check the updated list before trying again.")
                            }
                        }
                    }
                    EditHistory(group: example.mixed ? name : example.language.displayName, pairs: pairs) { id in
                        changeMemory { $0.remove(id) }
                    }
                    Divider()
                }
            }
        }
        if !memory.pairs.isEmpty || memory.hasPractice || habits.samples > 0 {
            Button(voiceLabel("Forget all automatic learning"), role: .destructive) { forgetEdits = true }
                .confirmationDialog(voiceLabel("Forget edits, practice patterns and typing habits?"), isPresented: $forgetEdits) {
                    Button(voiceLabel("Forget and stop learning"), role: .destructive) {
                        guard let owner else { return }
                        do {
                            memory = try EditMemory.update(owner: owner) { $0 = EditMemory() }
                            habits = try TypingStyle.update(owner: owner) { $0 = TypingStyle() }
                            error = nil
                        } catch { self.error = error.localizedDescription }
                    }
                } message: { Text(voiceLabel("Examples you added and saved chats stay separate.")) }
        }
    }

    private func changeMemory(_ change: (inout EditMemory) -> Void) {
        guard let owner else { return }
        do { memory = try EditMemory.update(owner: owner, change); error = nil }
        catch { self.error = error.localizedDescription }
    }

    private func changeHabits(_ change: (inout TypingStyle) -> Void) {
        guard let owner else { return }
        do { habits = try TypingStyle.update(owner: owner, change); error = nil }
        catch { self.error = error.localizedDescription }
    }

    private func refresh() {
        refreshCapture()
        do {
            let context = try Vault.captureContext()
            try context.withCurrent {
                habits = try TypingStyle.load()
                memory = try EditMemory.load()
                // A second editor can remove examples under the same profile.
                // Keep an unsaved draft only while its stored baseline is current.
                let current = try Vault.load().myTexts
                if !loaded || owner != context || saved != current {
                    deleteExamples = false
                    examples = current
                    saved = current
                    owner = context
                    loaded = true
                }
                chats = try SavedChatStore.keychain.list()
            }
            do {
                _ = try VoiceLearning.generalExamples(saved)
                error = nil
            } catch {
                self.error = voiceLabel("Examples across all chats are paused. ") + error.localizedDescription
            }
        } catch {
            owner = nil
            loaded = false
            habits = TypingStyle()
            memory = EditMemory()
            examples = ""
            saved = ""
            chats = []
            self.error = error.localizedDescription
        }
    }

    private func save(_ examples: String) {
        guard let owner else { return }
        do {
            guard examples.split(maxSplits: 40, whereSeparator: \.isNewline).count <= 40 else {
                throw TranslateIssue(voiceLabel("Keep up to 40 examples, one per line."))
            }
            _ = try VoiceLearning.generalExamples(examples)
            try owner.withCurrent {
                var preferences = try Vault.load()
                guard preferences.myTexts == saved else {
                    throw TranslateIssue(voiceLabel("Your examples changed. Check the latest wording before saving."))
                }
                preferences.myTexts = examples
                try Vault.save(preferences)
            }
            editingExamples = false
            self.examples = examples
            saved = examples
            error = nil
        } catch {
            refresh()
            self.error = error.localizedDescription
        }
    }
}

struct ChatVoiceView: View {
    @State private var chat: SavedChat
    @State private var message = ""
    @State private var error: String?
    private let store = SavedChatStore.keychain

    private let owner: Vault.CaptureContext

    init(chat: SavedChat, owner: Vault.CaptureContext) {
        _chat = State(initialValue: chat)
        self.owner = owner
    }

    private var cleaned: String { message.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                #if NEXTBUBBLE_HOSTED
                ChatAudiencePicker(chat: chat, owner: owner) { chat = $0 }
                #endif
                Picker("Address them as", selection: Binding(
                    get: { chat.addressForm },
                    set: { value in
                        do {
                            chat = try owner.withCurrent { try store.setAddressForm(value, in: chat) }
                            error = nil
                        } catch { self.error = error.localizedDescription }
                    }
                )) {
                    Text("No preference").tag(SavedChat.AddressForm?.none)
                    ForEach(SavedChat.AddressForm.allCases, id: \.rawValue) { form in
                        Text(form.label).tag(Optional(form))
                    }
                }
                Text("For languages with different forms of “you”. Used only when you choose this chat.")
                    .font(Quiet.caption).foregroundStyle(.secondary)
                TextField("Something you’d say to \(chat.name)", text: $message, axis: .vertical)
                    .lineLimit(2...5).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Add example", action: add).disabled(!(1...600).contains(cleaned.count))
            } header: {
                Text("How you text \(chat.name)")
            } footer: {
                Text(cleaned.count > 600 ? "Use up to 600 characters." :
                    "Only used when you choose this conversation. The latest eight examples can go to OpenAI with a reply request.")
            }
            if let error { Text(error).font(Quiet.caption).foregroundStyle(.red) }
            if let examples = chat.wording, !examples.isEmpty {
                Section {
                    ForEach(examples.reversed()) { example in
                        HStack(spacing: 12) {
                            Text(example.text)
                            Spacer()
                            Button(role: .destructive) { forget(example) } label: {
                                Image(systemName: "trash").frame(minWidth: 36, minHeight: 36)
                            }.buttonStyle(.borderless).accessibilityLabel("Forget example \(example.text)")
                        }
                    }
                } header: { Text("Remembered wording") } footer: {
                    Text("Keeps the last 24 examples. Removing an example leaves the conversation unchanged.")
                }
            }
        }
        .scrollContentBackground(.hidden).background(Quiet.paper)
        .navigationTitle("How you write to them").navigationBarTitleDisplayMode(.inline)
    }

    private func add() {
        do {
            chat = try owner.withCurrent {
                try store.remember(.init(id: UUID(), text: VoiceLearning.checkedWording(cleaned)), in: chat.id)
            }
            message = ""
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func forget(_ example: SavedChat.Wording) {
        do {
            chat = try owner.withCurrent { try store.forget(example.id, in: chat.id) }
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}

struct CompanionPrivacyView: View {
    let showVoice: () -> Void
    #if NEXTBUBBLE_HOSTED
    @Environment(\.scenePhase) private var phase
    @State private var sharing: Sharing?

    private enum Sharing {
        case off
        case allowed(AutomaticSources)
        case unavailable
    }

    private func refreshSharing() {
        do {
            let context = try Vault.captureContext()
            sharing = try context.withCurrent {
                guard context.consent else { return Sharing.off }
                return .allowed(AutomaticSources(try Vault.load()))
            }
        } catch { sharing = .unavailable }
    }

    @ViewBuilder private var sharingSummary: some View {
        switch sharing {
        case .off:
            detail(String(localized: "Live replies are off", table: "Data"), String(localized: "Practice works offline. You can turn on live replies in Account & plan after signing in.", table: "Data"))
        case .allowed(let sources):
            detail(String(localized: "Live replies allowed", table: "Data"), sources.description)
        case .unavailable:
            detail(String(localized: "Can’t check sharing", table: "Data"), String(localized: "Check Account & plan before using live replies.", table: "Data"))
        case nil:
            ProgressView()
        }
    }
    #endif

    @AppStorage(CrashDiagnostics.consentKey) private var shareCrashes = false
    @AppStorage(UsageAnalytics.consentKey) private var shareUsage = false
    @State private var countsShared = false
    @State private var counts: LocalMetrics?
    @State private var hasLegacyData = false
    @State private var confirmDelete = false
    @State private var error: String?

    var body: some View {
        Form {
            #if NEXTBUBBLE_HOSTED
            Section {
                sharingSummary
            }
            .onAppear { refreshSharing() }
            .onChange(of: phase) { _, value in
                if value == .active { refreshSharing() } else { sharing = nil }
            }
            #endif
            #if NEXTBUBBLE_HOSTED
            Section {
                DisclosureGroup(String(localized: "What NextBubble keeps", table: "Data")) {
                    detail(String(localized: "Sign-in attempts", table: "Data"), String(localized: "To limit repeated attempts, we count requests by network address. The counter uses a code that changes every minute. Cleanup normally removes old counters within 10 minutes.", table: "Data"))
                    detail(String(localized: "Free practice", table: "Data"), String(localized: "Apple verifies the app. Our service keeps a public key, app build and counter for 30 days after the last accepted request. Coded usage counts last 30 days per installation and two days per network. These records are separate from your account and never go to OpenAI.", table: "Data"))
                    detail(String(localized: "Daily allowance", table: "Data"), String(localized: "We keep the time, type and status of each request with your account ID until cleanup after 48 hours. These records exclude your messages. Daily totals across all accounts last about a month.", table: "Data"))
                    detail(String(localized: "Your account", table: "Data"), String(localized: "We keep a coded account ID and an encrypted Apple token. Deleting your account removes your usage records. The token and a coded ID can stay until Apple disconnects or cleanup runs after seven days of retries. Backups can last longer.", table: "Data"))
                }
            }
            #endif
            Section(String(localized: "What goes to OpenAI", table: "Data")) {
                #if NEXTBUBBLE_HOSTED
                detail(String(localized: "Replies", table: "Data"), String(localized: "Our service passes the selected messages and relevant writing examples to OpenAI. Asking for guidance sends that context again.", table: "Data"))
                #else
                detail(String(localized: "Replies", table: "Data"), String(localized: "OpenAI receives the selected messages and relevant writing examples. Asking for guidance sends that context again.", table: "Data"))
                detail(String(localized: "Automatic help", table: "Data"), String(localized: "AI help can send new copies, paused drafts, selected text and text from screenshots you share. Turn it off in Account.", table: "Data"))
                #endif
                #if NEXTBUBBLE_HOSTED
                detail(String(localized: "Learn with OpenAI"), String(localized: "Learn with OpenAI keeps your writing and edits on this iPhone. Up to 200 selected samples, including unsent drafts, can go to OpenAI daily to update your Bubbleprint."))
                #else
                detail(String(localized: "Writing style", table: "Data"), String(localized: "With learning on, replies and Rewrite can include style hints like lowercase starts. Saved edits stay on this iPhone. Examples you add manually can go to OpenAI.", table: "Data"))
                #endif
                detail(String(localized: "Practice", table: "Data"), String(localized: "If you choose OpenAI for Maya, it receives the practice scene and messages. Offline practice stays on this iPhone.", table: "Data"))
                detail(String(localized: "Drafts", table: "Data"), String(localized: "Translate and Rewrite use the words you highlight. Without a selection, they use the part of the current line the keyboard can see before the cursor.", table: "Data"))
                Link(String(localized: "OpenAI API data controls", table: "Data"), destination: URL(string: "https://developers.openai.com/api/docs/guides/your-data")!)
            }
            Section {
                Toggle(String(localized: "Share crash reports", table: "Data"), isOn: $shareCrashes)
                    .disabled(!CrashDiagnostics.configured)
                    .onChange(of: shareCrashes) { _, _ in CrashDiagnostics.update() }
                Toggle(String(localized: "Share app usage", table: "Data"), isOn: $shareUsage)
                    .disabled(!UsageAnalytics.shared.configured)
                    .onChange(of: shareUsage) { _, value in UsageAnalytics.shared.setEnabled(value) }
                if !CrashDiagnostics.configured && !UsageAnalytics.shared.configured {
                    Text(String(localized: "Remote diagnostics are not configured in this build.", table: "Data")).font(Quiet.caption)
                }
            } header: {
                Text(String(localized: "Help improve NextBubble", table: "Data"))
            } footer: {
                Text(String(localized: "Optional. Sentry receives crash stacks and app/device diagnostics and may derive approximate location from the connection. TelemetryDeck receives app opens, setup steps and a random analytics identifier, separate from your account. Neither receives messages, drafts, screenshots or clipboard contents. Turning sharing off stops new reports. The provider keeps reports already sent.", table: "Data"))
            }
            Section(String(localized: "On this iPhone", table: "Data")) {
                detail(String(localized: "Screenshots", table: "Data"), String(localized: "NextBubble reads the image on your device. The extracted text is available for review for up to 10 minutes. Only messages you include are used for replies.", table: "Data"))
                detail(String(localized: "Learn from my activity", table: "Data"), String(localized: "When enabled, typing contributes pattern counts. NextBubble also keeps up to 40 suggestions with your edits for up to 90 days, even if unsent. Pause or delete in How you text.", table: "Data"))
                detail(String(localized: "Saved conversations", table: "Data"), String(localized: "Choose a saved chat to use its earlier messages and wording. Deleting the chat removes its examples too.", table: "Data"))
                NavigationLink(String(localized: "Manage saved conversations", table: "Data"), value: CompanionRoute.conversations)
                Button(action: showVoice) {
                    HStack {
                        Text("My Bubbleprint")
                        Spacer()
                        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Section {
                Toggle(String(localized: "Measure replies on this iPhone", table: "Data"), isOn: Binding(get: { counts != nil }, set: { enabled in
                    updateMetrics { try LocalMetrics.setEnabled(enabled) }
                }))
                if let counts {
                    if let seconds = counts.averageReplySeconds {
                        LabeledContent(String(localized: "Average request time", table: "Data"), value: String(format: "%.2f s", locale: Locale.current, seconds))
                    }
                    if let timing = counts.automaticTiming, timing.count > 0 {
                        LabeledContent(String(localized: "Automatic suggestions", table: "Data"), value: String(timing.count))
                        LabeledContent(String(localized: "Ready within 2 seconds", table: "Data"), value: String(localized: "\(timing.withinTwoSeconds) of \(timing.count)", table: "Data"))
                        if let median = timing.percentile(50), let slow = timing.percentile(95) {
                            LabeledContent(String(localized: "Median wait", table: "Data"), value: median)
                            LabeledContent(String(localized: "95th percentile", table: "Data"), value: slow)
                        }
                    }
                    LabeledContent(String(localized: "Reply requests", table: "Data"), value: String(counts.replyRequests))
                    LabeledContent(String(localized: "Guidance requests", table: "Data"), value: String(counts.guidanceRequests))
                    LabeledContent(String(localized: "Language previews", table: "Data"), value: String(counts.translationRequests))
                    LabeledContent(String(localized: "Inserted", table: "Data"), value: String(counts.inserted))
                    LabeledContent(String(localized: "Edited after insertion", table: "Data"), value: String(counts.edited))
                    LabeledContent(String(localized: "Replies with no observed edit", table: "Data"), value: String(counts.uneditedInsertions))
                    LabeledContent(String(localized: "Small edits", table: "Data"), value: String(counts.smallEdits))
                    LabeledContent(String(localized: "Larger rewrites", table: "Data"), value: String(counts.substantialEdits))
                    LabeledContent(String(localized: "Translation edits", table: "Data"), value: String(counts.translationCorrections))
                    LabeledContent(String(localized: "Rewrite edits", table: "Data"), value: String(counts.polishCorrections))
                    LabeledContent(String(localized: "Days with requests", table: "Data"), value: String(counts.activeDays))
                    LabeledContent(String(localized: "Dismissed", table: "Data"), value: String(counts.dismissed))
                    if shareUsage && UsageAnalytics.shared.configured {
                        Button(countsShared ? String(localized: "Counts submitted", table: "Data") : String(localized: "Share these three counts", table: "Data")) {
                            UsageAnalytics.shared.shareCounts(inserted: counts.inserted, edited: counts.edited,
                                requests: counts.replyRequests + counts.guidanceRequests + counts.translationRequests)
                            countsShared = true
                        }.disabled(countsShared)
                        Text(String(localized: "Sends only totals for requests, insertions and observed edits to TelemetryDeck. Delivery requires a connection. No timing or text is included.", table: "Data")).font(Quiet.caption)
                    }
                    Button(String(localized: "Reset counts", table: "Data")) { updateMetrics { try LocalMetrics.reset() } }
                }
            } footer: {
                Text(String(localized: "Timings cover successful suggestions only. Automatic waits start when the keyboard notices a copy, including paste permission. They exclude switching keyboards. Counts and timings stay here unless you tap to share the three totals. No messages, names or send activity are recorded. Turning this off erases the counts.", table: "Data"))
            }
            if hasLegacyData {
                Section {
                    Button(String(localized: "Delete older voice data", table: "Data"), role: .destructive) { confirmDelete = true }
                } footer: {
                    Text(String(localized: "An earlier version kept text when the draft cleared. Those records stay unused and can be removed separately.", table: "Data"))
                }
            }
            if let error { Text(error).font(Quiet.caption).foregroundStyle(.red) }
        }
        .scrollContentBackground(.hidden).background(Quiet.paper)
        .navigationTitle(String(localized: "Privacy and data", table: "Data")).navigationBarTitleDisplayMode(.inline)
        .onAppear {
            updateMetrics {}
            do { hasLegacyData = try VoiceLearning.hasLegacyData() }
            catch { self.error = error.localizedDescription }
        }
        .confirmationDialog(String(localized: "Delete older voice data from this iPhone?", table: "Data"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(String(localized: "Delete older voice data", table: "Data"), role: .destructive) {
                do {
                    try VoiceLearning.forgetLegacyData()
                    hasLegacyData = false
                    error = nil
                } catch { self.error = error.localizedDescription }
            }
        }
    }

    private func updateMetrics(_ change: () throws -> Void) {
        do { try change(); counts = try LocalMetrics.load(); error = nil }
        catch { self.error = error.localizedDescription }
    }

    private func detail(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(Quiet.headline)
            Text(body).font(Quiet.text).foregroundStyle(.secondary)
        }.padding(.vertical, 4)
    }
}

#if !NEXTBUBBLE_HOSTED
struct DeveloperConnectionView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft = Preferences()
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        Form {
            Section {
                SecureField("OpenAI API key", text: $draft.apiKey)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Link("Manage OpenAI API keys", destination: URL(string: "https://platform.openai.com/api-keys")!)
            } header: {
                Text("AI connection")
            } footer: {
                Text("The sample is available without a connection. This setting connects the development build for live replies.")
            }
            Section {
                LabeledContent("Replies") {
                    TextField("Model ID", text: $draft.model)
                }
                LabeledContent("Guidance") {
                    TextField("Model ID", text: $draft.plannerModel)
                }
                Button("Use recommended models") {
                    draft.model = Preferences.defaultModel
                    draft.plannerModel = Preferences.defaultPlannerModel
                    draft.thinkFirst = nil
                }
            } header: {
                Text("Developer models")
            } footer: {
                Text(draft.plansReplies
                     ? "Your custom setup plans replies with the guidance model, then writes them with the reply model. Translations use the reply model."
                     : "Replies use one request. Translation streams separately when needed. Help me think it through sends the same selected context to the guidance model.")
            }
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            if let error { Text(error).font(Quiet.caption).foregroundStyle(.red) }
        }
        .navigationTitle("AI connection").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save).disabled(!loaded)
            }
        }
        .task {
            guard !loaded else { return }
            do { draft = try Vault.load(); loaded = true }
            catch { self.error = error.localizedDescription }
        }
    }

    private func save() {
        do {
            var current = try Vault.load()
            current.apiKey = draft.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            current.thinkFirst = draft.thinkFirst
            current.model = draft.modelName
            current.plannerModel = draft.plannerModelName
            try Vault.save(current)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
#endif
