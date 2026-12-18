import SwiftUI

struct CompanionAccount: View {
    #if NEXTBUBBLE_HOSTED
    var body: some View { AccountView() }
    #else
    @State private var confirmAI = false
    @State private var active = false
    @State private var connected = false
    @State private var issue: String?
    @State private var owner: Vault.CaptureContext?

    var body: some View {
        CompanionInner {
            VStack(alignment: .leading, spacing: 12) {
                Text("Personal build").font(Quiet.sans(24, .semibold)).tracking(-0.24)
                NavigationLink(value: CompanionRoute.connection) {
                    Text("AI connection").companionCapsule()
                }
            }.padding(20).background(Quiet.card, in: RoundedRectangle(cornerRadius: 24))
            Toggle("AI help", isOn: Binding(get: { active }, set: { on in
                if on { confirmAI = true } else { save(false) }
            }))
            .disabled(owner == nil || (!connected && !active))
            .font(Quiet.sans(16)).padding(.horizontal, 18).frame(minHeight: 60).tint(Quiet.teal)
            .background(Quiet.card, in: RoundedRectangle(cornerRadius: 24))
            if let issue { Text(issue).font(Quiet.text) }
            ExplanationLanguagePicker()
            CompanionAccountLinks()
        }
        .onAppear { reload() }
        .sheet(isPresented: $confirmAI) {
            LiveHelpPrompt(accept: { confirmAI = false; save(true) }, decline: { confirmAI = false })
                .presentationDetents([.medium, .large])
        }
    }

    private func reload() {
        do {
            let current = try Vault.captureContext()
            let preferences = try current.withCurrent { try Vault.load() }
            owner = current
            connected = preferences.liveRepliesAvailable
            active = preferences.automaticReplies == true
        } catch { owner = nil; issue = error.localizedDescription }
    }

    private func save(_ enabled: Bool) {
        guard let owner else { return }
        do {
            try LiveHelpChoice.save(enabled, for: owner)
            issue = nil
        } catch { issue = error.localizedDescription }
        reload()
    }
    #endif
}

struct CompanionAccountLinks: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            row("My Bubbleprint", .style)
            Divider()
            row("How your data is used", .privacy)
            Divider()
            if #available(iOS 18.0, *) { row("Capture with Back Tap", .shortcut); Divider() }
            row("Replay setup", .demo)
        }
        .font(Quiet.sans(16)).padding(.horizontal, 18)
        .background(Quiet.card, in: RoundedRectangle(cornerRadius: 24))
    }
    private func row(_ title: String, _ route: CompanionRoute) -> some View {
        NavigationLink(value: route) {
            Text(LocalizedStringKey(title)).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

/// Sets the language for meanings and advice. Outgoing text follows the conversation.
struct ExplanationLanguagePicker: View {
    var compact = false
    @Environment(\.scenePhase) private var phase
    @State private var owner: Vault.CaptureContext?
    @State private var selected: ChatLanguage?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Menu {
                Picker("Explain messages in", selection: Binding(get: { selected }, set: choose)) {
                    Text("Automatic").tag(nil as ChatLanguage?)
                    ForEach(ChatLanguage.allCases) { language in
                        Text(verbatim: autonym(language)).tag(Optional(language))
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Text("Explain messages in")
                    if !compact { Spacer(minLength: 0) }
                    Text(verbatim: autonym(selected ?? Preferences().primary)).foregroundStyle(Quiet.teal)
                    Image(systemName: "chevron.up.chevron.down").font(Quiet.caption).foregroundStyle(Quiet.muted)
                }
                .font(Quiet.sans(compact ? 13 : 16)).padding(.horizontal, compact ? 0 : 18).padding(.vertical, 8)
                .frame(maxWidth: compact ? nil : .infinity, minHeight: compact ? 44 : 56).contentShape(Rectangle())
                .background(compact ? Color.clear : Quiet.card, in: RoundedRectangle(cornerRadius: 24))
            }
            .disabled(owner == nil)
            .accessibilityIdentifier("account.explanationLanguage")
            if failed { Text("Couldn’t save your language. Try again.").font(Quiet.caption) }
        }
        .onAppear { reload() }
        .onChange(of: phase) { _, value in if value == .active { reload() } }
    }

    private func autonym(_ language: ChatLanguage) -> String {
        let locale = Locale(identifier: language.rawValue)
        return locale.localizedString(forLanguageCode: language.rawValue)?.capitalized(with: locale) ?? language.name
    }

    private func reload() {
        do {
            let current = try Vault.captureContext()
            let preferences = try current.withCurrent { try Vault.load() }
            owner = current
            selected = preferences.followsDeviceLanguage == true ? nil : preferences.primary
        } catch { owner = nil; selected = nil; failed = true }
    }

    private func choose(_ language: ChatLanguage?) {
        guard let owner else { return }
        do {
            _ = try owner.updateSuggestions { $0.setExplanationLanguage(language) }
            selected = language
            failed = false
        } catch { failed = true; reload() }
    }
}
