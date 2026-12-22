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

    nonisolated static var isProductionBuild: Bool {
        #if NEXTBUBBLE_REVENUECAT_PRODUCTION
        return true
        #else
        return false
        #endif
    }

    struct Catalog: Equatable {
        let publicKey: String
        let weeklySKU: String?
        let monthlySKU: String?
        let annualSKU: String?

        init(publicKey: String, weeklySKU: String? = nil, monthlySKU: String? = nil, annualSKU: String? = nil) {
            self.publicKey = publicKey
            self.weeklySKU = weeklySKU
            self.monthlySKU = monthlySKU
            self.annualSKU = annualSKU
        }
    }

    private struct Connection: Decodable {
        let billingCustomerID: UUID
        let weeklySKU: String?
        let monthlySKU: String?
        let annualSKU: String?
        let knownPurchase: Bool
        let plus: Allowance
    }

    struct Offer: Equatable {
        let daily: Allowance
        enum Plan: Equatable { case weekly, monthly, annual }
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
        /// Works against either a monthly plan (×12) or a weekly plan (×52).
        func annualSavingsPercent(comparedWith shorter: Offer) -> Int? {
            guard plan == .annual, shorter.plan != .annual,
                  generation == shorter.generation, offeringID == shorter.offeringID,
                  groupID == shorter.groupID, !currency.isEmpty, currency == shorter.currency,
                  price > 0, shorter.price > 0 else { return nil }
            let periodsPerYear: Decimal = shorter.plan == .weekly ? 52 : 12
            let fullYear = shorter.price * periodsPerYear
            guard price < fullYear else { return nil }
            var percentage = (fullYear - price) * 100 / fullYear
            var rounded = Decimal()
            NSDecimalRound(&rounded, &percentage, 0, .down)
            let whole = NSDecimalNumber(decimal: rounded).intValue
            return (1...99).contains(whole) ? whole : nil
        }

        /// The yearly price spread over 52 weeks, rounded up. Always show it
        /// beside the amount Apple charges, never instead of it.
        func weeklyEquivalent(locale: Locale) -> String? {
            guard plan == .annual, !currency.isEmpty, price > 0 else { return nil }
            let style = Decimal.FormatStyle.Currency(code: currency, locale: locale)
            return (price / 52).formatted(style.rounded(rule: .up))
        }
    }

    enum Issue: LocalizedError {
        case unavailable, accountChanged, busy, pending, verification, changedOffer, existingPurchase

        var errorDescription: String? {
            switch self {
            case .unavailable:
                if RevenueCatSandbox.isProductionBuild {
                    return NSLocalizedString("Subscriptions are unavailable right now. Check your connection and try again.", tableName: "Account", comment: "")
                }
                return NSLocalizedString("Subscription testing is unavailable. Check your connection and sandbox account.", tableName: "Account", comment: "")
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
    private var activeSKUs: [Offer.Plan: String] = [:]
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
              catalog.publicKey.hasPrefix("appl_"),
              case .verified(let receipt) = try await StoreKit.AppTransaction.shared,
              receipt.bundleID == Bundle.main.bundleIdentifier else {
            throw Issue.unavailable
        }
        let validEnvironment = Self.isProductionBuild
            ? (receipt.environment == .production || receipt.environment == .sandbox)
            : (receipt.environment == .sandbox)
        guard validEnvironment else { throw Issue.unavailable }
        if !Self.isProductionBuild {
            guard let m = catalog.monthlySKU, !m.isEmpty,
                  let a = catalog.annualSKU, !a.isEmpty, m != a else { throw Issue.unavailable }
        }
        // Let the server record a possible vendor record before SDK activity.
        // A deleted or switched account must never start a fresh connection.
        let active = try current(session, stamp)
        let connection: Connection = try await LiveService.call("billing/connect", data:[:], token:active.token)
        guard connection.billingCustomerID.uuidString.lowercased() == id else { throw Issue.accountChanged }
        var serverSKUs: [Offer.Plan: String] = [:]
        if let w = connection.weeklySKU, !w.isEmpty { serverSKUs[.weekly] = w }
        if let m = connection.monthlySKU, !m.isEmpty { serverSKUs[.monthly] = m }
        if let a = connection.annualSKU, !a.isEmpty { serverSKUs[.annual] = a }
        let latest = try current(session, stamp)
        // Recover an existing subscription even if today's offer changed.
        if !restoring {
            guard !connection.knownPurchase else { throw Issue.existingPurchase }
            guard !serverSKUs.isEmpty else { throw Issue.changedOffer }
            if let expectedW = catalog.weeklySKU, serverSKUs[.weekly] != expectedW { throw Issue.changedOffer }
            if let expectedM = catalog.monthlySKU, serverSKUs[.monthly] != expectedM { throw Issue.changedOffer }
            if let expectedA = catalog.annualSKU, serverSKUs[.annual] != expectedA { throw Issue.changedOffer }
            let free = latest.account.cap, paid = connection.plus
            guard paid == latest.account.plus, paid == session.account.plus,
                  paid.reply >= free.reply, paid.translation >= free.translation,
                  paid.guidance >= free.guidance, paid != free else { throw Issue.changedOffer }
        }
        activeSKUs = serverSKUs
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
            if Self.isProductionBuild {
                Purchases.shared.attribution.enableAdServicesAttributionTokenCollection()
            }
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
        // Support dynamic RevenueCat Offerings: any 1-3 configured plans (annual, monthly, weekly).
        let candidates: [(RevenueCat.Package?, Offer.Plan)] = [
            (offering.annual, .annual),
            (offering.monthly, .monthly),
            (offering.weekly, .weekly)
        ]
        var present: [(RevenueCat.Package, Offer.Plan)] = []
        for (pkg, plan) in candidates {
            guard let pkg, let expectedSKU = activeSKUs[plan],
                  pkg.storeProduct.productIdentifier == expectedSKU else { continue }
            present.append((pkg, plan))
        }
        guard !present.isEmpty else { throw Issue.unavailable }
        if !allowSingle && !Self.isProductionBuild && present.count < 2 {
            throw Issue.unavailable
        }
        if let first = present.first?.0.storeProduct,
           let firstGroup = first.subscriptionGroupIdentifier,
           let firstCurrency = first.currencyCode {
            for (pkg, _) in present {
                guard pkg.storeProduct.subscriptionGroupIdentifier == firstGroup,
                      pkg.storeProduct.currencyCode == firstCurrency else { throw Issue.unavailable }
            }
        }
        var list: [(Offer, RevenueCat.Package)] = []
        for (package, plan) in present {
            let matchesType: Bool
            let expectedUnit: RevenueCat.SubscriptionPeriod.Unit
            switch plan {
            case .annual:
                matchesType = package.packageType == .annual
                expectedUnit = .year
            case .monthly:
                matchesType = package.packageType == .monthly
                expectedUnit = .month
            case .weekly:
                matchesType = package.packageType == .weekly
                expectedUnit = .week
            }
            guard matchesType,
                  let group = package.storeProduct.subscriptionGroupIdentifier, !group.isEmpty,
                  let currency = package.storeProduct.currencyCode, !currency.isEmpty else { throw Issue.unavailable }
            let product = package.storeProduct
            guard !package.identifier.isEmpty,
                  product.productType == .autoRenewableSubscription, !product.isFamilyShareable,
                  product.price > 0, !product.localizedPriceString.isEmpty,
                  let period = product.subscriptionPeriod, period.value == 1,
                  period.unit == expectedUnit else { throw Issue.unavailable }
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
            list.append((Offer(daily: session.account.plus, plan: plan, sku: product.productIdentifier,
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
           let shorter = verified.first(where: { $0.plan == .monthly }) ?? verified.first(where: { $0.plan == .weekly }),
           year.annualSavingsPercent(comparedWith: shorter) != nil {
            savingsBasis = shorter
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
            if offer.trialPeriod != nil {
                verified.trialPrice = Decimal.zero.formatted(product.priceFormatStyle)
            }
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
            // The displayed saving depends on today's comparison price too.
            guard let (shorter, shorterPackage) = available.first(where: { $0.0.plan == basis.plan }),
                  shorter.price == basis.price, shorter.currency == basis.currency,
                  shorter.groupID == basis.groupID, shorter.sku == basis.sku else { throw Issue.changedOffer }
            _ = try await Self.validateStoreTerms(shorter, package: shorterPackage)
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
