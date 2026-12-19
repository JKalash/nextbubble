import SwiftUI
import UIKit

// The companion contains local-only practice, saved examples and screenshot
// corrections. Avoid feeding them back through keyboard automation. Only the
// dedicated setup field needs third-party keyboards, including our own.
@MainActor
final class CompanionInputPolicy: NSObject, UIApplicationDelegate {
    static let setupFields = NSHashTable<UIView>.weakObjects()

    func application(_ application: UIApplication,
                     shouldAllowExtensionPointIdentifier identifier: UIApplication.ExtensionPointIdentifier) -> Bool {
        guard identifier == .keyboard else { return true }
        return Self.setupFields.allObjects.contains { $0.window?.isKeyWindow == true }
    }
}

struct SetupKeyboardAccess: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let marker = UIView()
        marker.isUserInteractionEnabled = false
        CompanionInputPolicy.setupFields.add(marker)
        return marker
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        CompanionInputPolicy.setupFields.remove(uiView)
    }
}

@main
struct NextBubbleApp: App {
    @UIApplicationDelegateAdaptor(CompanionInputPolicy.self) private var inputPolicy
    init() { CrashDiagnostics.update() }
    var body: some Scene {
        WindowGroup {
            HomeView()
                .task { UsageAnalytics.shared.record(.opened) }
                #if NEXTBUBBLE_HOSTED && NEXTBUBBLE_SALES
                .task { await StoreAccess.listen() }
                #endif
        }
    }
}

/// Obscure private text when iOS takes the scene out of the foreground.
/// A presented sheet is a separate surface and installs this modifier too.
struct ConversationPrivacyCover: ViewModifier {
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(phase != .active)
            .overlay {
                if phase != .active {
                    Quiet.paper.ignoresSafeArea().overlay {
                        Label("NextBubble", systemImage: "bubble.left.fill")
                            .font(.title2.bold()).foregroundStyle(Quiet.teal)
                    }
                }
            }
    }
}

enum CompanionRoute: Hashable {
    case demo, setup, capture, conversations, voice, privacy, settings, connection
    case help, finder, needs, lesson(Int), style, people, account, teach, shareDemo, shortcut
}

struct HomeView: View {
    @AppStorage(FirstRun.key("done")) private var seenDemo = false
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("onboardingSetupActive") private var setupActive = false
    @State private var didRestore = false
    @State private var checks = SetupDetection()
    @State private var summary = QuietSummary()
    @State private var styleUpdates = StyleUpdates()
    @State private var practiceCarry = PracticeCarry()
    // Scoped to the current walkthrough. A stored signed-out preference
    // alone must never opt a new account into automatic sharing.
    @State private var setupChoice: SetupChoice?
    @State private var path: [CompanionRoute] = []
    @State private var profile: Vault.CaptureContext?
    @State private var captureIdentity = UUID()
    @State private var sessionEnded = false
    #if NEXTBUBBLE_HOSTED

