import SwiftUI
#if NEXTBUBBLE_HOSTED
import AuthenticationServices
#endif

struct FirstSignIn: View {
    let checks: SetupDetection
    let agreement: Vault.CaptureContext?
    var onVerifiedLogin: ((Vault.CaptureContext, Vault.CaptureContext) -> Void)? = nil
    let next: () -> Void
    @Environment(PracticeCarry.self) private var carry
    #if NEXTBUBBLE_HOSTED
    @State private var authorizing: AccountSignIn?
    @State private var challenge: AccountSignIn?
    @State private var request = UUID()
    @State private var working = false
    @State private var issue: String?
    @State private var transfer: Vault.CaptureContext?
    #endif

    private var subtitle: String {
        #if NEXTBUBBLE_HOSTED
        if checks.pendingDeletion { return "Check your account before continuing." }
        if checks.signedIn { return "You’re signed in." }
        #if NEXTBUBBLE_REVENUECAT
        return LiveService.ready ? "Sign in to check your plan." : "You can keep practising offline."
        #else
        return LiveService.ready ? "Sign in to keep your free daily AI help." : "You can keep practising offline."
        #endif
        #else
        return checks.live ? "Live help is ready." : "You can keep practising offline."
        #endif
    }

    var body: some View {
        FirstPage {
            VStack(alignment: .leading, spacing: 12) {
                Text("Keep it going.").font(Quiet.sans(34, .semibold, relativeTo: .title))
                    .tracking(-0.68).accessibilityAddTraits(.isHeader).firstArrival()
                Text(LocalizedStringKey(subtitle)).font(Quiet.sans(17)).lineSpacing(3)
                    .foregroundStyle(Quiet.muted).firstArrival(0.5)
                if carry.bubbleprint != nil {
                    Text("Your Bubbleprint is on this iPhone.")
                        .font(Quiet.sans(14)).foregroundStyle(Quiet.muted).firstArrival(0.9)
                }
            }
            Spacer(minLength: 24)
            action.firstArrival(1.2)
            Button("Later", action: leave)
                .font(Quiet.sans(13)).buttonStyle(.plain)
                .foregroundStyle(Quiet.line).padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44).padding(.top, 12)
                .accessibilityIdentifier("first.signIn.later")
        }
        #if NEXTBUBBLE_HOSTED
        .task(id: request) { await prepare() }
        .onDisappear { challenge = nil; authorizing = nil }
        .alert("Keep this practice?", isPresented: Binding(
            get: { transfer != nil }, set: { if !$0 { transfer = nil } }
        ), presenting: transfer) { owner in
            if owner.consent {
                Button("Learn with OpenAI") { copyPractice(owner, deeper: true) }
            }
            Button("Keep learning") { copyPractice(owner) }
            Button("Leave separate", role: .cancel, action: leave)
        } message: { owner in
            if owner.consent {
                Text("Keep learning stores this practice on your iPhone. Learn with OpenAI also sends samples of practice and unsent drafts, both versions of edits and patterns to personalise your writing.")
            } else if carry.bubbleprint != nil {
                Text("Keep these patterns, quotes and edits with your account on this iPhone.")
            } else {
                Text("Copy only this chat’s patterns to your signed-in profile and learn from typing and edits on this iPhone.")
            }
        }
        #endif
    }

    private func leave() {
        #if NEXTBUBBLE_HOSTED
        challenge = nil
        #endif
        carry.clear()
        next()
    }

    @ViewBuilder private var action: some View {
        #if NEXTBUBBLE_HOSTED
        if let issue {
            Text(issue).font(Quiet.caption).foregroundStyle(Quiet.muted).padding(.bottom, 12)
        }
        if working {
            SignInProgress().frame(maxWidth: .infinity, minHeight: 56)
        } else if checks.pendingDeletion {
            connection
        } else if checks.signedIn || LiveSession.current() != nil {
            Button("Continue", action: leave).buttonStyle(FirstButton())
        } else if LiveService.ready {
            if let challenge {
                SignInWithAppleButton(.signIn) { request in
                    authorizing = challenge
                    request.nonce = challenge.nonce
                } onCompletion: { result in
                    Task {
                        defer { if authorizing == challenge { authorizing = nil } }
                        await complete(result, challenge)
                    }
                }
                .signInWithAppleButtonStyle(.black)
                .frame(maxWidth: .infinity).frame(height: 56).clipShape(Capsule())
                .accessibilityIdentifier("first.signIn.apple")
                .task(id: challenge) {
                    guard await challenge.waitForIdleExpiry(),
                          self.challenge == challenge, authorizing != challenge else { return }
                    self.challenge = nil
                }
            } else {
                Button("Try again") { request = UUID() }.buttonStyle(FirstButton())
            }
        }
        #else
        Button("Continue", action: leave).buttonStyle(FirstButton())
        #endif
    }

    private var connection: some View {
        NavigationLink(value: CompanionRoute.connection) {
            Text("Account & plan")
        }.buttonStyle(FirstButton())
    }

    #if NEXTBUBBLE_HOSTED
    private func prepare() async {
        guard LiveService.ready, !checks.signedIn, LiveSession.current() == nil else { return }
        working = true
        issue = nil
        defer { working = false }
        do { challenge = try await AccountSignIn.prepare() }
        catch { if !Task.isCancelled { issue = String(localized: "Couldn’t connect. Try again or sign in later.") } }
    }

    private func complete(_ result: Result<ASAuthorization, Error>, _ attempt: AccountSignIn) async {
        guard challenge == attempt, !working else { return }
        guard case .success(let auth) = result,
              let credential = auth.credential as? ASAuthorizationAppleIDCredential,
              let data = credential.authorizationCode, let code = String(data: data, encoding: .utf8) else {
            challenge = nil
            request = UUID()
            return
        }
        working = true
        defer { working = false; challenge = nil }
        do {
            let guest = try Vault.captureContext()
            let approved = agreement == guest && !guest.hasLogin &&
                attempt.proposedMode(from: (guest, true)) == true
            let session = try await attempt.exchange(code: code) { challenge == attempt }
            carry.advance(from: guest, to: session)
            let current = SetupDetection.current()
            guard let owner = current.owner, current.signedIn, !current.pendingDeletion,
                  LiveSession.current()?.token == session.token else { throw TranslateIssue(LiveService.signIn) }
            onVerifiedLogin?(guest, owner)
            if approved && current.canOfferAll {
                try LiveHelpChoice.save(true, for: owner)
                carry.advance(from: owner, to: LiveSession.current())
            }
            if carry.guest, !carry.samples.isEmpty, let target = carry.owner,
               target.hasLogin, target == (try Vault.captureContext()) {
                transfer = target
            } else { leave() }
        } catch {
            if challenge == attempt { issue = error.localizedDescription }
        }
    }

    private func copyPractice(_ owner: Vault.CaptureContext, deeper: Bool = false) {
        guard carry.guest, carry.owner == owner, owner.hasLogin else { leave(); return }
        do {
            try ActivityLearning.set(true, for: owner, samples: carry.samples)
            if let sketch = carry.bubbleprint {
                try sketch.save(for: owner, cloud: deeper && owner.consent)
            } else if deeper { try PortraitLearning.enable(owner, practice: carry.authored) }
            leave()
        } catch { issue = String(localized: "Couldn’t copy this practice. Your profiles stayed separate.") }
    }
    #endif
}

#if NEXTBUBBLE_HOSTED
// Feedback follows the existing request. The view never starts or retries a sign-in.
private struct SignInProgress: View {
    @State private var slow = false

    var body: some View {
        ProgressView {
            Text(slow ? LocalizedStringKey("Still connecting. This can take a minute.") : "Connecting…")
                .font(Quiet.text).multilineTextAlignment(.center)
        }
        .task {
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            slow = true
        }
    }
}
#endif
