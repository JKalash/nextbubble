#if NEXTBUBBLE_REVENUECAT
#if NEXTBUBBLE_SALES || !NEXTBUBBLE_HOSTED
#error("RevenueCat requires the separate hosted sandbox target without direct StoreKit billing.")
#endif
import Foundation
import RevenueCat
import StoreKit

/// The SDK owns transaction delivery in this build. Only the server can update allowances.
/// Configure lazily after sign-in, on a verified sandbox installation.
@MainActor
final class RevenueCatSandbox {
    static let shared = RevenueCatSandbox()
    private init() {}

    struct Catalog: Equatable {
        let publicKey: String
        let monthlySKU: String
        let annualSKU: String
    }

    private struct Connection: Decodable {
        let billingCustomerID: UUID
        let monthlySKU, annualSKU: String
        let knownPurchase: Bool
        let plus: Allowance
    }

    struct Offer: Equatable {
        let daily: Allowance
        enum Plan { case monthly, annual }
        let plan: Plan
        let sku: String
        let localizedPrice: String
        let localizedPeriod: String
        let trialDuration: String?
        fileprivate let generation: UUID
        fileprivate let offeringID: String
        // Two storefronts can render different currencies with the same symbol.
        // Compare the underlying terms as well as what was on screen.
        fileprivate let packageID: String
        fileprivate let groupID: String
        fileprivate let price: Decimal
        fileprivate let currency: String
        fileprivate(set) var trialPeriod: DateComponents? = nil
        fileprivate(set) var trialPrice: String? = nil

        /// Compare standard recurring prices only, never trial days or mixed storefronts.
        func annualSavingsPercent(comparedWith monthly: Offer) -> Int? {
            guard plan == .annual, monthly.plan == .monthly,
                  generation == monthly.generation, offeringID == monthly.offeringID,
                  groupID == monthly.groupID, !currency.isEmpty, currency == monthly.currency,
                  price > 0, monthly.price > 0 else { return nil }
            let fullYear = monthly.price * 12
            guard price < fullYear else { return nil }
            var percentage = (fullYear - price) * 100 / fullYear
            var rounded = Decimal()
            NSDecimalRound(&rounded, &percentage, 0, .down)
            let whole = NSDecimalNumber(decimal: rounded).intValue
            return (1...99).contains(whole) ? whole : nil
        }
    }

    enum Issue: LocalizedError {
        case unavailable, accountChanged, busy, pending, verification, changedOffer, existingPurchase

        var errorDescription: String? {
            switch self {
            case .unavailable: return NSLocalizedString("Subscription testing is unavailable. Check your connection and sandbox account.", tableName: "Account", comment: "")
            case .accountChanged: return NSLocalizedString("Your account changed. Open the plan again.", tableName: "Account", comment: "")
            case .busy: return NSLocalizedString("Another subscription check is still running.", tableName: "Account", comment: "")
            case .pending: return NSLocalizedString("Your purchase is awaiting approval. Access starts after verification.", tableName: "Account", comment: "")
            case .verification: return NSLocalizedString("We couldn’t verify access. Try restoring purchases before buying again.", tableName: "Account", comment: "")
            case .changedOffer: return NSLocalizedString("The offer changed. Refresh your allowance and check the offers again.", tableName: "Account", comment: "")
            case .existingPurchase: return NSLocalizedString("This account has a previous purchase. Check purchase status before continuing.", tableName: "Account", comment: "")
            }
        }
    }

    // Keychain marker only. Neither a receipt nor a grant. Pin all reads
    // and writes to the original profile even if another process signs out.
    @MainActor enum Checkout: String, Codable {
        case ready, verifying, approval

        private static func withMarker<T>(_ session: LiveSession, action: (String) throws -> T) throws -> T {
            let context = try Vault.captureContext()
            return try context.withCurrent {
                guard let active = LiveSession.current(), active.token == session.token, active.host == session.host,
                      active.pendingDeletion != true, active.account.accountID == session.account.accountID,
                      let customer = active.account.billingCustomerID,
                      customer == session.account.billingCustomerID else { throw Issue.accountChanged }
                return try action("status")
            }
        }