    private var watchedProfile: Vault.CaptureContext? {
        guard scenePhase == .active, profile?.hasLogin == true,
              path.last != .connection, path.last != .account, path.last != .demo, path.last != .setup else { return nil }
        return profile
    }
    #endif
    @State private var pendingUntil: Date?
    #if NEXTBUBBLE_HOSTED
    @State private var incomingBubbleprintURL: URL?
    #endif

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if seenDemo { home }
                else { welcome }
            }
            .safeAreaInset(edge: .top) {
                if !seenDemo { pendingShortcut }
            }
            .navigationTitle("NextBubble")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: CompanionRoute.self, destination: destination)
        }
        .environment(practiceCarry)
        .environment(styleUpdates)
        .tint(Quiet.teal)
        .modifier(ConversationPrivacyCover())
        #if NEXTBUBBLE_HOSTED
        .onOpenURL { url in
            if (try? BubbleprintEnvelope.parse(url.absoluteString)) != nil {
                incomingBubbleprintURL = url
            }
        }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            if let url = activity.webpageURL,
               (try? BubbleprintEnvelope.parse(url.absoluteString)) != nil {
                incomingBubbleprintURL = url
            }
        }
        .sheet(isPresented: Binding(get: { incomingBubbleprintURL != nil },
                                    set: { if !$0 { incomingBubbleprintURL = nil } })) {
            if let url = incomingBubbleprintURL {
                SharedBubbleprintSheet(url: url)
            }
        }
        #endif
        .onAppear {
            if !didRestore {
                didRestore = true
                if SetupDetection.current().pendingDeletion {
                    seenDemo = true
                    setupActive = false
                } else if seenDemo && setupActive { path = [.setup] }
                else if seenDemo && FirstRun.interruptedReplay { path = [.demo] }
                #if ONBOARDING_TESTS
                refresh()
                // Allow isolated tests of editors that no longer appear on the landing screen.
                switch ProcessInfo.processInfo.environment["UX_ENTRY"] {
                case "voice": path = [.voice]
                case "capture": path = [.capture]
                case "conversations": path = [.conversations]
                case "settings": path = [.settings]
                default: break
                }
                #endif
            }
            refresh()
        }
        #if NEXTBUBBLE_HOSTED
        .task(id: watchedProfile) {
            guard let owner = watchedProfile else { return }
            do { try await owner.waitForChange() } catch { return }
            guard !Task.isCancelled, owner == watchedProfile else { return }
            refresh()
        }
        #endif
        #if NEXTBUBBLE_HOSTED && NEXTBUBBLE_SALES
        .task(id: scenePhase) {
            if scenePhase == .active { await StoreAccess.recover() }
        }
        #endif
        .onChange(of: scenePhase) { _, phase in if phase == .active { refresh() } }
        .onChange(of: path) { old, routes in
            if old.contains(.setup) && !routes.contains(.setup) { practiceCarry.clear() }
            if old.contains(.setup) != routes.contains(.setup) { setupActive = routes.contains(.setup) }
            if !routes.contains(.setup) || (old.contains(.connection) && !routes.contains(.connection)) {
                setupChoice = nil
            }
            let accountExit = old.last == .connection || old.last == .account
            if routes.isEmpty || accountExit { refresh(leavingAccount: accountExit) }
            else { refreshShortcut() }
        }
    }

    // A first share can precede both app launch and keyboard installation.
    // Keep the sample interactive and reveal no title or transcript here.
    @ViewBuilder private var pendingShortcut: some View {
        if let pendingUntil {
            NavigationLink(value: CompanionRoute.capture) {
                HStack {
                    Label("Screenshot ready", systemImage: "text.viewfinder")
                    Spacer()
                    Image(systemName: "chevron.right").accessibilityHidden(true)
                }
                .font(Quiet.action)
                .padding(.horizontal, 20).frame(minHeight: 44)
                .background(Quiet.mint)
            }
            .accessibilityHint("Review or discard the shared messages")
            .task(id: pendingUntil) {
                do { try await Task.sleep(for: .seconds(max(0, pendingUntil.timeIntervalSinceNow) + 0.1)) }
                catch { return }
                refreshShortcut()
            }
        }
    }

    private func refreshShortcut() {
        guard path.last == .setup || path.isEmpty else {
            pendingUntil = nil
            return
        }
        pendingUntil = (try? ChatCaptureInbox.latest())?.capturedAt.addingTimeInterval(ChatCapture.lifetime)
    }

    @ViewBuilder private var welcome: some View {
        #if NEXTBUBBLE_REVENUECAT
        if PlansIntroduction.enabled {
            PlansIntroduction(finish: finishWelcome)
        } else {
            FirstRun(entry: .hello, finish: finishWelcome)
        }
        #else
        FirstRun(entry: .hello, finish: finishWelcome)
        #endif
    }

    private func finishWelcome() {
        seenDemo = true
        setupActive = false
        refresh()
    }

    private var capturePage: some View {
        CaptureConversationView {
            // Restart at setup even if this review was opened from setup itself.
            finishDemo()
        }
        // Drop the pending title, image task and sheet together on account changes.
        .id(captureIdentity)
    }

    #if NEXTBUBBLE_BETA_PREVIEW
    @AppStorage(BetaPlansPreview.seenKey) private var sawBetaPlans = false
    @State private var presentingBetaPlans = false

    private var readyForBetaPlans: Bool {
        didRestore && scenePhase == .active && path.isEmpty && !sawBetaPlans &&
        !setupActive && !checks.pendingDeletion && pendingUntil == nil
    }
    #endif

    private var home: some View {
        QuietHome(checks: checks, summary: $summary, sessionEnded: sessionEnded) {
            pendingShortcut
        } balance: {
            #if NEXTBUBBLE_HOSTED
            if !setupActive && path.isEmpty && checks.signedIn && !checks.pendingDeletion {
                #if NEXTBUBBLE_REVENUECAT
                let ready = checks.added && checks.access && checks.live && checks.automatic == true
                    && !sessionEnded && pendingUntil == nil
                AllowanceNotice(invitationOwner: ready ? checks.owner : nil).id(ready)
                #else
                AllowanceNotice()
                #endif
            }
            #endif
        }
        #if NEXTBUBBLE_BETA_PREVIEW
        .onChange(of: readyForBetaPlans, initial: true) { _, ready in
            if ready { presentingBetaPlans = true }
        }
        .sheet(isPresented: $presentingBetaPlans) {
            BetaPlansPreview()
        }
        #endif
    }

    private func leaveExample() {
        if case .lesson = path.last { path.removeLast() }
    }

    // Learning controls and privacy cross-link. Reuse an existing editor
    // instead of keeping a second, independently editable copy of its text.
    private func showLearningPage(_ page: CompanionRoute) {
        if let index = path.firstIndex(of: page) {
            path.removeSubrange((index + 1)...)
        } else {
            path.append(page)
        }
    }

    @ViewBuilder private func destination(_ route: CompanionRoute) -> some View {
        switch route {
        case .demo:
            FirstRun(entry: .hello, canClose: true) { path = [] }
        case .setup:
            FirstRun(entry: .keyboard, canClose: seenDemo) { path = [] }
                .safeAreaInset(edge: .top) { pendingShortcut }
        case .style: CompanionStyle()
        case .people: CompanionPeople()
        case .account: CompanionAccount()
        case .teach:
            MayaChat(finish: {
                practiceCarry.clear()
                if path.last == .teach { path.removeLast() }
                if path.last != .style { path.append(.style) }
            }, returning: true)
                .onDisappear { practiceCarry.clear() }
        case .shareDemo: DiscoveryShare()
        case .shortcut: CaptureShortcutView()
        case .capture:
            CompanionPage { capturePage }
                .navigationTitle("Capture").navigationBarTitleDisplayMode(.inline)
        case .help:
            DiscoveryDeck()
        case .needs:
            QuietNeeds()
        case .finder:
            QuietFinder()
        case let .lesson(number):
            TourLesson(number: number, close: leaveExample, next: leaveExample, standalone: true)
                .frame(maxWidth: 580).frame(maxWidth: .infinity, maxHeight: .infinity)
                .onboardingSurface()
        case .conversations:
            if let profile {
                SavedChatsView(owner: profile)
            } else {
                Text("Couldn’t open saved conversations. Unlock your iPhone and try again.")
            }
        case .voice:
            VoiceSettingsView(examplesOnly: path.contains(.style)) { showLearningPage(.settings) }
        case .privacy:
            CompanionPrivacyView { showLearningPage(path.contains(.voice) ? .voice : .style) }
        case .settings:
            SettingsView()
        case .connection:
            #if NEXTBUBBLE_HOSTED
            AccountView(setupChoice: setupChoice)
            #else
            DeveloperConnectionView()
            #endif
        }
    }

    private func finishDemo() {
        setupActive = true
        seenDemo = true
        path = [.setup]
    }

    private func refresh(leavingAccount: Bool = false) {
        let current = try? Vault.captureContext()
        if profile != current {
            captureIdentity = UUID()
            #if NEXTBUBBLE_HOSTED
            sessionEnded = !leavingAccount && path.last != .connection &&
                profile?.hasLogin == true && current?.hasLogin == false
            #endif
            if !leavingAccount, (path.last == .account || path.contains(where: { [CompanionRoute.conversations, .style, .people, .teach, .voice, .settings, .privacy, .capture].contains($0) })) {
                path = []
            }
        }
        profile = current
        checks = SetupDetection.current()
        if seenDemo && path.isEmpty {
            summary = QuietSummary.read(checks)
            styleUpdates.refresh(summary.labels, for: checks.owner, acknowledge: !summary.learning)
        } else {
            summary = QuietSummary()
        }
        refreshShortcut()
    }
}

