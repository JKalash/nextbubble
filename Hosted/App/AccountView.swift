import AuthenticationServices
#if NEXTBUBBLE_SALES
import StoreKit
#endif
import SwiftUI

@MainActor
enum StoreAccess {
    static func refresh(_ session: LiveSession) async throws -> LiveSession {
        let account: LiveAccount = try await LiveService.call("account", method:"GET", token:session.token)
        return try update(session, with: account)
    }

    private static func update(_ session: LiveSession, with account: LiveAccount) throws -> LiveSession {
        guard var current = LiveSession.current(), current.token == session.token,
              current.account.accountID == account.accountID else { throw TranslateIssue(LiveService.signIn) }
        current.account = account
        try current.save()
        return current
    }

    #if NEXTBUBBLE_SALES
    static func verify(_ result: VerificationResult<StoreKit.Transaction>) async throws -> LiveSession {
        guard case .verified(let transaction) = result, let session = LiveSession.current(),
              transaction.appAccountToken == session.account.accountID,
              transaction.productID == session.account.productID else {
            throw TranslateIssue("Use the NextBubble account you purchased with.")
        }
        let account: LiveAccount = try await LiveService.call("subscription",
            data: ["transaction":result.jwsRepresentation], token: session.token)
        let updated = try update(session, with: account)
        await transaction.finish()
        return updated
    }

    static func listen() async {
        for await update in StoreKit.Transaction.updates {
            if Task.isCancelled { return }
            _ = try? await verify(update)
        }
    }

    static func recover() async {
        guard LiveSession.current()?.account.productID != nil else { return }
        for await update in StoreKit.Transaction.unfinished {
            _ = try? await verify(update)
        }
    }
    #endif
}

struct AllowanceNotice: View {
    @State private var left: Int?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if let left, left <= 5 {
                NavigationLink(value: CompanionRoute.connection) {
                    CompanionRow(left == 0 ? "Daily reply limit reached" :
                                  left == 1 ? "1 reply request left today" : "\(left) reply requests left today",
                                 icon:"clock", detail:"View your allowance and reset time")
                }.buttonStyle(.plain).cardSurface()
            } else { Color.clear.frame(height: 0).accessibilityHidden(true) }
        }
        .task(id: phase) {
            guard phase == .active, let current = LiveSession.current(), current.consent else { left = nil; return }
            left = (try? await StoreAccess.refresh(current))?.account.remaining.reply
        }
    }
}

struct AccountView: View {
    private struct Challenge: Decodable { let nonce: String }
    private struct SignIn: Decodable { let token: String; let account: LiveAccount }
    @State private var session = LiveSession.current()
    @State private var nonce: String?
    @State private var message: String?
    @State private var busy = false
    @State private var confirmDelete = false
    @State private var confirmErase = false
    #if NEXTBUBBLE_SALES
    @State private var product: Product?
    @State private var manage = false
    #endif
    @Environment(\.colorScheme) private var appearance

