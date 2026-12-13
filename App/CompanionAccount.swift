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
            row("How you text", .style)
            Divider()
            row("How your data is used", .privacy)
            Divider()
            row("Replay setup", .demo)
        }
        .font(Quiet.sans(16)).padding(.horizontal, 18)
        .background(Quiet.card, in: RoundedRectangle(cornerRadius: 24))
    }
    private func row(_ title: String, _ route: CompanionRoute) -> some View {
        NavigationLink(value: route) {
            Text(title).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
