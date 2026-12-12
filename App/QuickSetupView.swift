import SwiftUI
import UniformTypeIdentifiers

enum DemoAvailability {
    case freeAfterTwo, workingUntilFive

    var earlierMessage: String {
        self == .freeAfterTwo ? "i finish at 2 today" : "i finish at 5 today"
    }

    static let incoming = "coffee at 3 by the station?"

    var replies: [String] {
        switch self {
        case .freeAfterTwo:
            ["which café were u thinking?", "yeah 3 works, see you there", "can i let u know later?"]
        case .workingUntilFive:
            ["can we do after 5? still at work", "still working at 3, another day?", "can’t make it today, sorry"]
        }
    }
}

private enum SampleStory: String, CaseIterable {
    case plans = "Plans"
    case spanish = "In Spanish"
    case mixedSignals = "Mixed signals"

    var name: String {
        switch self {
        case .plans: "Sam"
        case .spanish: "Lucía"
        case .mixedSignals: "Alex"
        }
    }

    var hint: String {
        switch self {
        case .plans: "Change your finish time and see how one earlier message changes the reply."
        case .spanish: "Read both sides in English. Tap a reply to put just the Spanish in your draft."
        case .mixedSignals: "Ask for a second opinion, then decide what feels right to you."
        }
    }
}

/// A self-contained practice conversation. Nothing touches the clipboard, AI or saved chats.
struct ConversationDemoView: View {
    var firstRun = false
    var onFinish: (() -> Void)? = nil
    var reviewedSample: ChatThread? = nil
    @State private var story = SampleStory.plans

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("What do I say back?")
                        .font(.title.bold()).tracking(-0.9).accessibilityAddTraits(.isHeader)
                    Text(reviewedSample == nil ? story.hint : "Try replying with just the messages you kept.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }.padding(.horizontal, 6)
                if reviewedSample == nil {
                    Picker("Sample chat", selection: $story) {
                        ForEach(SampleStory.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                }
                SampleExchange(story: story, reviewedSample: reviewedSample)
                    .id(story) // Keep drafts and guidance scoped to the current chat.
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: 500).frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let onFinish {
                Button(firstRun ? "Set up my keyboard" : "Done", action: onFinish)
                    .buttonStyle(CompanionPrimaryButtonStyle())
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .frame(maxWidth: 500).frame(maxWidth: .infinity)
                    .background(Style.paper)
            }
        }
        .background(Style.paper.ignoresSafeArea())
        .navigationTitle(firstRun ? "NextBubble" : "Sample chats").navigationBarTitleDisplayMode(.inline)
    }
}

private struct SampleExchange: View {
    let story: SampleStory
    let reviewedSample: ChatThread?
    @State private var guidance = false
    @State private var context = DemoAvailability.freeAfterTwo
    @State private var draft = ""
    @State private var sent: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var choices: [Suggestion] {
        func option(_ text: String, _ meaning: String = "") -> Suggestion {
            Suggestion(style: "", reply: text, meaning: meaning)
        }
        switch story {
        case .plans:
            return coffeeReplies.map { option($0) }
        case .spanish:
            return [
                option("¿a qué hora?", "What time?"),
                option("me apetece, te confirmo luego", "I’d like to. I’ll confirm later."),
                option("hoy no, gracias", "Not today, thanks.")
            ]
        case .mixedSignals:
            return [
                option("has anything changed since we talked?"),
                option("can we talk about what we both want first?"),
                option("i’m gonna pass tonight")
            ]
        }
    }