        static func status(_ session: LiveSession) throws -> Self {
            try withMarker(session) { try Vault.load(Self.self, account: $0, service: Vault.checkoutService) ?? .ready }
        }

        fileprivate func save(_ session: LiveSession) throws {
            try Self.withMarker(session) { key in
                if self == .ready {
                    try Vault.remove(account: key, service: Vault.checkoutService)
                } else {
                    try Vault.save(self, account: key, service: Vault.checkoutService)
                }
            }
        }

        // A free snapshot while approval is outstanding proves nothing about
        // a future purchase. Only explicit recovery after a fresh server
        // check, a verified transaction or Apple cancellation releases it.
        static func afterRefresh(_ session: LiveSession, declined: Bool = false) throws -> Self {
            let existing = try status(session)
            guard existing != .ready, session.account.billingVerificationPending != true,
                  !session.account.needsPlanRefresh() else { return existing }
            let verified = session.account.paid && session.account.revenueCat != nil
            let inactive = !session.account.paid && session.account.revenueCat == nil
            guard verified || (declined && inactive) else { return existing }
            try Self.ready.save(session)
            return .ready
        }
    }

    typealias Refresh = @MainActor (LiveSession) async throws -> LiveSession
    private var configured: Catalog?
    private var generation = UUID()
    private var busy = false
    private var offeredTo: String?
    private var verifiedDisplay = false
    private var savingsBasis: Offer?

    /// Never call SDK logOut, which creates an anonymous customer. The next signed-in
    /// profile logs in directly. An in-flight payment must finish before switching IDs.
    func clear() {
        generation = UUID()
        offeredTo = nil
        verifiedDisplay = false
        savingsBasis = nil
    }

    private func current(_ session: LiveSession, _ stamp: UUID) throws -> LiveSession {
        try Task.checkCancellation()
        guard stamp == generation, let active = LiveSession.current(),
              session.token == active.token, session.host == active.host,
              session.account.accountID == active.account.accountID,
              session.pendingDeletion != true, active.pendingDeletion != true,
              let id = active.account.billingCustomerID, id == session.account.billingCustomerID,
              id != active.account.accountID, active.account.productID == nil,
              active.account.appAccountToken == nil, active.account.pilotEligible != true else {
            throw Issue.accountChanged
        }
        return active
    }

    private func checked(_ session: LiveSession, _ stamp: UUID) throws -> LiveSession {
        let active = try current(session, stamp)
        guard Purchases.isConfigured, !Purchases.shared.isAnonymous,
              Purchases.shared.appUserID == active.account.billingCustomerID?.uuidString.lowercased() else {
            throw Issue.accountChanged
        }
        return active
    }

    private func connect(_ session: LiveSession, _ catalog: Catalog, _ stamp: UUID, restoring: Bool = false) async throws {
        guard let id = try current(session, stamp).account.billingCustomerID?.uuidString.lowercased(),
              catalog.publicKey.hasPrefix("appl_"), !catalog.monthlySKU.isEmpty,
              !catalog.annualSKU.isEmpty, catalog.monthlySKU != catalog.annualSKU,
              case .verified(let receipt) = try await StoreKit.AppTransaction.shared,
              receipt.environment == .sandbox, receipt.bundleID == Bundle.main.bundleIdentifier else {
            throw Issue.unavailable
        }
        // Let the server record a possible vendor record before SDK activity.
        // A deleted or switched account must never start a fresh connection.
        let active = try current(session, stamp)
        let connection: Connection = try await LiveService.call("billing/connect", data:[:], token:active.token)
        guard connection.billingCustomerID.uuidString.lowercased() == id else { throw Issue.accountChanged }
        let latest = try current(session, stamp)
        // Recover an existing subscription even if today's offer changed.
        if !restoring {
            guard !connection.knownPurchase else { throw Issue.existingPurchase }
            let free = latest.account.cap, paid = connection.plus
            guard connection.monthlySKU == catalog.monthlySKU, connection.annualSKU == catalog.annualSKU,
                  paid == latest.account.plus, paid == session.account.plus,
                  paid.reply >= free.reply, paid.translation >= free.translation,
                  paid.guidance >= free.guidance, paid != free else { throw Issue.changedOffer }
        }
        if Purchases.isConfigured {
            guard configured == catalog else { throw Issue.unavailable }
            if Purchases.shared.appUserID != id {
                _ = try await Purchases.shared.logIn(id)
            }
        } else {
            Purchases.logHandler = { _, _ in }
            let configuration = RevenueCat.Configuration.builder(withAPIKey: catalog.publicKey)
                .with(appUserID: id)
                .with(automaticDeviceIdentifierCollectionEnabled: false)
                .with(diagnosticsEnabled: false)
                .build()
            Purchases.configure(with: configuration)
            configured = catalog
        }
        _ = try checked(session, stamp)
    }