struct CompanionPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) { content }
                .padding(.horizontal, 22).padding(.vertical, 16)
                .frame(maxWidth: 570).frame(maxWidth: .infinity)
        }
        .background(Quiet.paper.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
    }
}

struct CompanionHeading: View {
    let title: String
    let detail: String
    let icon: String?

    init(_ title: String, detail: String, icon: String? = nil) {
        self.title = title
        self.detail = detail
        self.icon = icon
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let icon {
                Image(systemName: icon)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Quiet.teal)
                    .frame(width: 42, height: 42)
                    .background(Quiet.mint, in: RoundedRectangle(cornerRadius: 13))
                    .accessibilityHidden(true)
            }
            Text(title).font(Quiet.title).tracking(-0.9).accessibilityAddTraits(.isHeader)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct CompanionPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var prominent = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Quiet.action)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 14)
            .foregroundStyle(prominent ? Quiet.paper : Quiet.teal)
            .background(prominent ? Quiet.ink : Quiet.mint, in: RoundedRectangle(cornerRadius: 13))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.43)
    }
}

struct CompanionRow: View {
    let title: String
    let icon: String
    let detail: String?

    init(_ title: String, icon: String, detail: String? = nil) {
        self.title = title
        self.icon = icon
        self.detail = detail
    }

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: icon).foregroundStyle(Quiet.teal).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Quiet.action).foregroundStyle(Quiet.ink)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                .foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .padding(.horizontal, 14).padding(.vertical, 12).frame(minHeight: 46)
        .contentShape(Rectangle())
    }
}

