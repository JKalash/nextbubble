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
                    Style.paper.ignoresSafeArea().overlay {
                        Label("NextBubble", systemImage: "bubble.left.fill")
                            .font(.title2.bold()).foregroundStyle(Style.accent)
                    }
                }
            }
    }
}

enum CompanionRoute: Hashable {
    case demo, setup, capture, shortcut, conversations, voice, privacy, settings, connection
}

struct HomeView: View {
    @AppStorage("companionSeenDemo") private var seenDemo = false
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("onboardingSetupActive") private var setupActive = false
    @State private var didRestore = false
    @State private var setupComplete = false
    @State private var practiceCarry = PracticeCarry()
    // Scoped to the current walkthrough. A stored signed-out preference
    // alone must never opt a new account into automatic sharing.
    @State private var setupChoice: (owner: Vault.CaptureContext, automatic: Bool)?
    @State private var path: [CompanionRoute] = []
    @State private var profile: Vault.CaptureContext?
    @State private var captureIdentity = UUID()
    #if NEXTBUBBLE_HOSTED
    @State private var sessionEnded = false

    private var watchedProfile: Vault.CaptureContext? {
        guard scenePhase == .active, profile?.hasLogin == true,
              path.last != .connection, path.last != .demo, path.last != .setup else { return nil }
        return profile
    }
    #endif
    @State private var pendingUntil: Date?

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
            .toolbar {
                if seenDemo {
                    ToolbarItem(placement: .primaryAction) {
                        NavigationLink(value: CompanionRoute.settings) {
                            Label("Settings", systemImage: "gearshape").labelStyle(.iconOnly)
                        }
                    }
                }
            }
            .navigationDestination(for: CompanionRoute.self, destination: destination)
        }
        .environment(practiceCarry)
        .tint(Style.accent)
        .modifier(ConversationPrivacyCover())
        .onAppear {
            if !didRestore {
                didRestore = true
                if seenDemo && setupActive { path = [.setup] }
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
            if routes.isEmpty || old.last == .connection { refresh(leavingAccount: old.last == .connection) }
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
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 20).frame(minHeight: 44)
                .background(Style.accentWash)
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
        guard path.last == .setup || (!seenDemo && path.isEmpty) else {
            pendingUntil = nil
            return
        }
        pendingUntil = (try? ChatCaptureInbox.latest())?.capturedAt.addingTimeInterval(ChatCapture.lifetime)
    }

    private var welcome: some View {
        OnboardingTour(setup: finishDemo)
    }

    private var capturePage: some View {
        CaptureConversationView {
            // Restart at setup even if this review was opened from setup itself.
            finishDemo()
        }
        // The Home capture can own a presented review even with an empty
        // navigation path. Drop its pending title, image task and sheet together.
        .id(captureIdentity)
    }

    private var home: some View {
        CompanionPage {
            #if NEXTBUBBLE_HOSTED
            let current = LiveSession.current()
            if sessionEnded && current == nil && path.isEmpty {
                NavigationLink(value: CompanionRoute.connection) {
                    CompanionRow("Your session ended", icon: "person.crop.circle.badge.exclamationmark",
                                 detail: "Sign in again to see your saved conversations.")
                }.buttonStyle(.plain).cardSurface()
            }
            if !setupActive && path.isEmpty && current?.pendingDeletion == true {
                NavigationLink(value: CompanionRoute.connection) {
                    CompanionRow("Account deletion unconfirmed", icon: "exclamationmark.circle",
                                 detail: "Live replies are off. Review your options.")
                }.buttonStyle(.plain).cardSurface()
            }
            #endif
            capturePage
            #if NEXTBUBBLE_HOSTED
            if !setupActive && path.isEmpty && current != nil && current?.pendingDeletion != true {
                AllowanceNotice()
            }
            #endif
            if !setupComplete {
                NavigationLink(value: CompanionRoute.setup) {
                    CompanionRow("Finish setup", icon: "keyboard", detail: "Pick up where you left off")
                        .background(Style.accentWash, in: RoundedRectangle(cornerRadius: 16))
                }.buttonStyle(.plain)
            }
            NavigationLink(value: CompanionRoute.demo) {
                CompanionRow("Replay the tour", icon: "play.circle",
                             detail: "Five hands-on moments, available offline")
            }.buttonStyle(.plain).cardSurface()
            VStack(alignment: .leading, spacing: 9) {
                Text("Make it yours").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    NavigationLink(value: CompanionRoute.voice) {
                        CompanionRow("Your voice", icon: "waveform", detail: "Teach it how you text")
                    }
                    Divider().padding(.leading, 50)
                    NavigationLink(value: CompanionRoute.conversations) {
                        CompanionRow("Saved conversations", icon: "bubble.left.and.bubble.right",
                                     detail: "Choose when to use earlier messages")
                    }
                }
                .buttonStyle(.plain).cardSurface()
            }
        }
    }

    @ViewBuilder private func destination(_ route: CompanionRoute) -> some View {
        switch route {
        case .demo:
            OnboardingTour(replay: true, exit: { path = [] }, setup: finishDemo)
        case .setup:
            SetupFlow(onFinish: { path = [] }, replay: { path = [.demo] }) { owner, automatic in
                setupChoice = (owner, automatic)
            }
                .safeAreaInset(edge: .top) { pendingShortcut }
        case .capture:
            CompanionPage { capturePage }
                .navigationTitle("Capture").navigationBarTitleDisplayMode(.inline)
        case .shortcut:
            CaptureShortcutView()
        case .conversations:
            if let profile {
                SavedChatsView(owner: profile)
            } else {
                Text("Couldn’t open saved conversations. Unlock your iPhone and try again.")
            }
        case .voice:
            VoiceSettingsView()
        case .privacy:
            CompanionPrivacyView()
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
            if !leavingAccount, path.contains(where: { [CompanionRoute.conversations, .voice, .privacy, .capture].contains($0) }) {
                path = []
            }
        }
        profile = current
        setupComplete = SetupDetection.complete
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
        .background(Style.paper.ignoresSafeArea())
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
                    .foregroundStyle(Style.accent)
                    .frame(width: 42, height: 42)
                    .background(Style.accentWash, in: RoundedRectangle(cornerRadius: 13))
                    .accessibilityHidden(true)
            }
            Text(title).font(.largeTitle.bold()).tracking(-0.9).accessibilityAddTraits(.isHeader)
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
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 14)
            .foregroundStyle(prominent ? Style.onPrimary : Style.accent)
            .background(prominent ? Style.primaryFill : Style.accentWash, in: RoundedRectangle(cornerRadius: 13))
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
            Image(systemName: icon).foregroundStyle(Style.accent).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Style.ink)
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
                ForEach(chats) { chat in
                    NavigationLink {
                        SavedChatDetail(initial: chat, owner: owner, onChange: refresh)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(chat.name)
                            let count = chat.thread.turns.count
                            Text(count == 1 ? "1 message" : "\(count) messages")
                                .font(.caption).foregroundStyle(.secondary)
                            if let latest = chat.thread.turns.last {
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
        .onAppear(perform: refresh)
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
            try owner.withCurrent { try store.remove(id: chat.id) }
            onChange()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
