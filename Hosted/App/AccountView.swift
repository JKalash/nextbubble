import AuthenticationServices
#if NEXTBUBBLE_SALES || NEXTBUBBLE_REVENUECAT
import StoreKit
#endif
import SwiftUI

// Only localized templates are formats. Dates, counts and StoreKit labels are values.
func accountText(_ key: String, _ values: String...) -> String {
    let template = NSLocalizedString(key, tableName: "Account", comment: "")
    return values.isEmpty ? template : String(format: template, arguments: values)
}

@MainActor
enum StoreAccess {
    // A GET begun before a confirmed transaction must not undo the newer grant.
    private static var revision = UUID()

    static func refresh(_ session: LiveSession) async throws -> LiveSession {
        let started = revision
        let account: LiveAccount = try await LiveService.call("account", method:"GET", token:session.token)
        if revision != started { return try current(session) }
        return try update(session, with: account)
    }

    static func current(_ expected: LiveSession) throws -> LiveSession {
        guard let session = LiveSession.current(), session.token == expected.token,
              session.account.accountID == expected.account.accountID else { throw TranslateIssue(LiveService.signIn) }
        return session
    }

    static func update(_ session: LiveSession, with account: LiveAccount) throws -> LiveSession {
        var active = try current(session)
        guard active.account.accountID == account.accountID else { throw TranslateIssue(LiveService.signIn) }
        active.account = account
        try active.update()
        revision = UUID()
        return active
    }
}

private extension AllowanceKind {
    var count: KeyPath<Allowance, Int> {
        switch self {
        case .reply: return \.reply
        case .translation: return \.translation
        case .guidance: return \.guidance
        }
    }
}

private extension LiveAccount {
    var isFreePilot: Bool {
        #if NEXTBUBBLE_SALES
        false
        #else
        !requiresPro && pilotEligible == true && !paid && productID == nil && appAccountToken == nil
        #endif
    }

    var pilotEnd: Date? { isFreePilot ? testerUntil : nil }
    var allowanceDeadline: Date {
        requiresPro ? expires : min(reset, pilotEnd ?? .distantFuture, planDeadline ?? .distantFuture)
    }

    private func isPending(_ kind: AllowanceKind) -> Bool {
        remaining[keyPath: kind.count] == 0 && (held?[keyPath: kind.count] ?? 0) > 0
    }

    var pendingAllowance: AllowanceKind? { AllowanceKind.allCases.first(where: isPending) }

    func allowanceNotice(checkoutPending: Bool) -> (title: String, detail: String)? {
        // Trial-only accounts don't gain AI access at the daily reset.
        if requiresPro {
            if checkoutPending || billingVerificationPending == true || needsPlanRefresh() {
                return (accountText("Check your subscription before trying again."),
                        accountText("You can keep typing while you wait."))
            }
            return (accountText("Try NextBubble Pro"),
                    accountText("Keep using AI after practice with Pro. You can always type without a subscription."))
        }
        guard reset > Date(), (pilotEnd ?? .distantFuture) > Date(), !needsPlanRefresh() else { return nil }
        if billingVerificationPending == true {
            return (accountText("Check your allowance"), accountText("Free limits apply until access is verified."))
        }
        // A settled limit outranks another request in flight or a low balance.
        let exhausted = AllowanceKind.allCases.filter { remaining[keyPath: $0.count] == 0 && !isPending($0) }
        let resetTime = accountText("Resets at %@", reset.formatted(date: .omitted, time: .shortened))
        if !exhausted.isEmpty {
            let names = exhausted.map { accountText($0.label) }.formatted(.list(type: .and))
            return (accountText("Daily limit reached for %@", names), resetTime)
        }
        if let pendingAllowance { return (accountText(pendingAllowance.pending), accountText("Checking your allowance…")) }
        guard remaining.reply <= 5 else { return nil }
        return (remaining.reply == 1 ? accountText("1 reply request left today") : accountText("%@ reply requests left today", remaining.reply.formatted()), resetTime)
    }
}

#if NEXTBUBBLE_REVENUECAT
/// Asks for a rating once per app version, on a later day than the first use,
/// after several settled uses. Never at a limit or beside a Pro invitation.
/// iOS decides whether to show anything. Only dates and a version are kept.
enum ReviewMoment {
    static func ready(_ account: LiveAccount, firstUse: Date, now: Date) -> Bool {
        guard !account.requiresPro, account.billingVerificationPending != true, let held = account.held,
              held.reply == 0, held.translation == 0, held.guidance == 0,
              account.remaining.reply > 0, account.remaining.translation > 0,
              now.timeIntervalSince(firstUse) >= 2 * 86_400 else { return false }
        let used = (account.cap.reply - account.remaining.reply) + (account.cap.translation - account.remaining.translation)
        return used >= 3
    }

    @MainActor static func claim(_ account: LiveAccount, defaults: UserDefaults = .standard, now: Date = Date()) -> Bool {
        // Written by Home on its first appearance.
        let first = defaults.double(forKey: "quiet.firstHomeVisit")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        guard first > 0, defaults.string(forKey: "review.askedVersion") != version,
              ready(account, firstUse: Date(timeIntervalSince1970: first), now: now) else { return false }
        defaults.set(version, forKey: "review.askedVersion")
        return true
    }
}
#endif

struct AllowanceNotice: View {
    #if NEXTBUBBLE_REVENUECAT
    let invitationOwner: Vault.CaptureContext?
    @State private var invited: Vault.CaptureContext?
    @State private var moment = ProInvitation.Moment.introduction
    @Environment(\.requestReview) private var requestReview
    #endif
    @State private var balance: LiveAccount?
    @State private var checkoutPending = false
    @Environment(\.scenePhase) private var phase