struct SavedChatsView: View {
    let owner: Vault.CaptureContext
    @Environment(\.scenePhase) private var phase
    @State private var showPreviews = false
    @State private var chats: [SavedChat] = []
    @State private var error: String?
    private let store = SavedChatStore.keychain

    var body: some View {
        List {
            Section {
                if chats.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No saved conversations yet").font(.headline)
                        Text("Review a screenshot and choose Save for next time to keep the exchange.")
                            .foregroundStyle(.secondary)
                        NavigationLink("Capture a conversation", value: CompanionRoute.capture)
                    }
                    .padding(.vertical, 7)
                }
                if !chats.isEmpty {
                    Button(showPreviews ? "Hide last messages" : "Show last messages") { showPreviews.toggle() }
                        .font(Quiet.action).frame(minHeight: 44)
                }
                ForEach(chats) { chat in
                    NavigationLink {
                        SavedChatDetail(initial: chat, owner: owner, onChange: refresh)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(chat.name)
                            let count = chat.thread.turns.count
                            Text(count == 1 ? "1 message" : "\(count) messages")
                                .font(.caption).foregroundStyle(.secondary)
                            if showPreviews, let latest = chat.thread.turns.last {
                                Text(latest.text).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
            } footer: {
                if !chats.isEmpty { Text("Choose a saved conversation in the keyboard when its earlier messages would help.") }
            }
            if let error { Text(error).font(.subheadline).foregroundStyle(.red) }
        }
        .navigationTitle("Saved conversations")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden).background(Quiet.paper)
        .onAppear(perform: refresh)
        .onDisappear { showPreviews = false }
        .onChange(of: phase) { _, value in
            if value == .active { refresh() } else { showPreviews = false }
        }
    }

