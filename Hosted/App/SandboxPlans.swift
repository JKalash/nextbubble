#if NEXTBUBBLE_REVENUECAT
import SwiftUI
import StoreKit

// Plain test controls only. Never compiled into the free or direct StoreKit app.
struct SandboxPlans: View {
    let current: LiveSession
    @Binding var session: LiveSession?
    @Binding var busy: Bool
    @Binding var manage: Bool
    @State private var offers: [RevenueCatSandbox.Offer] = []
    @State private var notice: String?
    @State private var awaitingVerification = false
    @Environment(\.scenePhase) private var phase

    private var catalog: RevenueCatSandbox.Catalog? {
        func setting(_ key: String) -> String? {
            guard let text = Bundle.main.object(forInfoDictionaryKey:key) as? String,
                  !text.isEmpty, !text.hasPrefix("$(") else { return nil }
            return text
        }
        guard let key = setting("NBRevenueCatPublicKey"), key.hasPrefix("appl_"),
              let month = setting("NBRevenueCatMonthlySKU"), let year = setting("NBRevenueCatAnnualSKU"),
              year != month, LiveService.privacy != nil else { return nil }
        return .init(publicKey:key, monthlySKU:month, annualSKU:year)
    }

    var body: some View {
        Section("Subscription testing · Sandbox") {
            if let plan = current.account.revenueCat {
                Text(plan.plan == .annual ? "Annual Plus" : "Monthly Plus")
                let end = plan.expiresAt.formatted(date:.abbreviated, time:.shortened)
                switch plan.period {
                case .trial: Text("Trial ends \(end)")
                case .grace: Text("Payment issue. Grace period ends \(end).")
                case .paid: Text(plan.renews == true ? "Renews \(end)" : "Current period ends \(end)")
                }
                if plan.renews == false { Text("Automatic renewal is off.") }
            }
            if current.account.billingVerificationPending == true {
                Text("We couldn’t verify your subscription. Free limits apply for now. Check purchase status before buying again.")
            }
            Text("Checking purchase status shares a random account ID with RevenueCat. Checking offers or restoring also shares Apple purchase data, your device’s vendor ID when available, device details, language preferences and storefront. No chat text is included.")
                .font(.footnote)
            Text("Purchase updates can continue after sign-out while this app runs. Deleting your account flags this test ID for separate cleanup. RevenueCat’s records may remain.")
                .font(.footnote)
            if let catalog {
                if !current.account.paid && !awaitingVerification && current.account.billingVerificationPending != true {
                    Button("Check sandbox offers") {
                        perform {
                            offers = try await RevenueCatSandbox.shared.load(for:current, catalog:catalog)
                        }
                    }
                    ForEach(offers, id:\.sku) { offer in
                        VStack(alignment:.leading, spacing:8) {
                            Text(offer.plan == .annual ? "Annual" : "Monthly").bold()
                            if let trial = offer.trialDuration { Text("Free for \(trial), then") }
                            Text("\(offer.localizedPrice) every \(offer.localizedPeriod)").bold()
                            Text("Renews automatically unless cancelled in the App Store. Sandbox transactions use simulated charges.").font(.footnote)
                            Button(offer.trialDuration == nil ? "Test subscription" : "Test free trial") {
                                purchase(offer)
                            }.buttonStyle(.bordered)
                        }
                    }
                }
                Button("Restore purchases") {
                    perform {
                        offers = []
                        let restored = try await RevenueCatSandbox.shared.restore(for:current, catalog:catalog, refresh:refresh)
                        session = restored
                        notice = "Access restored."
                        awaitingVerification = false
                    }
                }
            } else {
                Text("This build is missing sandbox configuration.")
            }
            Button("Check purchase status") { check() }
            Button("Manage subscription") { manage = true }
            if let notice { Text(notice).font(.footnote) }
        }
        .disabled(busy)
        .onChange(of: phase) { _, value in
            guard value == .active, !busy else { return }
            if awaitingVerification { check() }
            else {
                perform { session = try await StoreAccess.refresh(current) }
            }
        }
        .onChange(of: manage) { wasPresented, presented in
            if wasPresented && !presented && !busy { check() }
        }
    }

    private func refresh(_ expected: LiveSession) async throws -> LiveSession {
        let active = try StoreAccess.current(expected)
        guard active.pendingDeletion != true else { throw RevenueCatSandbox.Issue.accountChanged }
        let account: LiveAccount = try await LiveService.call("billing/refresh",data:[:],token:active.token)
        guard account.billingCustomerID == active.account.billingCustomerID,
              (account.revenueCat != nil) == account.paid,
              try StoreAccess.current(active).pendingDeletion != true else { throw RevenueCatSandbox.Issue.verification }
        return try StoreAccess.update(active, with:account)
    }

    private func check() {
        perform {
            session = try await refresh(current)
            awaitingVerification = false
            offers = []
            notice = session?.account.paid == true ? "Access verified." : "No active purchase found."
        }
    }

    private func purchase(_ offer: RevenueCatSandbox.Offer) {
        perform {
            offers = []
            do {
                if let result = try await RevenueCatSandbox.shared.purchase(offer, for:current, refresh:refresh) {
                    session = result
                    notice = "Access verified."
                } else {
                    notice = "Purchase cancelled."
                }
            } catch let issue as RevenueCatSandbox.Issue {
                // A stale offer can be reloaded immediately. Only an attempted
                // payment should block another checkout pending reconciliation.
                switch issue {
                case .pending, .verification: awaitingVerification = true
                default: break
                }
                throw issue
            }
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        notice = nil
        Task { @MainActor in
            defer { busy = false }
            do { try await action() }
            catch {
                guard session?.token == current.token else { return }
                session = LiveSession.current()
                offers = []
                notice = error.localizedDescription
            }
        }
    }
}
#endif
