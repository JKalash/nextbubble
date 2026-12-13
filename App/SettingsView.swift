import SwiftUI

struct SettingsView: View {
    @Environment(\.openURL) private var openURL
    @State private var automatic = false
    @State private var automaticScreens = false
    @State private var automaticSelections = false
    @State private var settingsOwner: Vault.CaptureContext?
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Toggle("Automatic suggestions", isOn: Binding(get: { automatic }, set: setAutomatic))
                    .disabled(!loaded)
            } footer: {
                Text(automatic
                     ? "While the keyboard is open, new copies go to OpenAI for replies. In chats in another language, drafts can also go to OpenAI for translation as you type."
                     : "Tap Paste or confirm a screenshot to ask for a reply. When enabled, the keyboard sends new copies to OpenAI for replies and can send drafts for translation.")
            }
            if automatic {
                Section {
                    Button("Open iOS Settings", systemImage: "arrow.up.right") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                } header: {
                    Text("Paste permission")
                } footer: {
                    Text(PastePermissionHelp.instructions)
                }
                Section {
                    Toggle("Suggest from clear screenshots", isOn: Binding(get: { automaticScreens }, set: setScreens))
                } footer: {
                    Text("After you share to NextBubble and choose Use in keyboard, clearly recognized messages can go to OpenAI when you open an empty draft. You’ll review uncertain speakers and possible saved chats first.")
                }
            }
            Section {
                Toggle("Help with highlighted text", isOn: Binding(get: { automaticSelections }, set: setSelections))
                    .disabled(!loaded)
            } footer: {
                Text(automaticSelections
                     ? "While this keyboard is open, highlighting text in another recognized language sends it to OpenAI for translation and reply ideas. You choose what to replace."
                     : "Highlight text in the message box to translate or polish it with a tap. Turn this on to send foreign-language selections to OpenAI automatically for translation and reply ideas.")
            }
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            Section {
                row("Your voice", "waveform", .voice)
                row("Saved conversations", "bookmark", .conversations)
                row("Privacy and data", "hand.raised", .privacy)
            }
            Section("Keyboard") {
                row("Set up the keyboard", "keyboard", .setup)
                if #available(iOS 18.0, *) { row("Back Tap shortcut", "bolt", .shortcut) }
                row("Replay the tour", "play.circle", .demo)
            }
            #if NEXTBUBBLE_HOSTED
            Section { row("Account and allowance", "person.crop.circle", .connection) }
            #else
            Section {
                row("AI connection", "key", .connection)
            } header: {
                Text("Development build")
            } footer: {
                if let sha = Bundle.main.object(forInfoDictionaryKey: "NBSourceRevision") as? String,
                   sha.count == 40, sha.allSatisfy(\.isHexDigit),
                   let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String {
                    Text("Build \(build) · \(String(sha.prefix(12)))")
                        .monospacedDigit()
                        .textSelection(.enabled)
                        .accessibilityLabel("Build \(build), commit \(String(sha.prefix(12)))")
                }
            }
            #endif
        }
        .scrollContentBackground(.hidden).background(Style.paper)
        .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            do {
                let context = try Vault.captureContext()
                let prefs = try context.withCurrent { try Vault.load() }
                settingsOwner = context
                automaticSelections = prefs.automaticSelections == true
                automatic = prefs.suggestsRepliesAutomatically
                automaticScreens = prefs.automaticScreenshotsSince != nil
                loaded = true
                error = nil
            } catch { loaded = false; self.error = error.localizedDescription }
        }
    }

    private func row(_ title: String, _ symbol: String, _ route: CompanionRoute) -> some View {
        NavigationLink(value: route) { Label(title, systemImage: symbol) }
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

private struct ShortcutRow: View {
    let evidence: EditMemory.ShortcutEvidence
    let forget: (EditMemory.ShortcutEvidence) -> Void
    @State private var confirmation: EditMemory.ShortcutEvidence?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(evidence.spelling.from) → \(evidence.spelling.to)").font(.headline)
            Text("Learned from \(evidence.distinctDrafts) different drafts.")
                .font(.footnote).foregroundStyle(.secondary)
            Button(role: .destructive) {
                confirmation = evidence
            } label: {
                Text("Forget “\(evidence.spelling.to)”").frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.borderless)
        }
        .alert("Forget this shortcut?", isPresented: Binding(
            get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }
        ), presenting: confirmation) { snapshot in
            Button("Keep edits", role: .cancel) {}
            Button("Delete \(snapshot.edits.count) supporting edits", role: .destructive) { forget(snapshot) }
        } message: { _ in
            Text("Each supporting edit will be deleted in full. Other habits learned from those edits may change too.")
        }
    }
}

