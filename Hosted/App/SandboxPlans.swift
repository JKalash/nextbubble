#if NEXTBUBBLE_REVENUECAT
import SwiftUI
import StoreKit

// Sandbox controls only. Never compiled into the free or direct StoreKit app.
struct SandboxPlans: View {
    let current: LiveSession
    @Binding var session: LiveSession?
    @Binding var busy: Bool
    @Binding var manage: Bool
    let stale: Bool
    @State private var offers: [RevenueCatSandbox.Offer] = []
    @State private var selectedSKU: String?
    @State private var notice: String?
    @State private var noticeIsSuccess = false
    @State private var checkout: RevenueCatSandbox.Checkout?
    @State private var resumePending = true
    @State private var confirmDecline = false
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
        Section(accountText("Subscription testing · Sandbox")) {
            if stale {
                Text(accountText("Check purchase status to confirm your current subscription."))
            } else if let plan = current.account.revenueCat {
                Text(plan.plan == .annual ? accountText("Annual Pro") : accountText("Monthly Pro"))
                let end = plan.expiresAt.formatted(date:.abbreviated, time:.shortened)
                switch plan.period {
                case .trial: Text(accountText("Trial ends %@", end))
                case .grace: Text(accountText("Payment issue. Grace period ends %@.", end))
                case .paid: Text(plan.renews == true ? accountText("Renews %@", end) : accountText("Current period ends %@", end))
                }
                if plan.renews == false { Text(accountText("Automatic renewal is off.")) }
            }
            if !current.account.paid, checkout == .approval || checkout == .verifying {
                Text(checkout == .approval ? accountText("Waiting for Apple approval") : accountText("Checking a previous purchase")).bold()
                Text(current.account.requiresPro ? accountText("You can keep typing while you wait.") :
                     accountText("If Apple approved the purchase, check its status or restore it. You can keep using free replies while you wait."))
                Button(accountText("Apple declined or cancelled the request")) { confirmDecline = true }
                    .confirmationDialog(accountText("Did Apple confirm the request was declined or cancelled?"),
                                        isPresented:$confirmDecline, titleVisibility:.visible) {
                        Button(accountText("Yes, check again and clear the reminder")) { check(declined:true) }
                        Button(accountText("Keep waiting"),role:.cancel) {}
                    } message: {
                        Text(accountText("This only clears the reminder after a fresh check. It won’t cancel an Apple purchase."))
                    }
            } else if current.account.billingVerificationPending == true {
                Text(current.account.requiresPro ? accountText("Check your subscription before trying again.") :
                     accountText("We couldn’t verify your subscription. Free limits apply for now. Check purchase status before buying again."))
            }
            if current.account.requiresPro && !stale && checkout == .ready && current.account.billingVerificationPending != true {
                Text(accountText("Keep using AI after practice with Pro. You can always type without a subscription."))
                    .font(Quiet.text)
            }
            Text(accountText("RevenueCat links Apple purchases to a random ID for your account to verify access and measure subscription activity. Checking offers or restoring also shares device details, your vendor ID when available, language preferences and storefront. No chat text is included."))
                .font(.footnote)
            Text(accountText("Purchase updates can continue after sign-out while this app runs. Deleting your account flags this test ID for separate cleanup. RevenueCat’s records may remain."))
                .font(.footnote)
            if let catalog {
                if !stale && !current.account.paid && checkout == .ready && current.account.billingVerificationPending != true {
                    if offers.isEmpty {
                        Button(accountText("Try Pro")) {
                            perform {
                                let loaded = try await RevenueCatSandbox.shared.load(for:current, catalog:catalog)
                                offers = loaded.sorted { $0.plan == .annual && $1.plan != .annual }
                                selectedSKU = offers.first?.sku
                            }
                        }
                        .buttonStyle(FirstButton(height: 52, size: 16))
                        .accessibilityHint(accountText("Check sandbox offers. This won’t start a purchase."))
                    }
                }
                Button(accountText("Restore purchases")) { restore(catalog) }
            } else {
                Text(accountText("This build is missing sandbox configuration."))
            }
            Button(accountText("Check purchase status")) { check() }
            Button(accountText("Manage subscription")) { manage = true }
            if let notice, !noticeIsSuccess || (!stale && current.account.paid) { Text(notice).font(.footnote) }
        }
        .sheet(isPresented: Binding(get: {
            !offers.isEmpty && checkout == .ready && !stale && !current.account.paid
                && current.account.billingVerificationPending != true
        }, set: { showing in
            if !showing { offers = []; selectedSKU = nil }
        })) {
            ScrollView {
                planPicker.padding(22).padding(.top, 12)
            }
            .background(Quiet.paper.ignoresSafeArea())
            .foregroundStyle(Quiet.ink)
            .presentationDragIndicator(.visible)
            .disabled(busy)
        }
        .disabled(busy)
        .onChange(of: busy, initial:true) { _, working in
            if !working { resumeCheckout() }
        }
        .onChange(of: phase) { _, value in
            guard value == .active, !busy else { return }
            if checkout != .ready { check() }
            else { perform { session = try await StoreAccess.refresh(current) } }
        }
        .onChange(of: manage) { wasPresented, presented in
            if wasPresented && !presented && !busy { check() }
        }
    }

    private func restore(_ catalog: RevenueCatSandbox.Catalog) {
        perform {
            offers = []
            session = try await RevenueCatSandbox.shared.restore(for:current, catalog:catalog, refresh:refresh)
            noticeIsSuccess = true
            notice = accountText("Access restored.")
        }
    }

    private func comparison(_ title: String, _ free: Int, _ pro: Int) -> some View {
        GridRow {
            Text(title)
            if !current.account.requiresPro { Text(free.formatted()) }
            Text(pro.formatted()).foregroundStyle(Quiet.deep).bold()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(current.account.requiresPro ? "\(title), Pro \(pro)" :
                            "\(title), \(accountText("Free")) \(free), Pro \(pro)")
    }

    private var planPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: "NextBubble Pro").font(Quiet.headline).foregroundStyle(Quiet.teal)
            Text(current.account.requiresPro ? accountText("Try NextBubble Pro") : accountText("More room on busy days."))
                .font(Quiet.sans(30, .semibold, relativeTo: .title)).accessibilityAddTraits(.isHeader)
            Text(current.account.requiresPro ?
                 accountText("Keep using AI after practice with Pro. You can always type without a subscription.") :
                 accountText("Every feature stays on Free. Pro raises your daily limits."))
                .font(Quiet.text).foregroundStyle(Quiet.muted)
            if let daily = offers.first(where: { $0.sku == selectedSKU })?.daily {
                let free = current.account.cap
                Grid(horizontalSpacing: 14, verticalSpacing: 10) {
                    GridRow {
                        Text(accountText("Each day")).gridColumnAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !current.account.requiresPro { Text(accountText("Free")) }
                        Text(verbatim: "Pro").foregroundStyle(Quiet.deep)
                    }.font(Quiet.sans(14, .bold))
                    Divider().gridCellUnsizedAxes(.horizontal)
                    comparison(accountText("Language previews"), free.translation, daily.translation)
                    comparison(accountText("Reply requests"), free.reply, daily.reply)
                    comparison(accountText("Second opinions"), free.guidance, daily.guidance)
                }
                .font(Quiet.sans(14)).monospacedDigit().padding(16)
                .background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("subscription.offer.dailyLimits")
            }
            ForEach(offers, id: \.sku) { offer in
                let selected = offer.sku == selectedSKU
                Button { selectedSKU = offer.sku } label: {
                    HStack {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? Quiet.teal : Quiet.muted).accessibilityHidden(true)
                        Text(offer.plan == .annual ? accountText("Yearly") : accountText("Monthly")).font(Quiet.sans(15, .bold))
                        Spacer()
                        Text(offer.localizedPrice).font(Quiet.text).foregroundStyle(Quiet.muted)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12).frame(minHeight: 44)
                    .background(selected ? Quiet.mint : Quiet.card, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(
                        selected ? Quiet.teal : Quiet.divider, lineWidth: selected ? 1.5 : 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(offer.plan == .annual ? "plan.year" : "plan.month")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            if let offer = offers.first(where: { $0.sku == selectedSKU }) {
                VStack(alignment: .leading, spacing: 2) {
                    if let trial = offer.trialDuration { Text(accountText("Free for %@, then", trial)).font(Quiet.text) }
                    Text(accountText("%@ every %@", offer.localizedPrice, offer.localizedPeriod)).font(Quiet.headline)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("subscription.offer.terms")
                Text(accountText("Renews automatically unless cancelled in the App Store. Sandbox transactions use simulated charges.")).font(Quiet.caption)
                Button(offer.trialDuration == nil ? accountText("Test subscription") : accountText("Test free trial")) {
                    purchase(offer)
                }.buttonStyle(FirstButton(height: 52, size: 16))
            }
            ViewThatFits(in: .horizontal) {
                HStack { actions }
                VStack { actions }
            }.font(Quiet.sans(14, .semibold)).foregroundStyle(Quiet.deep).frame(maxWidth: .infinity)
            if let privacy = LiveService.privacy {
                HStack(spacing: 16) {
                    Link(accountText("Terms of use"), destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                    Link(accountText("Privacy policy"), destination: privacy)
                }.font(Quiet.caption).foregroundStyle(Quiet.teal).frame(maxWidth: .infinity, minHeight: 44)
            }
        }.firstArrival()
    }

    @ViewBuilder private var actions: some View {
        Button(accountText("Not now")) { offers = []; selectedSKU = nil }
            .frame(minHeight: 44)
        if let catalog {
            Button(accountText("Restore purchases")) { restore(catalog) }
                .frame(minHeight: 44)
        }

    }

    private func refresh(_ expected: LiveSession) async throws -> LiveSession {
        let active = try StoreAccess.current(expected)
        guard active.pendingDeletion != true else { throw RevenueCatSandbox.Issue.accountChanged }
        let account: LiveAccount = try await LiveService.call("billing/refresh",data:[:],token:active.token)
        guard account.billingCustomerID == active.account.billingCustomerID,
              (account.revenueCat != nil) == account.paid, !account.needsPlanRefresh(),
              try StoreAccess.current(active).pendingDeletion != true else { throw RevenueCatSandbox.Issue.verification }
        return try StoreAccess.update(active, with:account)
    }

    private func resumeCheckout() {
        guard !busy, let active = try? StoreAccess.current(current) else { return }
        do {
            checkout = try RevenueCatSandbox.Checkout.afterRefresh(active)
            guard resumePending, phase == .active else { return }
            resumePending = false
            if checkout != .ready { check() }
        } catch {
            checkout = nil
            notice = accountText("Couldn’t read the purchase status. Unlock this iPhone and check again.")
        }
    }

    private func check(declined: Bool = false) {
        resumePending = false
        perform {
            offers = []
            let updated = try await refresh(current)
            session = updated
            checkout = try RevenueCatSandbox.Checkout.afterRefresh(updated, declined:declined)
            if updated.account.paid {
                noticeIsSuccess = true
                notice = accountText("Access verified.")
            } else if updated.account.billingVerificationPending == true {
                // The unverified banner is authoritative. A failed check
                // cannot establish inactivity or imply an approval reminder.
                notice = nil
            } else if checkout == .ready {
                notice = accountText("No active purchase found.")
            } else {
                notice = accountText("No active subscription yet. We’ll keep the reminder.")
            }
        }
    }

    private func purchase(_ offer: RevenueCatSandbox.Offer) {
        perform {
            offers = []
            if let result = try await RevenueCatSandbox.shared.purchase(offer, for:current, refresh:refresh) {
                session = result
                noticeIsSuccess = true
                notice = accountText("Access verified.")
            } else {
                notice = accountText("Purchase cancelled.")
            }
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        notice = nil
        noticeIsSuccess = false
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