    private static func interval(_ period: RevenueCat.SubscriptionPeriod, times: Int) throws -> DateComponents {
        let (count, overflow) = period.value.multipliedReportingOverflow(by: times)
        guard count > 0, !overflow else { throw Issue.unavailable }
        var components = DateComponents()
        switch period.unit {
        case .day: components.day = count
        case .week: components.weekOfMonth = count
        case .month: components.month = count
        case .year: components.year = count
        @unknown default: throw Issue.unavailable
        }
        return components
    }

    private static func duration(_ period: RevenueCat.SubscriptionPeriod, times: Int = 1) throws -> String {
        let components = try interval(period, times: times)
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        guard let value = formatter.string(from: components), !value.isEmpty else { throw Issue.unavailable }
        return value
    }

    /// The paywall receives display data, never an SDK object it could purchase directly.
    private func offers(_ session: LiveSession, _ catalog: Catalog, _ stamp: UUID, allowSingle: Bool) async throws -> [(Offer, RevenueCat.Package)] {
        let result = try await Purchases.shared.offerings()
        _ = try checked(session, stamp)
        guard let offering = result.current, !offering.identifier.isEmpty else { throw Issue.unavailable }
        // Only the path with independent StoreKit checks may present one SKU.
        // If both are present, conflicting metadata still blocks the entire offering.
        let monthly = offering.monthly, annual = offering.annual
        if let monthly, let annual {
            guard monthly.storeProduct.subscriptionGroupIdentifier == annual.storeProduct.subscriptionGroupIdentifier,
                  monthly.storeProduct.currencyCode == annual.storeProduct.currencyCode else { throw Issue.unavailable }
        } else if !allowSingle || (monthly == nil && annual == nil) {
            throw Issue.unavailable
        }
        var list: [(Offer, RevenueCat.Package)] = []
        for (candidate, yearly) in [(annual, true), (monthly, false)] {
            guard let package = candidate else { continue }
            guard package.packageType == (yearly ? .annual : .monthly),
                  let group = package.storeProduct.subscriptionGroupIdentifier, !group.isEmpty,
                  let currency = package.storeProduct.currencyCode, !currency.isEmpty else { throw Issue.unavailable }
            let product = package.storeProduct
            guard !package.identifier.isEmpty, product.productIdentifier == (yearly ? catalog.annualSKU : catalog.monthlySKU),
                  product.productType == .autoRenewableSubscription, !product.isFamilyShareable,
                  product.price > 0, !product.localizedPriceString.isEmpty,
                  let period = product.subscriptionPeriod, period.value == 1,
                  period.unit == (yearly ? .year : .month) else { throw Issue.unavailable }
            if #available(iOS 26.4, *), product.installmentsInfo != nil { throw Issue.unavailable }
            var trial: String?
            var trialPeriod: DateComponents?
            if let intro = product.introductoryDiscount {
                guard intro.paymentMode == .freeTrial, intro.price == 0 else { throw Issue.unavailable }
                let status = await Purchases.shared.checkTrialOrIntroDiscountEligibility(product: product)
                _ = try checked(session, stamp)
                if status == .eligible {
                    trialPeriod = try Self.interval(intro.subscriptionPeriod, times: intro.numberOfPeriods)
                    trial = try Self.duration(intro.subscriptionPeriod, times: intro.numberOfPeriods)
                } else if status != .ineligible {
                    // Unknown eligibility cannot support a claim about the first charge.
                    continue
                }
            }
            list.append((Offer(daily: session.account.plus, plan: yearly ? .annual : .monthly, sku: product.productIdentifier,
                               localizedPrice: product.localizedPriceString, localizedPeriod: try Self.duration(period),
                               trialDuration: trial, generation: stamp, offeringID: offering.identifier,
                               packageID: package.identifier, groupID: group,
                               price: product.price, currency: currency, trialPeriod: trialPeriod), package))
        }
        return list
    }