struct VoiceSettingsView: View {
    @State private var habits = TypingStyle()
    @State private var memory = EditMemory()
    @State private var forgetEdits = false
    @State private var forgetPractice = false
    @State private var practice = false
    @State private var erase = false
    @Environment(\.scenePhase) private var phase
    @State private var owner: Vault.CaptureContext?
    @State private var examples = ""
    @State private var saved = ""
    @State private var chats: [SavedChat] = []
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        Form {
            Section {
                Button { practice = true } label: {
                    Label("Practice a conversation", systemImage: "bubble.left.and.text.bubble.right")
                }.disabled(!loaded)
                Toggle("Learn from my edits", isOn: Binding(
                    get: { memory.enabled }, set: { active in changeMemory { $0.setEnabled(active) } }
                )).disabled(!loaded).accessibilityIdentifier("voice.edits")
                Text("Keep up to 40 suggestions and your edits on this iPhone for up to 90 days, even if unsent. Style hints from these edits can go to OpenAI for replies and Polish. Turn off to pause learning and use.").font(.footnote).foregroundStyle(.secondary)
                learnedVoice
            }
            Section {
                Toggle("Learn from my typing", isOn: Binding(
                    get: { habits.enabled },
                    set: { enabled in changeHabits { $0.setEnabled(enabled) } }
                )).disabled(!loaded).accessibilityIdentifier("voice.learning")
                if habits.samples > 0 {
                    Text("\(habits.samples) observations · " + (habits.enabled ? "Active" : "Paused"))
                    Text(habits.cues.isEmpty ? "Still getting to know your style." :
                         habits.cues.map(\.rawValue).joined(separator: " · ")).font(.footnote)
                    Button("Erase typing habits", role: .destructive) { erase = true }
                        .confirmationDialog("Erase habits and stop learning?", isPresented: $erase) {
                            Button("Erase habits", role: .destructive) { changeHabits { $0 = TypingStyle() } }
                        } message: { Text("Your saved examples and chats stay as they are.") }
                }
            } footer: {
                Text("With Full Access, NextBubble can count patterns in what you type and correct, even if you don’t send it. Only counts are saved on this device for this profile. Active hints like “short phrasing” go with AI writing requests. Pause to stop learning and using hints.")
            }
            Section {
                if chats.isEmpty {
                    NavigationLink(value: CompanionRoute.capture) {
                        Label("Capture a conversation", systemImage: "viewfinder")
                    }
                }
                ForEach(chats) { chat in
                    NavigationLink {
                        if let owner { ChatVoiceView(chat: chat, owner: owner) }
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(chat.name).fontWeight(.medium)
                                if let last = chat.thread.turns.last {
                                    Text(last.text).lineLimit(1).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                            let count = chat.wording?.count ?? 0
                            Text(count == 0 ? "Add examples" : count == 1 ? "1 example" : "\(count) examples")
                                .font(.footnote.weight(.medium)).foregroundStyle(Style.accent)
                        }
                    }
                }
            } header: {
                Text("For one conversation")
            } footer: {
                Text(chats.isEmpty
                     ? "Save a conversation to give it its own examples. You can sound different with friends, family and colleagues."
                     : "Choose a chat to add examples. You can also edit a suggestion on the keyboard and tap Remember when using a saved chat.")
            }
            Section {
                if loaded && saved.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("What would you text back?").font(.headline)
                        Text("Noor asks “are you still coming tonight??” You’re exhausted. Write what you’d actually send, in any mix of languages.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                TextField("Your own wording", text: $examples, axis: .vertical)
                    .accessibilityIdentifier("voice.examples")
                    .lineLimit(3...8).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .disabled(!loaded)
                if examples != saved { Button("Save examples", action: save) }
            } header: {
                Text("Across all chats")
            } footer: {
                Text("Only save words you’d use across chats. Use one message per line. Up to 40 saved examples can go to OpenAI with live replies and draft translations. Leave out passwords and codes.")
            }
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
        }
        .scrollContentBackground(.hidden).background(Style.paper)
        .navigationTitle("Your voice").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $practice, onDismiss: refresh) { VoiceStudio() }
        .onAppear(perform: refresh)
        .onChange(of: phase) { _, value in if value == .active { refresh() } }
    }

    @ViewBuilder private var learnedVoice: some View {
        if memory.hasPracticePatterns {
            Text("Practice · " + (memory.practice.cues.isEmpty ? "Still learning" :
                memory.practice.cues.map(\.rawValue).joined(separator: " · "))).font(.footnote)
            if memory.hasPracticePreference {
                Text("A practice choice can reinforce a pattern you already use in that language. A pick alone never saves a message.")
                    .font(.footnote).accessibilityIdentifier("voice.preference.saved")
            }
        }
        if memory.hasPracticeEdits {
            Button("Forget practice edits and patterns", role: .destructive) { forgetPractice = true }
                .confirmationDialog("Forget everything learned in practice?", isPresented: $forgetPractice) {
                    Button("Delete practice learning", role: .destructive) { changeMemory { $0.removePractice() } }
                } message: {
                    Text("This removes your practice edits, choices and patterns. Edits made in the keyboard stay saved.")
                }
        } else if memory.hasPracticePatterns {
            Button("Forget practice patterns", role: .destructive) { changeMemory { $0.removePractice() } }
        }
        let groups = Dictionary(grouping: memory.pairs, by: \.group)
        ForEach(groups.keys.sorted(), id: \.self) { name in
            if let pairs = groups[name], let example = pairs.first {
                DisclosureGroup("\(name) · \(pairs.count) " + (pairs.count == 1 ? "edit" : "edits")) {
                    if let preference = memory.reactionPreference(language: example.language, mixed: example.mixed) {
                        Label(preference == .noEmoji ? "Suggest fewer emoji" : "Use emoji when they fit",
                              systemImage: "face.smiling")
                            .font(.subheadline.weight(.semibold))
                        Text("You changed emoji at the end of at least two different suggestions. This can guide replies and Polish.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    let shortcuts = memory.shortcutEvidence(language: example.language, mixed: example.mixed)
                    ForEach(shortcuts, id: \.spelling.from) { shortcut in
                        ShortcutRow(evidence: shortcut) { snapshot in
                            var removed = false
                            changeMemory {
                                removed = $0.forget(snapshot, language: example.language, mixed: example.mixed)
                            }
                            if error == nil && !removed {
                                error = "Your edits changed. Check the updated list before trying again."
                            }
                        }
                    }
                    ForEach(pairs) { pair in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(pair.source.rawValue.capitalized).font(.caption).foregroundStyle(.secondary)
                            Text(verbatim: pair.before).foregroundStyle(.secondary)
                            Text(verbatim: pair.after).fontWeight(.medium)
                            Button("Delete edit", role: .destructive) {
                                changeMemory { $0.remove(pair.id) }
                            }.buttonStyle(.borderless)
                        }.padding(.vertical, 4)
                    }
                }
            }
        }
        if !memory.pairs.isEmpty || memory.hasPractice || habits.samples > 0 {
            Button("Forget all automatic learning", role: .destructive) { forgetEdits = true }
                .confirmationDialog("Forget edits, practice patterns and typing habits?", isPresented: $forgetEdits) {
                    Button("Forget and stop learning", role: .destructive) {
                        guard let owner else { return }
                        do {
                            memory = try EditMemory.update(owner: owner) { $0 = EditMemory() }
                            habits = try TypingStyle.update(owner: owner) { $0 = TypingStyle() }
                            error = nil
                        } catch { self.error = error.localizedDescription }
                    }
                } message: { Text("Examples you added and saved chats stay separate.") }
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
        do {
            let context = try Vault.captureContext()
            try context.withCurrent {
                habits = try TypingStyle.load()
                memory = try EditMemory.load()
                if !loaded || owner != context {
                    examples = try Vault.load().myTexts
                    saved = examples
                    owner = context
                    loaded = true
                }
                chats = try SavedChatStore.keychain.list()
            }
            do {
                _ = try VoiceLearning.generalExamples(saved)
                error = nil
            } catch {
                self.error = "Examples across all chats are paused. " + error.localizedDescription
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

    private func save() {
        guard let owner else { return }
        do {
            guard examples.split(maxSplits: 40, whereSeparator: \.isNewline).count <= 40 else {
                throw TranslateIssue("Keep up to 40 examples, one per line.")
            }
            _ = try VoiceLearning.generalExamples(examples)
            try owner.withCurrent {
                var preferences = try Vault.load()
                preferences.myTexts = examples
                try Vault.save(preferences)
            }
            saved = examples
            error = nil
        } catch {
            if (try? Vault.captureContext()) != owner { refresh() }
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
                    .font(.footnote).foregroundStyle(.secondary)
                TextField("Something you’d say to \(chat.name)", text: $message, axis: .vertical)
                    .lineLimit(2...5).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Add example", action: add).disabled(!(1...600).contains(cleaned.count))
            } header: {
                Text("How you text \(chat.name)")
            } footer: {
                Text(cleaned.count > 600 ? "Use up to 600 characters." :
                    "Only used when you choose this conversation. The latest eight examples can go to OpenAI with a reply request.")
            }
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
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
        .scrollContentBackground(.hidden).background(Style.paper)
        .navigationTitle("Your voice").navigationBarTitleDisplayMode(.inline)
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
            detail("Live replies are off", "Practice works offline. You can turn on live replies in Account and allowance after signing in.")
        case .allowed(let sources):
            detail("Live replies allowed", sources.description)
        case .unavailable:
            detail("Can’t check sharing", "Check Account and allowance before using live replies.")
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
            Section("What goes to OpenAI") {
                #if NEXTBUBBLE_HOSTED
                detail("Replies", "Our service passes the selected messages and relevant writing examples to OpenAI. Asking for guidance sends that context again.")
                #else
                detail("Replies", "OpenAI receives the selected messages and relevant writing examples. Asking for guidance sends that context again.")
                detail("Automatic help", "If you enable it, copies and paused drafts in another language can be sent while the keyboard is open. Highlighted text and shared screenshots have separate switches.")
                #endif
                detail("Writing style", "With learning on, replies and Polish can include style hints like lowercase starts. Saved edits stay on this iPhone. Examples you add manually can go to OpenAI.")
                detail("Practice", "Starting live practice shares your scene, messages, requests for help and style hints. Your optional rewrite at the end stays on this iPhone.")
                detail("Drafts", "Translate and Polish use the words you highlight. Without a selection, they use the part of the current line the keyboard can see before the cursor.")
                Link("OpenAI API data controls", destination: URL(string: "https://developers.openai.com/api/docs/guides/your-data")!)
            }
            #if NEXTBUBBLE_HOSTED
            Section {
                DisclosureGroup("What NextBubble keeps") {
                    detail("Sign-in attempts", "To limit repeated attempts, we count requests by network address. The counter uses a code that changes every minute. Cleanup normally removes old counters within 10 minutes.")
                    detail("Free practice", "Apple verifies the app. Our service keeps a public key, app build and counter for 30 days after the last accepted request. Coded usage counts last 30 days per installation and two days per network. These records are separate from your account and never go to OpenAI.")
                    detail("Daily allowance", "We keep the time, type and status of each request with your account ID until cleanup after 48 hours. These records exclude your messages. Daily totals across all accounts last about a month.")
                    detail("Your account", "We keep a coded account ID and an encrypted Apple token. Deleting your account removes your usage records. The token and a coded ID can stay until Apple disconnects or cleanup runs after seven days of retries. Backups can last longer.")
                }
            }
            #endif
            Section {
                Toggle("Share crash reports", isOn: $shareCrashes)
                    .disabled(!CrashDiagnostics.configured)
                    .onChange(of: shareCrashes) { _, _ in CrashDiagnostics.update() }
                Toggle("Share app usage", isOn: $shareUsage)
                    .disabled(!UsageAnalytics.shared.configured)
                    .onChange(of: shareUsage) { _, value in UsageAnalytics.shared.setEnabled(value) }
                if !CrashDiagnostics.configured && !UsageAnalytics.shared.configured {
                    Text("Remote diagnostics are not configured in this build.").font(.footnote)
                }
            } header: {
                Text("Help improve NextBubble")
            } footer: {
                Text("Optional. You can also enable these during setup. Sentry receives crash stacks and app/device diagnostics and may derive approximate location from the connection. TelemetryDeck receives app opens, setup steps and a random analytics identifier, separate from your account. Neither receives messages, drafts, screenshots or clipboard contents. Turning sharing off stops new reports; reports already sent remain with the provider.")
            }
            Section("On this iPhone") {
                detail("Screenshots", "NextBubble reads the image on your device. The extracted text is available for review for up to 10 minutes. Only messages you include are used for replies.")
                detail("Learning from edits", "If you turn this on, NextBubble keeps up to 40 edited suggestions and your versions, even unsent ones. Edits expire after 90 days. Pause or delete them in Your voice.")
                detail("Saved conversations", "Choose a saved chat to use its earlier messages and wording. Deleting the chat removes its examples too.")
                NavigationLink("Manage saved conversations", value: CompanionRoute.conversations)
                NavigationLink("Manage voice examples", value: CompanionRoute.voice)
            }
            Section {
                Toggle("Measure replies on this iPhone", isOn: Binding(get: { counts != nil }, set: { enabled in
                    updateMetrics { try LocalMetrics.setEnabled(enabled) }
                }))
                if let counts {
                    if let seconds = counts.averageReplySeconds {
                        LabeledContent("Average request time", value: String(format: "%.2f s", seconds))
                    }
                    if let timing = counts.automaticTiming, timing.count > 0 {
                        LabeledContent("Automatic suggestions", value: String(timing.count))
                        LabeledContent("Ready within 2 seconds", value: "\(timing.withinTwoSeconds) of \(timing.count)")
                        if let median = timing.percentile(50), let slow = timing.percentile(95) {
                            LabeledContent("Median wait", value: median)
                            LabeledContent("95th percentile", value: slow)
                        }
                    }
                    LabeledContent("Reply requests", value: String(counts.replyRequests))
                    LabeledContent("Guidance requests", value: String(counts.guidanceRequests))
                    LabeledContent("Language previews", value: String(counts.translationRequests))
                    LabeledContent("Inserted", value: String(counts.inserted))
                    LabeledContent("Edited after insertion", value: String(counts.edited))
                    LabeledContent("Replies with no observed edit", value: String(counts.uneditedInsertions))
                    LabeledContent("Small edits", value: String(counts.smallEdits))
                    LabeledContent("Larger rewrites", value: String(counts.substantialEdits))
                    LabeledContent("Translation edits", value: String(counts.translationCorrections))
                    LabeledContent("Polish edits", value: String(counts.polishCorrections))
                    LabeledContent("Days with requests", value: String(counts.activeDays))
                    LabeledContent("Dismissed", value: String(counts.dismissed))
                    if shareUsage && UsageAnalytics.shared.configured {
                        Button(countsShared ? "Counts submitted" : "Share these three counts") {
                            UsageAnalytics.shared.shareCounts(inserted: counts.inserted, edited: counts.edited,
                                requests: counts.replyRequests + counts.guidanceRequests + counts.translationRequests)
                            countsShared = true
                        }.disabled(countsShared)
                        Text("Sends only totals for requests, insertions and observed edits to TelemetryDeck. Delivery requires a connection. No timing or text is included.").font(.footnote)
                    }
                    Button("Reset counts") { updateMetrics { try LocalMetrics.reset() } }
                }
            } footer: {
                Text("Timings cover successful suggestions only. Automatic waits start when the keyboard notices a copy, including paste permission. They exclude switching keyboards. Counts and timings stay here unless you tap to share the three totals. No messages, names or send activity are recorded. Turning this off erases the counts.")
            }
            if hasLegacyData {
                Section {
                    Button("Delete older voice data", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("An earlier version kept text when the draft cleared. Those records stay unused and can be removed separately.")
                }
            }
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
        }
        .scrollContentBackground(.hidden).background(Style.paper)
        .navigationTitle("Privacy and data").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            updateMetrics {}
            do { hasLegacyData = try VoiceLearning.hasLegacyData() }
            catch { self.error = error.localizedDescription }
        }
        .confirmationDialog("Delete older voice data from this iPhone?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete older voice data", role: .destructive) {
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
            Text(title).font(.headline)
            Text(body).font(.subheadline).foregroundStyle(.secondary)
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
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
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