    var body: some View {
        Form {
            if let current = session {
                Section {
                    Toggle("Allow live replies", isOn: Binding(get:{ session?.consent == true }, set:setConsent))
                        .disabled(busy && !current.consent)
                    disclosure
                } header: {
                    Text("Signed in")
                } footer: {
                    Text(current.consent ? "The keyboard can suggest replies. You choose what to insert and send."
                         : "Live replies are off. Turn them on for suggestions in the keyboard.")
                }
                allowance(current.account).disabled(busy)
                #if NEXTBUBBLE_SALES
                if let id = current.account.productID { subscription(current.account, id:id).disabled(busy) }
                #endif
            } else {
                Section {
                    if LiveService.ready {
                        Text("Get replies in your voice").font(.title2.bold())
                        Text("Sign in for a free daily allowance. Then choose whether to share chat text. You can always type and try the samples offline.")
                        if let challenge = nonce {
                            SignInWithAppleButton(.continue) { request in
                                request.nonce = challenge
                            } onCompletion: { result in
                                run { try await signIn(result, challenge) }
                            }
                            .signInWithAppleButtonStyle(appearance == .dark ? .white : .black)
                            .frame(height: 48)
                        } else if !busy {
                            Button("Try connecting again") { run { try await load() } }
                        }
                    } else {
                        Text("Try it offline").font(.title2.bold())
                        Text("Live replies aren’t configured in this build. You can still practice offline.")
                            .foregroundStyle(.secondary)
                    }
                }.disabled(busy)
            }
            if busy { ProgressView() }
            if let message { Text(message).font(.callout).accessibilityLabel(message) }
            Section {
                NavigationLink("How your data is used", value: CompanionRoute.privacy)
                if let url = LiveService.privacy { Link("Privacy policy", destination:url) }
                Link("Terms of use", destination:URL(string:"https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
            }
            Section {
                Button("Erase chats and wording", role:.destructive) { confirmErase = true }
                    .disabled(busy)
                    .alert("Erase conversation data on this iPhone?", isPresented:$confirmErase) {
                        Button("Erase from this iPhone", role:.destructive) {
                            do {
                                try LocalConversationData.erase()
                                message = "Chats, captures, wording and local counts erased."
                            } catch { message = error.localizedDescription }
                        }
                        Button("Cancel", role:.cancel) {}
                    } message: {
                        Text("Removes saved chats, writing examples, the pending capture and local counts. Automatic suggestions turn off. This cannot be undone.")
                    }
            } footer: {
                Text(session == nil
                     ? "Photos and messages in other apps are unchanged."
                     : "You stay signed in. Your allowance, photos and messages in other apps are unchanged.")
            }
            if let current = session {
                Section {
                    Button("Sign out") { run { try await disconnect(current, delete:false) } }
                    Button("Delete account", role:.destructive) { confirmDelete = true }
                } footer: {
                    Text("Saved chats and wording stay on this iPhone. Use Erase chats and wording to remove them.")
                    if showsBilling { Text("Deleting your account doesn’t cancel an Apple subscription.") }
                }.disabled(busy)
            }
        }
        .scrollContentBackground(.hidden).background(Style.paper)
        .navigationTitle("Live replies").navigationBarTitleDisplayMode(.inline)
        .task { if LiveService.ready { await perform { try await load() } } }
        #if NEXTBUBBLE_SALES
        .manageSubscriptionsSheet(isPresented:$manage)
        #endif
        .alert("Delete your NextBubble account and usage records?", isPresented:$confirmDelete) {
            Button("Permanently delete account",role:.destructive) {
                if let current = session { run { try await disconnect(current, delete:true) } }
            }
            Button("Cancel",role:.cancel) {}
        } message: {
            Text(showsBilling
                 ? "This signs you out on all devices. Chats and wording stay on this iPhone. Cancel subscriptions separately in the App Store."
                 : "This signs you out on all devices. Chats and wording stay on this iPhone.")
        }
    }

    private var showsBilling: Bool {
        #if NEXTBUBBLE_SALES
        session?.account.productID != nil || session?.account.paid == true
        #else
        false
        #endif
    }

    private var disclosure: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("NextBubble sends selected text and writing examples through our service to OpenAI. Screenshots are read on your iPhone. Only the extracted text can be sent.")
            Text("Automatic suggestions can also send new copies and paused drafts. Share only what you have permission to use.")
        }
        .font(.subheadline)
    }

    private func allowance(_ account: LiveAccount) -> some View {
        Section {
            LabeledContent("Reply requests",value:"\(account.remaining.reply) of \(account.cap.reply) left")
            LabeledContent("Think it through",value:"\(account.remaining.guidance) of \(account.cap.guidance) left")
            LabeledContent("Language previews",value:"\(account.remaining.translation) of \(account.cap.translation) left")
            Button("Refresh allowance") { run { try await load() } }
        } header: { Text(showsBilling && account.paid ? "NextBubble Plus" : "Free daily allowance") }
        footer: { Text("Resets at \(account.reset.formatted(date:.omitted,time:.shortened)). Swiping through the same options costs nothing extra.") }
    }