    func load(for session: LiveSession, catalog: Catalog, verifyDisplay: Bool = false) async throws -> [Offer] {
        guard !busy else { throw Issue.busy }
        busy = true
        defer { busy = false }
        clear()
        let stamp = generation
        try await connect(session, catalog, stamp)
        guard try Checkout.status(session) == .ready else { throw Issue.verification }
        let list = try await offers(session, catalog, stamp, allowSingle: verifyDisplay)
        var verified: [Offer] = []
        for (offer, package) in list {
            if verifyDisplay {
                // A missing or inconsistent annual offer must not hide a verified monthly price.
                guard let terms = try? await Self.validateStoreTerms(offer, package: package) else { continue }
                verified.append(terms)
            } else {
                verified.append(offer)
            }
        }
        let latest = try checked(session, stamp)
        guard !latest.account.paid, latest.account.billingVerificationPending != true,
              try Checkout.status(latest) == .ready else { throw Issue.verification }
        guard !verified.isEmpty else { throw Issue.unavailable }
        verifiedDisplay = verifyDisplay
        if verifyDisplay, let year = verified.first(where: { $0.plan == .annual }),
           let month = verified.first(where: { $0.plan == .monthly }),
           year.annualSavingsPercent(comparedWith: month) != nil {
            savingsBasis = month
        }
        offeredTo = session.token
        return verified
    }

    private func reconcile(_ session: LiveSession, _ stamp: UUID, _ refresh: Refresh) async throws -> LiveSession {
        let active = try checked(session, stamp)
        let updated: LiveSession
        do { updated = try await refresh(active) }
        catch {
            _ = try checked(session, stamp)
            throw Issue.verification
        }
        let latest = try checked(session, stamp)
        guard updated.token == latest.token, updated.account.billingCustomerID == latest.account.billingCustomerID,
              latest.account.revenueCat != nil, latest.account.paid,
              !latest.account.needsPlanRefresh() else { throw Issue.verification }
        _ = try Checkout.afterRefresh(latest)
        return latest
    }

    // RevenueCat normalizes 7 days to a week and 12 months to a year.
    private static func matches(_ apple: StoreKit.Product.SubscriptionPeriod, _ shown: RevenueCat.SubscriptionPeriod) -> Bool {
        guard apple.value > 0, shown.value > 0 else { return false }
        switch (apple.unit, shown.unit) {
        case (.day, .day), (.week, .week), (.month, .month), (.year, .year):
            return apple.value == shown.value
        case (.day, .week):
            return apple.value.isMultiple(of: 7) && apple.value / 7 == shown.value
        case (.month, .year):
            return apple.value.isMultiple(of: 12) && apple.value / 12 == shown.value
        default: return false
        }
    }