    @ViewBuilder private var standardNotice: some View {
        #if NEXTBUBBLE_REVENUECAT
        // Between invitations, keep one quiet way to lift a used-up limit.
        if let balance, ProInvitation.eligible(balance, practiced: false, now: Date()),
           ProInvitation.reachedLimit(balance) != nil,
           let notice = balance.allowanceNotice(checkoutPending: checkoutPending) {
            NavigationLink { AccountView(plansFirst: true) } label: {
                CompanionRow(notice.title, icon: "clock", detail: notice.detail + " · " + accountText("Try Pro"))
            }.buttonStyle(.plain)
                .background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
                .accessibilityIdentifier("pro.limit")
        } else { allowanceRow }
        #else
        allowanceRow
        #endif
    }

    @ViewBuilder private var allowanceRow: some View {
        if let balance, let notice = balance.allowanceNotice(checkoutPending: checkoutPending) {
            NavigationLink(value: balance.requiresPro ? CompanionRoute.account : .connection) {
                CompanionRow(notice.title, icon: balance.requiresPro ? "person.crop.circle" : "clock", detail: notice.detail)
            }.buttonStyle(.plain)
                .background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
        } else { Color.clear.frame(height: 0).accessibilityHidden(true) }
    }

    var body: some View {
        Group {
            #if NEXTBUBBLE_REVENUECAT
            if let balance, !balance.requiresPro, let invited, invited == invitationOwner, phase == .active {
                ProInvitation(account: balance, moment: moment, later: { self.invited = nil })
            } else { standardNotice }
            #else
            standardNotice
            #endif
        }
        #if NEXTBUBBLE_SALES
        .onReceive(NotificationCenter.default.publisher(for: StoreAccess.changed)) { _ in
            // A delayed delivery can change the plan while Home is still visible.
            guard phase == .active, let current = LiveSession.current(), current.consent else {
                balance = nil
                return
            }
            balance = current.account
        }
        #endif
        .task(id: balance?.allowanceDeadline) {
            guard let deadline = balance?.allowanceDeadline else { return }
            if deadline > Date() {
                do { try await Task.sleep(for: .seconds(deadline.timeIntervalSinceNow)) }
                catch { return }
            }
            guard !Task.isCancelled, balance?.allowanceDeadline == deadline else { return }
            balance = nil
        }
        .task(id: phase) {
            #if NEXTBUBBLE_REVENUECAT
            invited = nil
            #endif
            balance = nil
            guard phase == .active, let current = LiveSession.current(), current.consent else { return }
            // Only recheck a temporarily empty allowance. Stop on dismissal,
            // consent change, settlement or the server's two-minute expiry.
            for delay in [0, 3, 7, 12, 16, 85] {
                if delay > 0 { try? await Task.sleep(for:.seconds(delay)) }
                guard !Task.isCancelled else { return }
                guard let active = try? StoreAccess.current(current), active.consent,
                      active.consentID == current.consentID else { balance = nil; return }
                let refreshed = try? await StoreAccess.refresh(active)
                guard !Task.isCancelled else { return }
                guard let refreshed, refreshed.consent, refreshed.consentID == current.consentID else {
                    balance = nil
                    return
                }
                balance = refreshed.account
                #if NEXTBUBBLE_REVENUECAT
                if refreshed.account.requiresPro {
                    // A local Apple approval can still be outstanding after a clean server check.
                    checkoutPending = (try? RevenueCatSandbox.Checkout.status(refreshed)) != .ready
                    return
                }
                if let invitationOwner, let claimed = ProInvitation.claim(refreshed, owner: invitationOwner) {
                    moment = claimed
                    invited = invitationOwner
                } else if invitationOwner != nil, ReviewMoment.claim(refreshed.account) {
                    requestReview()
                }
                #endif
                guard refreshed.account.pendingAllowance != nil else { return }
            }
            balance = nil
        }
    }
}

private struct AccountCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20).background(Quiet.card, in: RoundedRectangle(cornerRadius: 24))
    }
}

struct AccountView: View {
    #if NEXTBUBBLE_BETA_PREVIEW
    @State private var previewPlans = false
    #endif
    @Environment(PracticeCarry.self) private var carry
    var setupChoice: SetupChoice? = nil
    #if NEXTBUBBLE_REVENUECAT
    var plansFirst = false
    #endif
    @State private var proposedMode: Bool?
    @State private var offerAll = false
    @State private var session = LiveSession.current()
    @State private var lastPlanExpiry = Date.distantPast
    @State private var lastAllowanceReset = Date.distantPast
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var phase
    @State private var checkedPilot = false
    @State private var authorizing: AccountSignIn?
    @State private var attempt: AccountSignIn?
    @State private var sources: AutomaticSources?
    @State private var message: String?
    @State private var busy = false
    @State private var confirmDelete = false
    @State private var deleteTarget: LiveSession?
    @State private var deletionUnconfirmed = false
    @State private var confirmErase = false
    @State private var unassignedData = false
    @State private var confirmOlderErase = false
    @State private var showPrivacySummary = false
    @State private var showMoveBackup = false
    @State private var editingName = false
    @State private var nameDraft = ""
    @State private var savedDisplayName = ""
    #if NEXTBUBBLE_SALES || NEXTBUBBLE_REVENUECAT
    @State private var manage = false
    #endif
    #if NEXTBUBBLE_SALES
    @State private var product: Product?
    @State private var storeMessage: String?
    @State private var awaitingDelivery = false
    #endif
    @Environment(\.colorScheme) private var appearance

    // Home suspends its profile watcher here. While a sign-in, purchase or
    // deletion is in flight, that operation owns the transition instead.
    private var watchedToken: String? {
        phase == .active && !busy ? session?.token : nil
    }