    private func refresh() {
        do {
            chats = try owner.withCurrent { try store.list() }
            error = nil
        } catch {
            chats = []
            self.error = error.localizedDescription
        }
    }
}

private struct SavedChatDetail: View {
    @State private var chat: SavedChat
    @State private var message = ""
    @State private var speaker = Turn.Speaker.them
    @State private var error: String?
    @State private var confirmingRemoval = false
    @Environment(\.dismiss) private var dismiss
    private let store = SavedChatStore.keychain
    private let onChange: () -> Void
    private let owner: Vault.CaptureContext

    init(initial: SavedChat, owner: Vault.CaptureContext, onChange: @escaping () -> Void) {
        _chat = State(initialValue: initial)
        self.onChange = onChange
        self.owner = owner
    }

    var body: some View {
        List {
            Section {
                NavigationLink {
                    ChatVoiceView(chat: chat, owner: owner)
                } label: {
                    Label("How you text \(chat.name)", systemImage: "waveform")
                }
            }
            Section("Add a message") {
                Picker("Who said it?", selection: $speaker) {
                    Text("Them").tag(Turn.Speaker.them)
                    Text("Me").tag(Turn.Speaker.me)
                }.pickerStyle(.segmented)
                TextField("Message", text: $message, axis: .vertical).lineLimit(2...5)
                    .accessibilityIdentifier("saved.message")
                    .onChange(of: message) { _,_ in error = nil }
                if !message.isEmpty, let messageIssue {
                    Text(messageIssue).font(.footnote).foregroundStyle(.secondary)
                }
                HStack {
                    PasteButton(payloadType: String.self) { items in
                        if let text = items.first { message = text }
                    }.labelStyle(.titleOnly).controlSize(.small)
                    Spacer()
                    Button("Save message", action: addMessage)
                        .buttonStyle(.borderless)
                        .disabled(messageIssue != nil)
                }
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            }
            Section("Recent messages") {
                if chat.thread.isEmpty {
                    Text("No messages yet").foregroundStyle(.secondary)
                }
                ForEach(Array(chat.thread.turns.enumerated().reversed()), id: \.offset) { _, turn in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(turn.speaker == .them ? "Them" : "Me").font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(turn.text)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden).background(Quiet.paper)
        .navigationTitle(chat.name)
        .onAppear {
            do {
                guard let latest = try owner.withCurrent({ try store.load(id: chat.id) }) else { dismiss(); return }
                chat = latest
                onChange()
            } catch { self.error = error.localizedDescription }
        }
        .toolbar {
            Button("Delete saved conversation", systemImage: "trash", role: .destructive) {
                confirmingRemoval = true
            }.labelStyle(.iconOnly)
        }
        .confirmationDialog("Delete this saved conversation?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button("Delete saved conversation", role: .destructive, action: remove)
        }
    }

    private var messageIssue: String? {
        ChatThread.messageIssue(message.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func addMessage() {
        guard !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do {
            chat = try owner.withCurrent {
                try store.append(id: chat.id, speaker: speaker, text: message, language: nil)
            }
            message = ""
            error = nil
            onChange()
        } catch { self.error = error.localizedDescription }
    }

    private func remove() {
        do {
            try owner.withCurrent { try store.remove(unchanged: chat) }
            onChange()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