    // offerings() can return its stale snapshot while updating in the background.
    // Ask StoreKit directly before payment. RevenueCat still owns the purchase.
    private static func validateStoreTerms(_ offer: Offer, package: RevenueCat.Package) async throws -> Offer {
        let products: [StoreKit.Product]
        do { products = try await StoreKit.Product.products(for: [offer.sku]) }
        catch { throw Issue.unavailable }
        guard products.count == 1, let product = products.first, product.id == offer.sku,
              product.type == .autoRenewable, !product.isFamilyShareable,
              product.price == offer.price, product.displayPrice == offer.localizedPrice,
              product.priceFormatStyle.currencyCode == offer.currency,
              let info = product.subscription, info.subscriptionGroupID == offer.groupID,
              let period = package.storeProduct.subscriptionPeriod,
              matches(info.subscriptionPeriod, period) else { throw Issue.changedOffer }
        if #available(iOS 26.4, *), info.pricingTerms.contains(where: { $0.billingPlanType != .upFront }) {
            throw Issue.changedOffer
        }
        var verified = offer
        switch (info.introductoryOffer, package.storeProduct.introductoryDiscount) {
        case (nil, nil): break
        case let (intro?, shown?):
            guard intro.type == .introductory, intro.paymentMode == .freeTrial, intro.price == 0,
                  intro.periodCount > 0, intro.periodCount == shown.numberOfPeriods,
                  matches(intro.period, shown.subscriptionPeriod),
                  await info.isEligibleForIntroOffer == (offer.trialDuration != nil) else { throw Issue.changedOffer }
            #if os(iOS)
            if offer.trialPeriod != nil {
                verified.trialPrice = Decimal.zero.formatted(product.priceFormatStyle)
            }
            #endif
        default: throw Issue.changedOffer
        }
        return verified
    }

    /// Call only for a user-initiated purchase. Recheck the rendered offer and
    /// eligibility immediately before checkout. A cancelled purchase returns nil.
    func purchase(_ offer: Offer, for session: LiveSession, refresh: Refresh) async throws -> LiveSession? {
        guard !busy else { throw Issue.busy }
        busy = true
        defer { busy = false }
        let stamp = offer.generation
        guard offeredTo == session.token, let catalog = configured, AppStore.canMakePayments else {
            throw Issue.unavailable
        }
        try await connect(session, catalog, stamp)
        let available = try await offers(session, catalog, stamp, allowSingle: verifiedDisplay)
        var expected = offer
        expected.trialPrice = nil // Derived from StoreKit, rechecked below.
        guard let package = available.first(where: { $0.0 == expected })?.1 else { throw Issue.changedOffer }
        if offer.plan == .annual, let basis = savingsBasis {
            // The displayed saving depends on today's monthly price too.
            guard let (month, monthlyPackage) = available.first(where: { $0.0.plan == .monthly }),
                  month.price == basis.price, month.currency == basis.currency,
                  month.groupID == basis.groupID, month.sku == basis.sku else { throw Issue.changedOffer }
            _ = try await Self.validateStoreTerms(month, package: monthlyPackage)
            _ = try checked(session, stamp)
        }
        let verified = try await Self.validateStoreTerms(expected, package: package)
        guard offer.trialPrice == nil || verified == offer else { throw Issue.changedOffer }
        guard AppStore.canMakePayments else { throw Issue.unavailable }
        let active = try checked(session, stamp)
        guard !active.account.needsPlanRefresh() else { throw Issue.verification }
        if active.account.paid { return active }
        guard active.account.plus == offer.daily else { throw Issue.changedOffer }
        guard active.account.billingVerificationPending != true,
              try Checkout.status(active) == .ready else { throw Issue.verification }
        try Checkout.verifying.save(active)
        offeredTo = nil
        let cancelled: Bool
        do {
            cancelled = try await Purchases.shared.purchase(package: package).userCancelled
        } catch RevenueCat.ErrorCode.paymentPendingError {
            try Checkout.approval.save(checked(session, stamp))
            throw Issue.pending
        } catch RevenueCat.ErrorCode.purchaseCancelledError {
            cancelled = true
        } catch {
            // Delivery can fail after Apple completed the transaction.
            // Reconcile once, never initiate a second payment.
            cancelled = false
        }
        let latest = try checked(session, stamp)
        if cancelled {
            try Checkout.ready.save(latest)
            offeredTo = session.token
            return nil
        }
        return try await reconcile(session, stamp, refresh)
    }

    /// Restore can show an Apple prompt. Never call it in a foreground listener.
    func restore(for session: LiveSession, catalog: Catalog, refresh: Refresh) async throws -> LiveSession {
        guard !busy else { throw Issue.busy }
        busy = true
        defer { busy = false }
        clear()
        let stamp = generation
        try await connect(session, catalog, stamp, restoring:true)
        do { _ = try await Purchases.shared.restorePurchases() }
        catch {
            _ = try checked(session, stamp)
            throw Issue.verification
        }
        return try await reconcile(session, stamp, refresh)
    }
}
#endif