    private var coffeeReplies: [String] {
        guard let reviewedSample else { return context.replies }
        let incoming = reviewedSample.turns.last { $0.speaker == .them }?.text
        if incoming == DemoAvailability.incoming {
            return reviewedSample.turns.contains { $0.speaker == .me && $0.text == context.earlierMessage }
                ? context.replies : ["let me check", "sounds good, can i confirm later?", "which café?"]
        }
        return ["what time’s good for you?", "nice, any plans after?", "want to meet up later?"]
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 9) {
                HStack(spacing: 8) {
                    Text(String(story.name.prefix(1))).font(.subheadline.weight(.bold)).foregroundStyle(Style.onInsight)
                        .frame(width: 30, height: 30).background(Style.insight, in: Circle())
                        .accessibilityHidden(true)
                    Text(story.name).font(.headline)
                    Spacer()
                    Text("Offline sample").font(.caption).foregroundStyle(.secondary)
                }
                transcript
                if let sent { bubble(sent, mine: true) }
                else { composer }
            }
            .padding(12)
            if sent == nil {
                sampleKeyboard
            } else {
                HStack {
                    Label("Practice only", systemImage: "checkmark.circle.fill")
                        .font(.subheadline).foregroundStyle(Style.accent)
                    Spacer()
                    Button("Try again") { animate { reset() } }.buttonStyle(.bordered)
                }.padding(14).background(Style.keyboard)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22)).cardSurface(radius: 22)
    }

    @ViewBuilder private var transcript: some View {
        if let reviewedSample {
            ForEach(Array(reviewedSample.turns.enumerated()), id: \.offset) { _, turn in
                bubble(turn.text, mine: turn.speaker == .me)
            }
        } else {
            switch story {
            case .plans:
                HStack(spacing: 8) {
                    Button(context == .freeAfterTwo ? "Try 5 pm" : "Try 2 pm", systemImage: "arrow.triangle.2.circlepath") {
                        animate {
                            context = context == .freeAfterTwo ? .workingUntilFive : .freeAfterTwo
                            reset()
                        }
                    }
                    .font(.footnote.weight(.semibold)).frame(minHeight: 44)
                    .accessibilityHint("Change the earlier message and reset the practice draft")
                    bubble(context.earlierMessage, mine: true).fixedSize(horizontal: false, vertical: true)
                }
                bubble(DemoAvailability.incoming, mine: false)
            case .spanish:
                bubble("¿te apetece quedar luego? sin compromiso", mine: false)
                Text("Want to meet up later? No pressure.")
                    .font(.footnote).foregroundStyle(Style.insight)
                    .frame(maxWidth: .infinity, alignment: .leading)
            case .mixedSignals:
                bubble("i like you but i’m not ready for anything serious", mine: false)
                bubble("i want something more consistent", mine: true)
                bubble("miss you. come over?", mine: false)
            }
        }
    }

    private var sampleKeyboard: some View {
        VStack(spacing: 8) {
            if draft.isEmpty {
                if story == .mixedSignals {
                    Button(guidance ? "Back to keys" : "Help me think it through",
                           systemImage: guidance ? "keyboard" : "lightbulb") {
                        animate { guidance.toggle() }
                    }
                    .font(.footnote.weight(.semibold)).frame(minHeight: 44)
                    if guidance {
                        CoachRead(coaching: Coaching(
                            read: "Alex wants to see you. They haven’t said whether they want something more serious now.",
                            nextMove: "You said consistency matters. You could ask what’s changed before making plans.",
                            replies: choices))
                        .padding(.horizontal, 8).padding(.bottom, 6)
                    }
                } else {
                    Text("Tap to insert or swipe for more")
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
                let options = choices
                ReplyPager(replies: options.map(\.reply), meanings: options.map(\.meaning)) { index in
                    guidance = false
                    draft = options[index].reply
                }
                .frame(height: story == .spanish ? 72 : 52)
            } else {
                Text("Edit your draft. Send only plays the demo.")
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            if !guidance {
                TypingKeys(compact: true, type: { draft += $0 }, delete: {
                    if !draft.isEmpty { draft.removeLast() }
                }) { EmptyView() }
                .frame(height: 176)
            }
        }
        .padding(7).background(Style.keyboard)
    }

    private var composer: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                Text(draft.isEmpty ? "Your draft" : draft).font(.subheadline)
                    .foregroundStyle(draft.isEmpty ? .secondary : .primary)
                    .lineLimit(3).truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !draft.isEmpty {
                    Button("Clear draft", systemImage: "xmark.circle.fill") { draft = "" }
                        .labelStyle(.iconOnly).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(Style.border) }
            Button {
                animate { sent = draft }
            } label: {
                Image(systemName: "arrow.up").font(.headline)
                    .frame(width: 36, height: 36).foregroundStyle(Style.onPrimary)
                    .background(Style.primaryFill, in: Circle())
            }
            .accessibilityLabel("Send only in the sample chat")
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.35 : 1)
        }
    }

    private func bubble(_ text: String, mine: Bool) -> some View {
        Text(text).font(.subheadline)
            .foregroundStyle(mine ? Style.onPrimary : Style.ink)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(mine ? Style.primaryFill : Style.field,
                        in: UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: mine ? 16 : 4,
                                                   bottomTrailingRadius: mine ? 4 : 16, topTrailingRadius: 16))
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            .accessibilityLabel(mine ? "Me: \(text)" : "\(story.name): \(text)")
    }

    private func animate(_ changes: () -> Void) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18), changes)
    }

    private func reset() {
        guidance = false
        sent = nil
        draft = ""
    }
}