    private func watchLogin() async {
        guard let token = watchedToken else { return }
        while !Task.isCancelled, watchedToken == token {
            // Snapshot before checking the token so an extension revoking
            // access between those reads cannot leave us watching the guest.
            let owner = try? Vault.captureContext()
            let active = LiveSession.current()
            if active?.token != token {
                session = active
                attempt = nil
                carry.clear()
                confirmErase = false
                confirmDelete = false
                deleteTarget = nil
                deletionUnconfirmed = false
                checkedPilot = false
                message = nil
                if active == nil, LiveService.ready {
                    // Changing session cancels the watcher. Let the usual
                    // account operation prepare the new sign-in challenge.
                    run {
                        try await load()
                        if session == nil { message = accountText("Your session ended. Sign in again to use live replies.") }
                    }
                }
                return
            }
            do {
                if let owner { try await owner.waitForChange() }
                else { try await Task.sleep(for: .seconds(1)) }
            } catch { return }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let current = session, current.pendingDeletion == true {
                    deletionReminder(current)
                } else if let current = session {
                    signedIn(current)
                } else {
                    signInCard
                }
                if busy { ProgressView().frame(maxWidth: .infinity) }
                if let message {
                    Text(message).font(Quiet.text).accessibilityLabel(message)
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Quiet.stone, in: RoundedRectangle(cornerRadius: 16))
                }
                if session?.pendingDeletion != true {
                    #if NEXTBUBBLE_BETA_PREVIEW
                    Button("NextBubble Pro") { previewPlans = true }
                        .buttonStyle(FirstButton(secondary: true, height: 48, size: 16))
                        .accessibilityIdentifier("account.betaPlans")
                        .sheet(isPresented: $previewPlans) { BetaPlansPreview() }
                    #endif
                    accountNavigationRows
                    if showPrivacySummary {
                        whatLeavesCard
                    }
                    ExplanationLanguagePicker().id(session?.consentID ?? session?.account.accountID).disabled(busy)
                }
                if let current = session { accountActions(current) }
                DisclosureGroup(accountText("Privacy and data")) {
                    policies
                    localData
                }.font(Quiet.action).padding(.horizontal, 18)
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 30)
            .frame(maxWidth: 570).frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $showMoveBackup) {
            BubbleprintBackupSheet()
        }
        .background(Quiet.paper.ignoresSafeArea())
        .foregroundStyle(Quiet.ink)
        .tint(Quiet.teal)
        .refreshable { await perform { try await load() } }
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) { CompanionBack(label: setupChoice == nil ? accountText("Home") : accountText("Back")) }
        .task(id: watchedToken) { await watchLogin() }
        .onChange(of:session?.token, initial:true) { previous, current in
            if previous != nil && previous != current {
                proposedMode = nil
                offerAll = false
                #if NEXTBUBBLE_SALES || NEXTBUBBLE_REVENUECAT
                manage = false
                #endif
                #if NEXTBUBBLE_SALES
                product = nil
                storeMessage = nil
                awaitingDelivery = false
                #endif
                #if NEXTBUBBLE_REVENUECAT
                RevenueCatSandbox.shared.clear()
                #endif
            }
            sources = try? automaticSources()
        }
        .onDisappear { attempt = nil; authorizing = nil }
        .onChange(of: phase) { _, phase in
            guard phase == .active else { return }
            // The sandbox section owns foreground checks, including pending payments.
            guard session?.account.isFreePilot == true else { return }
            run { try await load() }
        }
        .task(id: session?.account.planDeadline) {
            // One refresh per new server deadline. Opening the page already
            // refreshes expired sessions. A failed request never restarts this task.
            guard let deadline = session?.account.planDeadline, deadline > Date() else { return }
            do { try await Task.sleep(for: .seconds(deadline.timeIntervalSinceNow)) }
            catch { return }
            guard !Task.isCancelled, session?.account.planDeadline == deadline else { return }
            lastPlanExpiry = deadline
            if phase == .active { await perform { try await load() } }
        }
        .task(id: session?.account.reset) {
            // Never keep yesterday’s meters visible if the app stays open overnight.
            guard let reset = session?.account.reset, reset > Date() else { return }
            do { try await Task.sleep(for: .seconds(reset.timeIntervalSinceNow)) }
            catch { return }
            guard !Task.isCancelled, session?.account.reset == reset else { return }
            lastAllowanceReset = reset
            if phase == .active { await perform { try await load() } }
        }
        .task(id: session?.account.pilotEnd) {
            guard let end = session?.account.pilotEnd, end > Date() else { return }
            do { try await Task.sleep(for: .seconds(end.timeIntervalSinceNow)) }
            catch { return }
            guard !Task.isCancelled, session?.account.pilotEnd == end else { return }
            checkedPilot = false
            if phase == .active { await perform { try await load() } }
        }
        .task {
            unassignedData = (try? Vault.hasUnassignedData()) == true
            savedDisplayName = (try? Vault.captureContext().withCurrent { try Vault.load().displayName }) ?? ""
            if LiveService.ready { await perform { try await load() } }
        }
        #if NEXTBUBBLE_SALES || NEXTBUBBLE_REVENUECAT
        .manageSubscriptionsSheet(isPresented:$manage)
        #endif
        #if NEXTBUBBLE_SALES
        .onReceive(NotificationCenter.default.publisher(for:StoreAccess.changed)) { _ in
            guard let prior = session, let active = try? StoreAccess.current(prior) else { return }
            session = active
            if prior.account.paid != active.account.paid {
                awaitingDelivery = false
                storeMessage = active.account.paid ? accountText("NextBubble Plus is active.") : accountText("NextBubble Plus is no longer active.")
            }
        }
        #endif
        .alert(accountText("Delete your NextBubble account and usage records?"), isPresented:$confirmDelete) {
            Button(accountText("Permanently delete account"),role:.destructive) {
                if let target = deleteTarget { run { try await disconnect(target, delete:true) } }
                deleteTarget = nil
            }
            Button(accountText("Cancel"),role:.cancel) { deleteTarget = nil }
        } message: {
            Text(accountText("This erases your chats, wording and settings on this iPhone immediately, even offline. Connect to delete the account and sign out everywhere. We keep an encrypted token and a coded ID until Apple disconnects or cleanup runs after seven days of retries. Signing in again may have to wait.")
                 + (showsBilling ? accountText(" Cancel subscriptions separately in the App Store.") : ""))
        }
        .alert(accountText("Couldn’t confirm account deletion"), isPresented:$deletionUnconfirmed) {
            if let current = session {
                Button(accountText("Retry deletion"),role:.destructive) { run { try await disconnect(current, delete:true) } }
                Button(accountText("Later"),role:.cancel) {}
            } else {
                Button(accountText("OK"),role:.cancel) {}
            }
        } message: {
            Text(session == nil
                 ? accountText("This account’s conversation data was erased from this iPhone. Your session ended. Sign in again to check the account.")
                 : accountText("This account’s conversation data was erased from this iPhone. Live replies are off. Check your connection and try again."))
        }
    }

    @ViewBuilder private func signedIn(_ current: LiveSession) -> some View {
        let shownName = savedDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                Text(verbatim: shownName.hasVisibleText ? shownName : accountText("Your account"))
                    .companionTitle()
                Spacer(minLength: 4)
                Button {
                    nameDraft = shownName
                    editingName.toggle()
                } label: {
                    Text(shownName.hasVisibleText ? "Edit name" : "Add name")
                        .font(Quiet.sans(13.5, .semibold))
                        .foregroundStyle(Quiet.deep)
                        .padding(.horizontal, 12).frame(minHeight: 34)
                        .background(Quiet.mint, in: Capsule())
                }
                .accessibilityIdentifier("account.editName")
            }
            if editingName {
                HStack(spacing: 8) {
                    TextField("First name", text: $nameDraft)
                        .font(Quiet.sans(15))
                        .submitLabel(.done).onSubmit { saveDisplayName(nameDraft) }
                        .padding(.horizontal, 14).frame(minHeight: 40)
                        .background(Quiet.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(Quiet.divider, lineWidth: 1))
                    Button("Save") { saveDisplayName(nameDraft) }
                        .font(Quiet.sans(14, .semibold)).foregroundStyle(Quiet.onTeal)
                        .padding(.horizontal, 16).frame(minHeight: 40)
                        .background(Quiet.teal, in: Capsule())
                        .disabled(!nameDraft.hasVisibleText)
                        .opacity(nameDraft.hasVisibleText ? 1 : 0.45)
                }
            }
            Text(accountText("Signed in with Apple")).font(Quiet.text).foregroundStyle(Quiet.muted)
        }.padding(.bottom, 6)
        // During setup, let people see the proposal before any plan or meter.
        let settingUp = setupChoice != nil || offerAll
        if settingUp { sharing(current) }
        #if NEXTBUBBLE_REVENUECAT
        // Keep the plan view mounted through approval and the first verified paid refresh.
        let showPlansFirst = plansFirst || current.account.proRequired == true
        if showPlansFirst { plans(current) }
        #endif
        if !current.account.requiresPro {
            allowance(current.account).disabled(busy)
        }
        if !settingUp { sharing(current) }
        #if NEXTBUBBLE_SALES
        if current.account.productID != nil || current.account.paid { subscription(current).disabled(busy) }
        #elseif NEXTBUBBLE_REVENUECAT
        if !showPlansFirst { plans(current) }
        #endif
    }

    #if NEXTBUBBLE_REVENUECAT
    @ViewBuilder private func plans(_ current: LiveSession) -> some View {
        if current.account.billingCustomerID != nil {
            AccountCard {
                SandboxPlans(current: current, session: $session, busy: $busy, manage: $manage,
                             stale: current.account.needsPlanRefresh(at: max(Date(), lastPlanExpiry)))
                    .id(current.account.billingCustomerID)
            }
        }
    }
    #endif

    private func sharing(_ current: LiveSession) -> some View {
        AccountCard {
            if offerAll && sources?.proposedMode == true && !current.consent {
                SetupPermissionChoice { approve($0, for: current) }
                    .id(current.account.accountID).disabled(busy)
                Button(accountText("Keep live replies off")) {
                    offerAll = false
                    proposedMode = nil
                    sources = try? automaticSources()
                }.buttonStyle(.borderless)
            } else {
                liveControls
            }
        }
    }

    private var signInCard: some View {
        AccountCard {
            if LiveService.ready {
                Text(accountText("Not signed in")).font(Quiet.sans(20, .semibold))
                // Outside setup, signing in turns on AI help. Say so before the tap.
                if setupChoice == nil {
                    Text(accountText("Signing in turns on AI help, which learns how you write. It automatically sends paused drafts, copied or selected text and text from screenshots you share to OpenAI. You can turn it off here anytime."))
                        .font(Quiet.sans(14)).foregroundStyle(Quiet.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("account.aiNotice")
                }
                if let challenge = attempt {
                    SignInWithAppleButton(.signIn) { request in
                        authorizing = challenge
                        request.requestedScopes = [.fullName]
                        request.nonce = challenge.nonce
                    } onCompletion: { result in
                        run {
                            defer { if authorizing == challenge { authorizing = nil } }
                            try await signIn(result, challenge)
                        }
                    }
                    .signInWithAppleButtonStyle(appearance == .dark ? .white : .black)
                    .frame(height: 52)
                    .clipShape(Capsule())
                    .task(id: challenge) {
                        guard await challenge.waitForIdleExpiry(),
                              self.attempt == challenge, authorizing != challenge else { return }
                        self.attempt = nil
                    }
                } else if !busy {
                    Button(accountText("Try connecting again")) { run { try await load() } }
                }
            } else {
                Text(accountText("Try it offline")).font(Quiet.sans(25, .semibold, relativeTo: .title2))
                Text(accountText("Live replies aren’t configured in this build. You can still practice offline."))
                    .foregroundStyle(.secondary)
            }
        }.disabled(busy)
    }

    private func accountActions(_ current: LiveSession) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { run { try await disconnect(current, delete:false) } } label: {
                Text(accountText("Sign out")).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading).contentShape(Rectangle())
            }.accessibilityHint(accountText("Hides your chats and wording until you sign back in here."))
            if current.pendingDeletion == true {
                Text(accountText("Signing out removes this reminder. It won’t retry deletion."))
                    .font(Quiet.caption).foregroundStyle(Quiet.muted).padding(.bottom, 14)
            } else {
                Divider()
                Button { requestDeletion(current) } label: {
                    Text(accountText("Delete account")).foregroundStyle(Quiet.danger)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading).contentShape(Rectangle())
                }
            }
        }
        .buttonStyle(.plain).font(Quiet.sans(16)).foregroundStyle(Quiet.ink).padding(.horizontal, 18)
        .background(Quiet.card, in: RoundedRectangle(cornerRadius: 24)).disabled(busy)
    }

    private var policies: some View {
        AccountCard {
            NavigationLink(accountText("How your data is used"), value: CompanionRoute.privacy)
                .frame(minHeight: 44)
            if let url = LiveService.privacy {
                Divider()
                Link(accountText("Privacy policy"), destination: url).frame(minHeight: 44)
            }
            Divider()
            Link(accountText("Terms of use"), destination: URL(string:"https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                .frame(minHeight: 44)
        }.font(Quiet.action)
    }

    @ViewBuilder private var localData: some View {
        AccountCard {
            Button(accountText("Erase chats and wording"), role:.destructive) { confirmErase = true }
                .disabled(busy)
                .alert(accountText("Erase conversation data on this iPhone?"), isPresented:$confirmErase) {
                    Button(accountText("Erase from this iPhone"), role:.destructive) {
                        do {
                            defer { session = LiveSession.current() }
                            carry.clear()
                            try LocalConversationData.erase(expected: session)
                            proposedMode = nil
                            sources = try? automaticSources()
                            let confirmation = accountText("Chats, captures, wording and local counts erased.")
                            message = confirmation
                            if session == nil, LiveService.ready {
                                // Erasure invalidated the guest context behind the old challenge.
                                attempt = nil
                                run {
                                    do { attempt = try await AccountSignIn.prepare() }
                                    catch { message = confirmation + accountText(" Reconnect to sign in again."); return }
                                    message = confirmation
                                }
                            }
                        } catch { message = error.localizedDescription }
                    }
                    Button(accountText("Cancel"), role:.cancel) {}
                } message: {
                    Text(session == nil
                         ? accountText("Removes chats, examples, captures, counts and preferences saved while signed out. This cannot be undone.")
                         : accountText("Removes this account’s chats, examples, captures, counts and preferences. Live replies turn off. This cannot be undone."))
                }

            Text(session == nil
                 ? accountText("Anyone using this app while signed out can see chats saved while signed out. Account chats stay separate.")
                 : accountText("You stay signed in. Your allowance, photos and messages in other apps are unchanged."))
                .font(Quiet.caption).foregroundStyle(Quiet.muted)
        }
        if unassignedData {
            AccountCard {
                Button(accountText("Erase earlier data"),role:.destructive) { confirmOlderErase = true }
                    .disabled(busy)
                    .alert(accountText("Erase data from earlier builds?"),isPresented:$confirmOlderErase) {
                        Button(accountText("Erase earlier data"),role:.destructive) {
                            do {
                                try Vault.eraseUnassignedData()
                                unassignedData = false
                                message = accountText("Earlier data erased.")
                            } catch { message = error.localizedDescription }
                        }
                        Button(accountText("Cancel"),role:.cancel) {}
                    } message: {
                        Text(accountText("This permanently deletes earlier data on this device, including any personal API key saved there. Older builds will lose access to it. Your current profiles stay intact."))
                    }

                Text(accountText("Earlier settings and chats stay separate from your account. They aren’t used for replies."))
                    .font(Quiet.caption).foregroundStyle(Quiet.muted)
            }
        }
    }

    private func requestDeletion(_ current: LiveSession) {
        deleteTarget = current
        confirmDelete = true
    }

    private func deletionReminder(_ current: LiveSession) -> some View {
        AccountCard {
            Text(accountText("Account deletion unconfirmed")).font(Quiet.headline)
            Text(accountText("Live replies are off. We won’t retry automatically. Reconnect and try again to finish deleting your account."))
            Button(accountText("Try deleting again"), role: .destructive) { requestDeletion(current) }
            Button(accountText("Dismiss reminder")) {
                run {
                    session = try current.markingDeletionPending(false)
                    proposedMode = nil
                    sources = try? automaticSources()
                    try await load()
                }
            }
            #if NEXTBUBBLE_SALES || NEXTBUBBLE_REVENUECAT
            if showsBilling { Button(accountText("Manage subscription")) { manage = true } }
            #endif
            Text(accountText("Dismissing this reminder won’t undo a deletion or turn on live replies. The reminder lasts only while you’re signed in."))
        }.disabled(busy)
    }

    private var showsBilling: Bool {
        #if NEXTBUBBLE_SALES
        session?.account.productID != nil || session?.account.paid == true
        #elseif NEXTBUBBLE_REVENUECAT
        session?.account.billingCustomerID != nil
        #else
        false
        #endif
    }

    private func automaticSources() throws -> AutomaticSources? {
        guard let session else { return nil }
        let context = try Vault.captureContext()
        return try context.withCurrent {
            _ = try StoreAccess.current(session)
            return try AutomaticSources(Vault.load(), proposing: proposedMode)
        }
    }

    private var accountNavigationRows: some View {
        VStack(spacing: 0) {
            Button { showMoveBackup = true } label: {
                accountNavRow("Move to a new iPhone", "Back up or restore your Bubbleprint")
            }
            Divider().padding(.leading, 18)
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showPrivacySummary.toggle() }
            } label: {
                accountNavRow("What leaves your iPhone", "Plain answers, in one place",
                              chevron: showPrivacySummary ? "chevron.down" : "chevron.right")
            }
            Divider().padding(.leading, 18)
            NavigationLink(value: CompanionRoute.needs) {
                accountNavRow("Help", "The keyboard stopped helping?")
            }
        }
        .buttonStyle(.plain)
        .background(Quiet.card, in: RoundedRectangle(cornerRadius: 22))
        .shadow(color: Quiet.divider, radius: 0, y: 1)
    }

    private func accountNavRow(_ title: String, _ detail: String, chevron: String = "chevron.right") -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title)).font(Quiet.sans(16, .semibold)).foregroundStyle(Quiet.ink)
                Text(LocalizedStringKey(detail)).font(Quiet.caption).foregroundStyle(Quiet.muted)
            }
            Spacer(minLength: 8)
            Image(systemName: chevron).font(.system(size: 13, weight: .semibold)).foregroundStyle(Quiet.muted)
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var whatLeavesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What leaves your iPhone").font(Quiet.headline).foregroundStyle(Quiet.ink)
            Text("Only what you ask help with, plus a few short notes from your Bubbleprint. Screenshots are read on this iPhone; only their text goes.")
                .font(Quiet.sans(14)).foregroundStyle(Quiet.ink).lineSpacing(2)
            Text("Your conversations, people and the examples behind your Bubbleprint stay here.")
                .font(Quiet.sans(14)).foregroundStyle(Quiet.ink).lineSpacing(2)
            Text("AI provider: OpenAI, through NextBubble’s service.")
                .font(Quiet.sans(13.5)).foregroundStyle(Quiet.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(Quiet.card, in: RoundedRectangle(cornerRadius: 22))
        .shadow(color: Quiet.divider, radius: 0, y: 1)
    }

    @ViewBuilder private var liveControls: some View {
        Toggle(isOn: Binding(get: { session?.consent == true }, set: { enabled in
            do {
                let owner = try Vault.captureContext()
                changeHelp(enabled, owner: owner)
            } catch { message = error.localizedDescription }
        })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(accountText("AI help")).font(Quiet.sans(16, .semibold))
                Text("Off means it’s a normal keyboard.").font(Quiet.caption).foregroundStyle(Quiet.muted)
            }
        }
        .disabled(busy && session?.consent != true)
        .accessibilityIdentifier("AI help")
        if session?.consent != true {
            Text(accountText("When AI help is on, it automatically sends paused drafts, copied or selected text and text from screenshots you share to OpenAI."))
                .font(Quiet.caption).foregroundStyle(Quiet.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func changeHelp(_ enabled: Bool, owner: Vault.CaptureContext) {
        do {
            guard let current = session, current.pendingDeletion != true,
                  try StoreAccess.current(current).consentID == current.consentID else {
                throw TranslateIssue(accountText("Your account changed. Check your settings again."))
            }
            try LiveHelpChoice.save(enabled, for: owner)
            session = LiveSession.current()
            carry.advance(from: owner, to: session)
            proposedMode = nil
            sources = try automaticSources()
            message = nil
        } catch {
            session = LiveSession.current()
            message = error.localizedDescription
        }
    }

    private func approve(_ permissions: SetupPermissions, for current: LiveSession) {
        do {
            let owner = try Vault.captureContext()
            guard current.consent == false, current.pendingDeletion != true,
                  current.token == session?.token, current.consentID == session?.consentID,
                  offerAll, sources?.proposedMode == true, try automaticSources() == sources,
                  try StoreAccess.current(current).consentID == current.consentID else {
                throw TranslateIssue(accountText("Your account changed. Check your settings again."))
            }
            try permissions.apply(to: owner)
            session = try current.settingConsent(true, pasteboardVersion: UIPasteboard.general.changeCount)
            permissions.finishDiagnostics()
            carry.advance(from: owner, to: session)
            carry.applied(permissions)
            offerAll = false
            proposedMode = nil
            sources = try automaticSources()
            message = nil
        } catch {
            session = LiveSession.current()
            sources = try? automaticSources()
            message = error.localizedDescription
        }
    }

    private func meter(_ title: String, _ key: KeyPath<Allowance, Int>, in account: LiveAccount) -> some View {
        let left = account.remaining[keyPath: key]
        let cap = account.cap[keyPath: key]
        let held = account.held?[keyPath: key] ?? 0
        let detail = held > 0 ? accountText("%@ left · %@ pending", left.formatted(), held.formatted()) : accountText("%@ of %@ left", left.formatted(), cap.formatted())
        let fill = cap > 0 ? min(1, max(0, CGFloat(left) / CGFloat(cap))) : 0
        let vertical = typeSize.isAccessibilitySize
        let layout = vertical ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                              : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return VStack(alignment: .leading, spacing: 5) {
            layout {
                Text(title).accessibilityLabel("\(title), \(detail)")
                if !vertical { Spacer(minLength: 0) }
                Text(detail).monospacedDigit().foregroundStyle(Quiet.muted)
                    .accessibilityHidden(true)
            }.font(Quiet.sans(14)).foregroundStyle(Quiet.muted)
            GeometryReader { proxy in
                Capsule().fill(Quiet.stone)
                    .overlay(alignment: .leading) {
                        Capsule().fill(Quiet.teal).frame(width: proxy.size.width * fill)
                    }
            }.frame(height: 8).accessibilityHidden(true)
        }
    }

    private func allowance(_ account: LiveAccount) -> some View {
        let end = account.pilotEnd
        let stale = account.needsPlanRefresh(at: max(Date(), lastPlanExpiry))
            || account.reset <= max(Date(), lastAllowanceReset)
            || (end.map { !checkedPilot || $0 <= Date() } ?? false)
        #if NEXTBUBBLE_REVENUECAT
        let paidName = "NextBubble Pro"
        #else
        let paidName = "NextBubble Plus"
        #endif
        let trial = account.revenueCat?.period == .trial
        #if NEXTBUBBLE_REVENUECAT_PRODUCTION
        let freeTitle = String(localized: "Free plan")
        #else
        let freeTitle = String(localized: "Free beta")
        #endif
        let title = showsBilling && account.paid ? paidName + (trial ? accountText(" · trial") : "") :
            end == nil ? freeTitle : accountText("Tester allowance")
        return AccountCard {
            if stale {
                Text(accountText("Daily allowance")).font(Quiet.headline)
                Text(accountText("Refresh to check your current allowance."))
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(title).font(Quiet.sans(22, .semibold)).tracking(-0.22).fixedSize()
                        Spacer(minLength: 4)
                        resetTime(account).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(Quiet.sans(22, .semibold)).tracking(-0.22)
                        resetTime(account)
                    }
                }
                Text("\(account.cap.reply) sets of replies, \(account.cap.guidance) second opinions and \(account.cap.translation) translations a day.")
                    .font(Quiet.sans(14)).foregroundStyle(Quiet.muted).fixedSize(horizontal: false, vertical: true)
                if let plan = account.revenueCat, account.paid, account.billingVerificationPending != true {
                    let date = plan.expiresAt.formatted(date: .abbreviated, time: .omitted)
                    Text(plan.period == .grace ? accountText("Check payment by %@", date) :
                         plan.renews == true ? accountText("Renews %@", date) : accountText("Ends %@", date))
                        .font(Quiet.sans(14)).foregroundStyle(Quiet.muted)
                }
                if account.billingVerificationPending == true {
                    Text(accountText("Free limits apply until access is verified.")).font(Quiet.text)
                }
                if let end {
                    Text(accountText("Free tester access until %@. No charge when it ends.", end.formatted(date:.abbreviated, time:.shortened)))
                        .font(Quiet.text)
                }
                meter(accountText("Language previews"), \.translation, in: account)
                    .accessibilityHint(accountText("Translations and Rewrite share the language preview allowance."))
                meter(accountText("Reply requests"), \.reply, in: account)
                meter(accountText("Second opinions"), \.guidance, in: account)
                if let held = account.held, held.reply > 0 || held.translation > 0 || held.guidance > 0 {
                    Text(accountText("A pending use is returned if the service receives your cancellation before sending any text back."))
                        .font(Quiet.caption).foregroundStyle(Quiet.muted)
                }
            }
            if stale || account.billingVerificationPending == true {
                Button(accountText("Refresh allowance")) { run { try await load() } }
                    .font(Quiet.action).frame(minHeight: 44)
            }
            if account.isFreePilot {
                Divider()
                DisclosureGroup(accountText("Tester ID")) {
                    Text(accountText("This ID identifies your account. Share it privately only with the NextBubble team to request extra test access."))
                        .font(Quiet.text)
                    Text(account.accountID.uuidString.lowercased())
                        .font(.callout.monospaced()).textSelection(.enabled)
                }.id(account.accountID)
            }
        }
    }

    private func resetTime(_ account: LiveAccount) -> some View {
        Button {
            run { try await load() }
        } label: {
            Text(accountText("Resets at %@", account.reset.formatted(date: .omitted, time: .shortened)))
                .font(Quiet.caption).foregroundStyle(Quiet.muted).frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("allowance.refresh")
        .accessibilityHint(accountText("Refresh allowance"))
    }

    #if NEXTBUBBLE_SALES
    private func subscription(_ signedIn: LiveSession) -> some View {
        let account = signedIn.account
        return AccountCard {
            if !account.paid {
                Text("NextBubble Plus").font(Quiet.headline)
                Text(accountText("%@ reply requests, %@ deeper reads and %@ language previews each day.", account.plus.reply.formatted(), account.plus.guidance.formatted(), account.plus.translation.formatted()))
                if let product, let price = StoreAccess.price(for:product,account:account), LiveService.privacy != nil {
                    Text(price).font(.title3.bold())
                    Text(accountText("Your Apple Account is charged at confirmation. Renews automatically until canceled. Manage or cancel in the App Store."))
                        .font(Quiet.text)
                    if AppStore.canMakePayments {
                        Button(accountText("Subscribe to Plus")) {
                            checkPurchase(signedIn) { try await StoreAccess.purchase(product, for:signedIn) }
                        }.disabled(awaitingDelivery)
                    } else { Text(StoreAccess.Issue.restricted.localizedDescription) }
                } else if !busy {
                    Text(accountText("Subscription pricing is unavailable.")).foregroundStyle(.secondary)
                    Button(accountText("Reload price")) { run { try await load() } }
                }
            }
            if let storeMessage { Text(storeMessage).font(Quiet.text) }
            Button(accountText("Restore purchases")) {
                checkPurchase(signedIn) {
                    _ = try StoreAccess.current(signedIn)
                    try await AppStore.sync()
                    let restored = try await StoreAccess.restoreCurrent(signedIn)
                    if restored == nil {
                        awaitingDelivery = false
                        storeMessage = accountText("No active subscription found for this Apple Account.")
                    }
                    return restored
                }
            }.disabled(account.productID == nil || account.appAccountToken == nil)
            Button(accountText("Manage subscription")) { manage = true }
        }
    }

    private func checkPurchase(_ expected: LiveSession,
                               action: @escaping @MainActor () async throws -> LiveSession?) {
        run {
            storeMessage = nil
            do {
                guard let result = try await action() else { return }
                let active = try StoreAccess.current(result)
                session = active
                awaitingDelivery = false
                storeMessage = active.account.paid ? accountText("NextBubble Plus is active.") : accountText("This subscription is no longer active.")
            } catch StoreKitError.userCancelled {
                return
            } catch {
                guard let active = try? StoreAccess.current(expected) else {
                    session = LiveSession.current()
                    product = nil
                    message = accountText("Your account changed. Check your account and restore purchases.")
                    return
                }
                session = active
                let problem = error as? StoreAccess.Issue ?? .retry
                awaitingDelivery = [.pending, .retry, .invalid, .rejected].contains(problem)
                storeMessage = problem.localizedDescription
            }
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
            // An unconfirmed deletion must remain actionable offline. Do not
            // refresh the balance, restore a purchase or retry on appearance.
            if current.pendingDeletion == true { session = current; return }
            #if NEXTBUBBLE_SALES
            await StoreAccess.recover()
            #endif
            do {
                session = try await StoreAccess.refresh(current)
                checkedPilot = session?.account.isFreePilot == true
            } catch {
                checkedPilot = false
                if error.localizedDescription == LiveService.signIn {
                    try current.remove()
                    session = nil
                    message = accountText("Your session ended. Sign in again to use live replies.")
                    try await load()
                    return
                }
                throw error
            }
            #if NEXTBUBBLE_SALES
            product = nil
            if let id = session?.account.productID, session?.account.paid == false {
                let found = try? await Product.products(for:[id]).first
                if let active = try? StoreAccess.current(current), active.account.productID == id {
                    product = found
                }
            }
            #endif
        } else {
            session = nil
            attempt = nil
            attempt = try await AccountSignIn.prepare()
        }
    }

    private func signIn(_ result: Result<ASAuthorization,Error>, _ challenge: AccountSignIn) async throws {
        guard challenge == attempt else { return }
        guard case .success(let auth) = result, let item = auth.credential as? ASAuthorizationAppleIDCredential,
              let data = item.authorizationCode, let code = String(data:data,encoding:.utf8) else {
            try await load()
            return
        }
        defer { if attempt == challenge { attempt = nil } }
        let guest = try Vault.captureContext()
        let declined = ActivityLearning.declined(guest)
        let current = try await challenge.exchange(code:code) { attempt == challenge }
        #if NEXTBUBBLE_SALES
        product = nil
        storeMessage = nil
        awaitingDelivery = false
        #endif
        carry.advance(from: guest, to: current)
        if let activeOwner = try? Vault.captureContext(), activeOwner.hasLogin {
            if let given = item.fullName?.givenName?.trimmingCharacters(in: .whitespacesAndNewlines),
               !given.isEmpty {
                try? activeOwner.withCurrent {
                    var prefs = try Vault.load()
                    if prefs.displayName.isEmpty {
                        prefs.displayName = String(given.prefix(40))
                        try Vault.save(prefs)
                    }
                }
            }
            savedDisplayName = (try? activeOwner.withCurrent { try Vault.load().displayName }) ?? ""
            // Keep AI help and Bubbleprint learning on automatically after signing in
            // (outside initial setup where SetupChoice handles explicit setup flow).
            // The sign-in card explains this first. "Don't learn from me" still wins.
            if setupChoice == nil {
                try? LiveHelpChoice.save(true, for: activeOwner)
                if !declined, let consentedOwner = try? Vault.captureContext(), consentedOwner.hasLogin && consentedOwner.consent {
                    try? PortraitLearning.enable(consentedOwner)
                }
            }
        }
        proposedMode = challenge.proposedMode(from: setupChoice.map { ($0.owner,$0.mode.automatic) })
        offerAll = proposedMode == true && setupChoice?.mode == .full
        checkedPilot = current.account.isFreePilot
        session = LiveSession.current() ?? current
        sources = try? automaticSources()
        message = nil
    }

    private func saveDisplayName(_ value: String) {
        let clean = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !clean.isEmpty, let activeOwner = try? Vault.captureContext() else { return }
        savedDisplayName = clean
        editingName = false
        try? activeOwner.withCurrent {
            var prefs = try Vault.load()
            prefs.displayName = clean
            try Vault.save(prefs)
        }
    }

    private func disconnect(_ current: LiveSession, delete: Bool) async throws {
        // Stop sharing immediately, even when the network is unavailable.
        let paused = delete
            ? try current.markingDeletionPending(true)
            : try current.settingConsent(false, pasteboardVersion: 0)
        session = paused
        #if NEXTBUBBLE_REVENUECAT
        RevenueCatSandbox.shared.clear()
        #endif
        carry.clear()
        if delete {
            // Deleting remotely first can strand the only copy of the account
            // identifier needed to finish local cleanup after an interruption.
            try Vault.eraseAccountData(host:paused.host, id:paused.account.accountID)
            do {
                let result: [String:Bool] = try await LiveService.call("account", method:"DELETE", token:paused.token)
                guard result["ok"] == true else { throw TranslateIssue(accountText("Couldn’t confirm deletion.")) }
            } catch {
                // A network failure keeps the login and revoked consent intact.
                // A rejected credential cannot be used to retry this request.
                session = LiveSession.current().flatMap { $0.token == paused.token ? $0 : nil }
                message = accountText("Account deletion wasn’t confirmed. Conversation data was cleared on this iPhone.")
                deletionUnconfirmed = true
                return
            }
            #if NEXTBUBBLE_REVENUECAT
            // A failed remote deletion can be dismissed. Keep the pending
            // marker until the server actually confirms account deletion.
            try Vault.eraseCheckout(host:paused.host, id:paused.account.accountID)
            #endif
        }
        try paused.remove()
        session = nil
        #if NEXTBUBBLE_SALES
        product = nil
        storeMessage = nil
        #endif
        if !delete {
            do {
                let _: [String:Bool] = try await LiveService.call("logout", token:paused.token)
            } catch {
                message = accountText("Signed out on this iPhone. Couldn’t confirm sign-out with the service.")
                return
            }
        }
        let confirmation = delete ? accountText("Account deleted. This account’s data was erased from this iPhone.") : accountText("You’re signed out.")
        message = confirmation
        // Failure to fetch the next sign-in challenge cannot undo deletion.
        do { try await load() }
        catch { message = confirmation + accountText(" Reconnect to sign in again.") }
    }
}