    #if NEXTBUBBLE_SALES
    private func subscription(_ account: LiveAccount, id: String) -> some View {
        Section {
            if !account.paid {
                Text("NextBubble Plus").font(.headline)
                Text("\(account.plus.reply) replies, \(account.plus.guidance) deeper reads and \(account.plus.translation) language previews each day.")
                if let product, product.id == id, let period = product.subscription?.subscriptionPeriod {
                    let term = period.unit.localizedDescription
                    Button("Subscribe · \(product.displayPrice) / \(period.value) \(term)") {
                        run {
                            switch try await product.purchase(options:[.appAccountToken(account.accountID)]) {
                            case .success(let result): session = try await StoreAccess.verify(result)
                            case .pending: message = "Waiting for purchase approval."
                            case .userCancelled: break
                            @unknown default: break
                            }
                        }
                    }
                    Text("Renews automatically until canceled. Manage your subscription in the App Store.").font(.caption)
                } else { Text("Subscriptions are currently unavailable.").foregroundStyle(.secondary) }
            }
            Button("Restore purchases") {
                run {
                    try await AppStore.sync()
                    for await result in StoreKit.Transaction.currentEntitlements {
                        if case .verified(let item) = result, item.productID == id {
                            session = try await StoreAccess.verify(result)
                            return
                        }
                    }
                    message = "No active subscription found for this Apple Account."
                }
            }
            Button("Manage subscription") { manage = true }
        }
    }

    #endif
    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        Task { await perform(operation) }
    }

    @MainActor private func perform(_ operation: @MainActor () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do { try await operation() }
        catch is CancellationError {}
        catch { message = error.localizedDescription }
    }

    private func load() async throws {
        if let current = LiveSession.current() {
            #if NEXTBUBBLE_SALES
            await StoreAccess.recover()
            #endif
            do { session = try await StoreAccess.refresh(current) }
            catch {
                if error.localizedDescription == LiveService.signIn {
                    try current.remove()
                    session = nil
                    message = "Your session ended. Sign in again to use live replies."
                    try await load()
                    return
                }
                throw error
            }
            #if NEXTBUBBLE_SALES
            if let id = session?.account.productID, session?.account.paid == false {
                product = try await Product.products(for:[id]).first
            }
            #endif
        } else {
            session = nil
            let challenge: Challenge = try await LiveService.call("challenge")
            nonce = challenge.nonce
        }
    }

    private func signIn(_ result: Result<ASAuthorization,Error>, _ challenge: String) async throws {
        nonce = nil
        guard case .success(let auth) = result, let item = auth.credential as? ASAuthorizationAppleIDCredential,
              let data = item.authorizationCode, let code = String(data:data,encoding:.utf8) else {
            try await load()
            return
        }
        let login: SignIn = try await LiveService.call("sign-in",data:["code":code,"nonce":challenge])
        let current = LiveSession(token:login.token,account:login.account,host:LiveService.host)
        try current.save()
        session = current
        try await load()
    }

    private func setConsent(_ enabled: Bool) {
        guard var current = LiveSession.current(), current.token == session?.token else {
            run { try await load() }
            return
        }
        do {
            // Withdrawing permission must never depend on reading or writing unrelated preferences.
            if enabled {
                var prefs = try Vault.load()
                if prefs.suggestsRepliesAutomatically { prefs.clipboardOptInChangeCount = UIPasteboard.general.changeCount }
                if prefs.automaticScreenshotsSince != nil { prefs.automaticScreenshotsSince = Date() }
                try Vault.save(prefs)
            }
            current.consent = enabled
            try current.save()
            session = current
        } catch { message = error.localizedDescription }
    }

    private func disconnect(_ current: LiveSession, delete: Bool) async throws {
        let _: [String:Bool] = try await LiveService.call(delete ? "account" : "logout",
            method:delete ? "DELETE" : "POST",token:current.token)
        try current.remove()
        session = nil
        #if NEXTBUBBLE_SALES
        product = nil
        #endif
        message = delete ? "Account deleted. Chats and wording stay on this iPhone." : "You’re signed out."
        try await load()
    }
}