extension KeyboardSetupCheck {
    func nextStep(for preferences: Preferences) -> String? {
        if preferences.automaticReplies == nil { return "Choose when NextBubble can suggest replies" }
        if !isVerified { return "Add NextBubble and check Full Access" }
        if !checkedSample(automatic: preferences.suggestsRepliesAutomatically) {
            return preferences.suggestsRepliesAutomatically ? "Check automatic paste with a sample" : "Try Paste with a sample"
        }
        #if NEXTBUBBLE_HOSTED
        if LiveSession.current() == nil { return "Sign in for live replies" }
        if !preferences.liveRepliesAvailable { return "Choose what to share for live replies" }
        #else
        if !preferences.liveRepliesAvailable { return "Connect live replies" }
        #endif
        return nil
    }
}

struct QuickSetupView: View {
    let onFinish: () -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var setupOwner: Vault.CaptureContext?
    @State private var verified = KeyboardSetupCheck()
    @State private var automatic: Bool?
    @State private var connected = false
    @State private var error: String?
    @State private var showPractice = false
    #if NEXTBUBBLE_HOSTED
    @State private var signedIn = false
    #endif

    var body: some View {
        CompanionPage {
            Text("Set up your keyboard").font(.largeTitle.bold()).tracking(-1)
            VStack(alignment: .leading, spacing: 12) {
                step(1, "Choose when to suggest", done: automatic != nil)
                Text("For live replies, NextBubble processes the chat text you choose and relevant writing examples with OpenAI. You always send the final message yourself.")
                    .font(.subheadline).foregroundStyle(.secondary)
                choice(true, "When I copy", "While the keyboard is open, new copies go to OpenAI for replies. In other languages, paused drafts can also go for translation. iOS may ask to allow paste.")
                choice(false, "Only when I tap", "Paste a message or confirm a screenshot for replies. Highlight your draft and tap Translate or Polish to work on just that text.")
            }
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            if let automatic {
                VStack(alignment: .leading, spacing: 11) {
                    step(2, "Add NextBubble", done: verified.isVerified)
                    if let seen = verified.keyboardAvailableAt {
                        Text("Full Access last checked \(seen.formatted(date: .abbreviated, time: .shortened)).")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("In Settings, go to General → Keyboard → Keyboards → Add New Keyboard. Choose NextBubble, then tap it and turn on Allow Full Access.")
                    }
                    Text("Full Access lets the keyboard reach OpenAI and read what you copy.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("Open iOS Settings", systemImage: "arrow.up.right") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(.bordered)
                }
                .font(.subheadline)
                Divider()
                VStack(alignment: .leading, spacing: 9) {
                    step(3, automatic ? "Check automatic paste" : "Try Paste", done: verified.checkedSample(automatic: automatic))
                    Text(verified.checkedSample(automatic: automatic)
                         ? (automatic ? "The keyboard picked up a sample automatically." : "You pasted a sample in the keyboard.")
                         : "Copy an offline sample here. You can try a reply without sharing anything with AI.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button("Try the keyboard") { showPractice = true }
                        .buttonStyle(CompanionPrimaryButtonStyle())
                    #if NEXTBUBBLE_HOSTED
                    Divider()
                    step(4, "Sign in with Apple", done: signedIn)
                    step(5, "Allow live replies", done: connected)
                    if !connected {
                        Text("Signing in alone doesn’t share messages. Turn on live replies separately to use AI.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    NavigationLink(connected ? "Account and allowance" : (signedIn ? "Choose what to share" : "Continue to sign-in"), value: CompanionRoute.connection)
                        .buttonStyle(CompanionPrimaryButtonStyle())
                    #else
                    if !connected {
                        Text("For live replies, add your OpenAI API key in this development build.")
                            .font(.footnote).foregroundStyle(.secondary)
                        NavigationLink("AI connection", value: CompanionRoute.connection)
                            .font(.subheadline.weight(.semibold))
                    }
                    #endif
                }
            }
        }
        .navigationDestination(isPresented: $showPractice) {
            KeyboardPracticeView(automatic: automatic == true, onFinish: onFinish)
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Finish later", action: onFinish) }
        }
        .navigationTitle("Keyboard setup").navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: refresh)
        .onChange(of: scenePhase) { _, phase in if phase == .active { refresh() } }
    }

    private func step(_ number: Int, _ title: String, done: Bool) -> some View {
        Label(title, systemImage: done ? "checkmark.circle.fill" : "\(number).circle")
            .font(.headline).foregroundStyle(done ? Style.accent : Style.ink)
            .accessibilityValue(done ? "Checked" : "Step \(number)")
    }

    private func choice(_ value: Bool, _ title: String, _ detail: String) -> some View {
        Button {
            guard let setupOwner else { return }
            do {
                _ = try setupOwner.updateSuggestions {
                    $0.setAutomaticReplies(value, pasteboardVersion: UIPasteboard.general.changeCount)
                }
                error = nil
                automatic = value
            } catch { self.error = error.localizedDescription }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: automatic == value ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(Style.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14).multilineTextAlignment(.leading)
            .background(automatic == value ? Style.accentWash : Style.panel, in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(automatic == value ? Style.accentEdge : Style.border) }
        }
        .buttonStyle(.plain)
        .disabled(setupOwner == nil)
        .accessibilityAddTraits(automatic == value ? .isSelected : [])
    }

    private func refresh() {
        do {
            let owner = try Vault.captureContext()
            let current = try owner.withCurrent { try Vault.load() }
            setupOwner = owner
            automatic = current.automaticReplies
            connected = current.liveRepliesAvailable
            #if NEXTBUBBLE_HOSTED
            signedIn = try Vault.activeSession() != nil
            #endif
            error = nil
        } catch {
            setupOwner = nil
            automatic = nil
            connected = false
            #if NEXTBUBBLE_HOSTED
            signedIn = false
            #endif
            self.error = error.localizedDescription
        }
        verified = KeyboardSetupCheck.load()
    }
}

struct KeyboardPracticeView: View {
    let automatic: Bool
    var onFinish: (() -> Void)? = nil
    @State private var sample = KeyboardPracticeSample.plans
    @State private var draft = ""
    @FocusState private var focused: Bool
    @State private var copiedVersion: Int?
    @State private var copiedAt: Date?
    @State private var checked = KeyboardSetupCheck()
    @State private var connected = false

    var body: some View {
        CompanionPage {
            VStack(alignment: .leading, spacing: 10) {
                Label("Offline samples", systemImage: "iphone")
                    .font(.headline).foregroundStyle(Style.accent)
                Text(guidance).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Picker("Sample message", selection: $sample) {
                    ForEach(KeyboardPracticeSample.allCases) { option in
                        Text(option == .plans ? "English" : "In Spanish").tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(!draft.isEmpty)
                .onChange(of: sample) { _, _ in
                    copiedVersion = nil
                    focused = false
                }
                HStack {
                    Text(sample.message).font(.subheadline.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button(copiedVersion == nil ? "Copy" : "Copied",
                           systemImage: copiedVersion == nil ? "doc.on.doc" : "checkmark", action: copySample)
                        .buttonStyle(.bordered).controlSize(.small)
                        .disabled(!draft.isEmpty)
                }
                .padding(12).cardSurface()
                HStack {
                    TextField("Tap here, then hold the globe", text: $draft, axis: .vertical)
                        .focused($focused)
                        .lineLimit(1...3)
                        .accessibilityLabel("Practice draft")
                    if !draft.isEmpty {
                        Button("Clear practice draft", systemImage: "xmark.circle.fill") { draft = "" }
                            .labelStyle(.iconOnly)
                    }
                }
                .padding(12).cardSurface(radius: 12)
                if !draft.isEmpty {
                    Label("Draft ready. Edit it or clear it to try another sample.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Style.accent).font(.footnote)
                } else if copiedVersion != nil {
                    Text("Swipe for another reply or tap the lightbulb for guidance. Tap a reply to insert it, then try Undo.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let receipt {
                Label(receipt, systemImage: "checkmark.circle.fill")
                    .font(.footnote).foregroundStyle(Style.accent)
            }
            if !connected {
                NavigationLink("Connect live replies", value: CompanionRoute.connection)
                    .font(.footnote.weight(.semibold))
            }
        }
        .toolbar {
            if let onFinish {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: onFinish) }
            }
        }
        .navigationTitle("Keyboard practice").navigationBarTitleDisplayMode(.inline)
        .onAppear { connected = (try? Vault.load().liveRepliesAvailable) == true }
        .task {
            while !Task.isCancelled {
                let latest = KeyboardSetupCheck.load()
                if latest != checked { checked = latest }
                if let copiedVersion, UIPasteboard.general.changeCount != copiedVersion {
                    self.copiedVersion = nil
                }
                do { try await Task.sleep(for: .seconds(1)) }
                catch { break }
            }
        }
    }

    private func copySample() {
        let board = UIPasteboard.general
        copiedAt = Date()
        board.setItems([[UTType.utf8PlainText.identifier: sample.message,
                         KeyboardPracticeSample.marker: Data(sample.rawValue.utf8)]],
                       options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
        copiedVersion = board.changeCount
        focused = true
    }

    // An earlier success cannot confirm a new attempt. A manual fallback
    // can succeed even though automatic paste still needs attention.
    private var receipt: String? {
        guard copiedVersion != nil, let copiedAt, checked.isVerified else { return nil }
        if let date = checked.automaticPasteAt, date >= copiedAt { return "Sample picked up automatically" }
        if let date = checked.manualPasteAt, date >= copiedAt {
            return automatic ? "Paste worked. Copy another sample to check automatic paste." : "Sample pasted"
        }
        return nil
    }

    private var guidance: String {
        if !draft.isEmpty { return "Try the smiley next to Space for emoji. Nothing here gets sent to a contact." }
        if receipt != nil { return "Tap a suggestion to try it in the practice draft." }
        if copiedVersion == nil {
            return "Copy a sample to try prewritten replies. Both examples work offline."
        }
        return automatic
            ? "Hold the globe and choose NextBubble. Allow paste if asked. Look above the keys for a reply."
            : "Hold the globe, choose NextBubble, then tap Paste above the keys."
    }
}
