// Standalone adapter tests only. No imports of or calls to either vendor SDK.
import Foundation

struct Allowance: Codable, Equatable {
    var reply = 100
    var guidance = 10
    var translation = 300
}

struct LiveSession {
    @MainActor static var active = LiveSession()
    @MainActor static func current() -> Self? { active }
    struct Account {
        let accountID = UUID()
        var billingCustomerID: UUID? = UUID()
        var productID: String?
        var appAccountToken: UUID?
        var pilotEligible: Bool?
        var revenueCat: Bool?
        var stale = false
        func needsPlanRefresh() -> Bool { stale }
        var paid = false
        var plus = Allowance()
        var cap = Allowance(reply:10, guidance:2, translation:40)
        var billingVerificationPending: Bool?
    }
    var token = UUID().uuidString
    let host = "fixture.invalid"
    var account = Account()
    var pendingDeletion: Bool?
}

@MainActor enum LiveService {
    static var requests = 0
    static var override: UUID?
    static var duringCheck: (() -> Void)?
    static var monthlySKU = "month"
    static var annualSKU = "year"
    static var known = false
    static var limits = Allowance()
    static func call<T:Decodable>(_ path: String, data: [String:Any], token: String) async throws -> T {
        precondition(path == "billing/connect" && data.isEmpty && token == LiveSession.active.token)
        requests += 1
        let id = override ?? LiveSession.active.account.billingCustomerID!
        duringCheck?()
        let body: [String:Any] = ["billingCustomerID":id.uuidString, "monthlySKU":monthlySKU,
                                  "annualSKU":annualSKU, "knownPurchase":known,
                                  "plus":["reply":limits.reply,"translation":limits.translation,"guidance":limits.guidance]]
        return try JSONDecoder().decode(T.self, from:JSONSerialization.data(withJSONObject:body))
    }
}

@MainActor enum Vault {
    static let checkoutService = "checkout"
    static var records: [String:Data] = [:]
    static func key(_ service: String, _ account: String) -> String {
        precondition(service == checkoutService)
        return LiveSession.active.account.accountID.uuidString + service + account
    }
    static func remove(account: String, service: String) throws {
        records[key(service, account)] = nil
    }
    static var locked = false
    static func captureContext() throws -> Context { Context() }
    struct Context {
        func withCurrent<T>(_ action: () throws -> T) throws -> T { try action() }
    }
    static func load<T: Decodable>(_ type: T.Type, account: String, service: String) throws -> T? {
        try records[key(service, account)].map { try JSONDecoder().decode(type, from:$0) }
    }
    static func save<T: Encodable>(_ value: T, account: String, service: String) throws {
        if locked { throw URLError(.cannotWriteToFile) }
        records[key(service, account)] = try JSONEncoder().encode(value)
    }
}

enum StoreKit {
    // Independent of the RevenueCat fixture so its cached package can stay stale.
    struct Product {
        enum Kind { case autoRenewable, consumable }
        struct SubscriptionPeriod {
            enum Unit { case day, week, month, year }
            var value = 1
            var unit: Unit
        }
        struct Intro {
            enum Kind { case introductory, promotional }
            enum Mode { case freeTrial, payUpFront }
            var type = Kind.introductory
            var paymentMode = Mode.freeTrial
            var price: Decimal = 0
            var periodCount = 2
            var period = SubscriptionPeriod(value: 7, unit: .day)
        }
        struct Info {
            struct Terms {
                enum Plan { case upFront, monthly }
                var billingPlanType = Plan.upFront
            }
            var subscriptionGroupID = "group"
            var subscriptionPeriod = SubscriptionPeriod(value: 12, unit: .month)
            var pricingTerms = [Terms()]
            var introductoryOffer: Intro? = Intro()
            var eligible = true
            var isEligibleForIntroOffer: Bool { get async { eligible } }
        }
        var id = "year"
        var type = Kind.autoRenewable
        var isFamilyShareable = false
        var price: Decimal = 37
        var displayPrice = "$37"
        var priceFormatStyle = Decimal.FormatStyle.Currency(code: "USD", locale: Locale(identifier: "en_US"))
        var subscription: Info? = Info()
        @MainActor static var fixture = [Product()]
        @MainActor static var storefront: [String: Product]?
        @MainActor static var duringLookup: (() throws -> Void)?
        @MainActor static func products(for ids: [String]) async throws -> [Product] {
            if let storefront, ids.count == 1 { return ids.compactMap { storefront[$0] } }
            precondition(ids == [fixture.first?.id == "month" ? "month" : "year"])
            try duringLookup?()
            return fixture
        }
    }

    struct AppTransaction {
        enum Environment { case sandbox, production, xcode }
        enum Verification { case verified(AppTransaction), unverified }
        var environment: Environment = .sandbox
        var bundleID = "org.example.purchase-check"
        @MainActor static var fixture = Verification.verified(AppTransaction())
        @MainActor static var shared: Verification { get async throws { fixture } }
    }
}

@MainActor enum AppStore { static var canMakePayments = true }

enum RevenueCat {
    struct Configuration {
        var user = ""
        static func builder(withAPIKey: String) -> Self { Self() }
        func with(appUserID: String) -> Self { Self(user: appUserID) }
        func with(automaticDeviceIdentifierCollectionEnabled enabled: Bool) -> Self { precondition(!enabled); return self }
        func with(diagnosticsEnabled enabled: Bool) -> Self { precondition(!enabled); return self }
        func build() -> Self { self }
    }
    enum ErrorCode: Error { case paymentPendingError, purchaseCancelledError, interrupted }
    struct SubscriptionPeriod {
        enum Unit { case day, week, month, year }
        var value = 1
        var unit: Unit
    }
    struct Discount {
        enum Mode { case freeTrial, payAsYouGo }
        var paymentMode = Mode.freeTrial
        var price: Decimal = 0
        var subscriptionPeriod = SubscriptionPeriod(unit: .week)
        var numberOfPeriods = 2
    }
    struct Product {
        enum Kind { case autoRenewableSubscription, consumable }
        var productIdentifier: String
        var subscriptionGroupIdentifier: String? = "group"
        var productType = Kind.autoRenewableSubscription
        var isFamilyShareable = false
        var price: Decimal = 5
        var currencyCode: String? = "USD"
        var localizedPriceString = "$5"
        var subscriptionPeriod: SubscriptionPeriod?
        var installmentsInfo: Bool?
        var introductoryDiscount: Discount?
    }
    struct Package {
        enum Kind { case monthly, annual, weekly }
        var packageType: Kind
        var identifier: String
        var storeProduct: Product
    }
    struct Offering {
        var identifier = "first"
        var weekly: Package? = nil
        var monthly: Package? = .init(packageType: .monthly, identifier: "monthly",
                                      storeProduct: Product(productIdentifier: "month", subscriptionPeriod: .init(unit: .month),
                                                            introductoryDiscount: Discount(numberOfPeriods: 1)))
        var annual: Package? = .init(packageType: .annual, identifier: "annual",
                                     storeProduct: Product(productIdentifier: "year", price: 37, localizedPriceString: "$37",
                                                           subscriptionPeriod: .init(unit: .year), introductoryDiscount: Discount()))
    }
}

@MainActor final class Purchases {
    static var logHandler: ((String, String) -> Void)?
    static let shared = Purchases()
    static var isConfigured = false
    static func configure(with config: RevenueCat.Configuration) {
        precondition(!isConfigured)
        shared.appUserID = config.user
        isConfigured = true
    }
    enum Eligibility { case eligible, ineligible, unknown, noIntroOfferExists }
    struct Offerings { let current: RevenueCat.Offering? }
    struct Result { let userCancelled: Bool }
    struct Attribution { func enableAdServicesAttributionTokenCollection() {} }
    let attribution = Attribution()
    var isAnonymous = false
    var appUserID = ""
    var offer = RevenueCat.Offering()
    var eligibility = Eligibility.eligible
    var perSKU: [String: Eligibility] = [:]
    var transactions = 0
    var restores = 0
    var error: RevenueCat.ErrorCode?
    var cancel = false
    var duringEligibility: (() -> Void)?
    var duringPurchase: (() -> Void)?
    func logIn(_ id: String) async throws -> Bool { appUserID = id; return true }
    func offerings() async throws -> Offerings { Offerings(current: offer) }
    func checkTrialOrIntroDiscountEligibility(product: RevenueCat.Product) async -> Eligibility {
        duringEligibility?()
        return perSKU[product.productIdentifier] ?? eligibility
    }
    func purchase(package: RevenueCat.Package) async throws -> Result {
        transactions += 1
        duringPurchase?()
        if let error { throw error }
        return Result(userCancelled: cancel)
    }
    func restorePurchases() async throws -> Bool { restores += 1; return true }
}

@main @MainActor
struct SandboxOfferChecks {
    static func main() async throws {
        typealias Adapter = RevenueCatSandbox
        typealias Product = StoreKit.Product
        typealias Receipt = StoreKit.AppTransaction
        let catalog = Adapter.Catalog(publicKey: "appl_fixture", monthlySKU: "month", annualSKU: "year")
        let app = Adapter.shared, sdk = Purchases.shared
        let first = LiveSession.active
        var checks = 0, verifications = 0
        func expect(_ ok: Bool, line: Int = #line) {
            precondition(ok, "Unexpected result at line \(line)")
            checks += 1
        }
        func reject<T>(_ issue: Adapter.Issue, line: Int = #line, _ operation: () async throws -> T) async {
            do {
                _ = try await operation()
                fatalError("Unexpected success at line \(line)")
            } catch { expect((error as? Adapter.Issue) == issue, line: line) }
        }
        func load() async throws -> [Adapter.Offer] { try await app.load(for: first, catalog: catalog) }
        func buy(_ offer: Adapter.Offer) async throws -> LiveSession? {
            try await app.purchase(offer, for: first) { session in
                verifications += 1
                return session
            }
        }

        for receipt in [Receipt.Verification.unverified, .verified(.init(environment: .production)),
                        .verified(.init(environment: .xcode)), .verified(.init(bundleID: "different"))] {
            Receipt.fixture = receipt
            await reject(.unavailable, load)
        }
        expect(!Purchases.isConfigured && LiveService.requests == 0)
        Receipt.fixture = .verified(Receipt())
        let testStore = Adapter.Catalog(publicKey:"test_fixture", monthlySKU:"monthly", annualSKU:"yearly")
        await reject(.unavailable) { try await app.load(for:first, catalog:testStore) }
        expect(!Purchases.isConfigured && LiveService.requests == 0)
        LiveService.override = UUID()
        await reject(.accountChanged, load)
        LiveService.override = nil
        LiveService.monthlySKU = "wrong"
        await reject(.changedOffer, load)
        LiveService.monthlySKU = "month"
        LiveService.annualSKU = "wrong"
        await reject(.changedOffer, load)
        LiveService.annualSKU = "year"
        LiveService.known = true
        await reject(.existingPurchase, load)
        LiveService.known = false
        LiveService.limits = first.account.cap
        LiveSession.active.account.plus = first.account.cap
        await reject(.changedOffer) { try await app.load(for:LiveSession.active, catalog:catalog) }
        LiveService.limits = Allowance(reply:9)
        LiveSession.active.account.plus = LiveService.limits
        await reject(.changedOffer) { try await app.load(for:LiveSession.active, catalog:catalog) }
        LiveSession.active = first
        LiveService.limits = first.account.plus
        LiveService.duringCheck = { LiveSession.active = LiveSession() }
        await reject(.accountChanged, load)
        expect(!Purchases.isConfigured)
        LiveSession.active = first
        LiveService.duringCheck = nil
        let loaded = try await load()
        expect(loaded.allSatisfy { $0.daily == first.account.plus })
        LiveService.limits.reply -= 1
        await reject(.changedOffer) { try await buy(loaded[0]) }
        LiveService.limits = first.account.plus
        LiveService.known = true
        await reject(.existingPurchase) { try await buy(loaded[0]) }
        LiveService.known = false
        LiveService.annualSKU = "replacement"
        await reject(.changedOffer) { try await buy(loaded[0]) }
        LiveService.annualSKU = "year"
        expect(sdk.transactions == 0)
        expect(loaded.map(\.sku) == ["year", "month"])
        expect(loaded.allSatisfy { $0.trialDuration?.isEmpty == false })
        expect(loaded[0].trialDuration != loaded[1].trialDuration)
        expect(loaded[0].annualSavingsPercent(comparedWith: loaded[1]) == 38) // 37 vs 60
        expect(loaded[1].annualSavingsPercent(comparedWith: loaded[0]) == nil)
        expect(loaded[0].annualSavingsPercent(comparedWith: loaded[0]) == nil)
        // $37 over 52 weeks is $0.711…, rounded up so it never understates.
        expect(loaded[0].weeklyEquivalent(locale: Locale(identifier: "en_US")) == "$0.72")
        expect(loaded[1].weeklyEquivalent(locale: Locale(identifier: "en_US")) == nil)
        expect(sdk.appUserID == first.account.billingCustomerID?.uuidString.lowercased())
        sdk.eligibility = .ineligible
        let returning = try await load()
        expect(returning.count == 2 && returning.allSatisfy { $0.trialDuration == nil })
        expect(loaded[0].annualSavingsPercent(comparedWith: returning[1]) == nil)
        for uncertain in [Purchases.Eligibility.unknown, .noIntroOfferExists] {
            sdk.eligibility = uncertain
            await reject(.unavailable, load)
            sdk.perSKU = ["month": .eligible]
            expect(try await load().map(\.sku) == ["month"])
            sdk.perSKU = ["year": .ineligible]
            let one = try await load()
            expect(one.map(\.sku) == ["year"] && one.first?.trialDuration == nil)
            sdk.perSKU = [:]
        }
        sdk.offer.monthly?.storeProduct.introductoryDiscount = nil
        expect(try await load().map(\.sku) == ["month"])
        sdk.offer.annual?.storeProduct.introductoryDiscount = nil
        let noIntro = try await load()
        expect(noIntro.count == 2 && noIntro.allSatisfy { $0.trialDuration == nil })
        sdk.eligibility = .eligible
        sdk.offer = .init()
        func verifiedOffers() async throws -> [Adapter.Offer] {
            try await app.load(for: first, catalog: catalog, verifyDisplay: true)
        }
        let month = Product(id: "month", price: 5, displayPrice: "$5",
                            subscription: .init(subscriptionPeriod: .init(unit: .month),
                                                introductoryOffer: .init(periodCount: 1)))
        Product.storefront = ["year": Product(), "month": month]
        let verified = try await verifiedOffers()
        expect(verified.map(\.sku) == ["year", "month"])
        expect(verified.map { $0.trialPeriod?.weekOfMonth } == [2, 1])
        // Both provider eligibility and the storefront's zero quote are required.
        let calendar = Calendar(identifier: .gregorian)
        let january = calendar.date(from: DateComponents(year: 2028, month: 1, day: 31, hour: 12))!
        let leapDay = calendar.date(byAdding: .month, value: 1, to: january)!
        let locales = [("en", "Yearly", "Monthly", "days"), ("es", "Anual", "Mensual", "días"),
                       ("de", "Jährlich", "Monatlich", "Tage"), ("fr", "Annuel", "Mensuel", "jours"),
                       ("it", "Annuale", "Mensile", "giorni"), ("pt_BR", "Anual", "Mensal", "dias")]
        for (locale, annual, monthly, days) in locales {
            let copy = PlansCopy(locale: Locale(identifier: locale))
            expect(copy.terms(loaded[0], now: january) == nil)
            for i in [0, 1] {
                let plan = verified[i]
                let intro = copy.terms(plan, now: january)!
                expect(intro.name == (i == 0 ? annual : monthly))
                expect(intro.row.contains((i == 0 ? "14 " : "7 ") + days))
                expect(intro.due.contains(plan.trialPrice!) && intro.after.contains(plan.localizedPrice))
                let paid = copy.terms(returning[i], now: i == 0 ? leapDay : january)!
                expect(paid.due.contains(plan.localizedPrice) && paid.action.contains(plan.localizedPrice))
                expect(paid.after.contains(i == 0 ? "28" : "29"))
            }
        }
        // An annual purchase must recheck the price used for its savings badge.
        Product.storefront?["month"]?.price = 4
        await reject(.changedOffer) { try await buy(verified[0]) }
        Product.storefront?["month"] = month
        sdk.offer.monthly?.storeProduct.price = 4
        await reject(.changedOffer) { try await buy(verified[0]) }
        sdk.offer.monthly = nil
        await reject(.changedOffer) { try await buy(verified[0]) }
        expect(sdk.transactions == 0)
        let yearlyOnly = try await verifiedOffers()
        expect(yearlyOnly.map(\.sku) == ["year"])
        sdk.offer.annual = nil
        await reject(.unavailable, verifiedOffers)
        sdk.offer = .init()
        sdk.offer.annual = nil
        let monthlyOnly = try await verifiedOffers()
        expect(monthlyOnly.map(\.sku) == ["month"])
        Product.storefront?["month"]?.price = 8
        await reject(.changedOffer) { try await buy(monthlyOnly[0]) }
        await reject(.unavailable, verifiedOffers)
        Product.storefront?["month"] = month
        sdk.offer = .init()
        sdk.offer.monthly?.storeProduct.subscriptionGroupIdentifier = "different"
        await reject(.unavailable, verifiedOffers)
        sdk.offer = .init()
        Product.storefront?["year"]?.subscription?.eligible = false
        expect(try await verifiedOffers().map(\.sku) == ["month"])
        Product.storefront?["month"]?.subscription?.introductoryOffer?.price = 1
        await reject(.unavailable, verifiedOffers)
        Product.storefront?["year"] = Product()
        expect(try await verifiedOffers().map(\.sku) == ["year"])
        Product.storefront = nil
        for price in ["59.99", "60", "65"] {
            sdk.offer.annual?.storeProduct.price = Decimal(string: price)!
            sdk.offer.annual?.storeProduct.localizedPriceString = "$" + price
            let plans = try await load()
            expect(plans[0].annualSavingsPercent(comparedWith: plans[1]) == nil)
        }

        let invalid: [(inout RevenueCat.Offering) -> Void] = [
            { $0.monthly = nil }, { $0.identifier = "" }, { $0.annual?.packageType = .weekly },
            { $0.annual?.storeProduct.productIdentifier = "wrong" },
            { $0.monthly?.storeProduct.subscriptionGroupIdentifier = "different" },
            { $0.monthly?.storeProduct.currencyCode = nil }, { $0.monthly?.storeProduct.currencyCode = "CAD" },
            { $0.monthly?.storeProduct.localizedPriceString = "" }, { $0.annual?.storeProduct.price = 0 },
            { $0.annual?.storeProduct.productType = .consumable },
            { $0.monthly?.storeProduct.isFamilyShareable = true }, { $0.annual?.storeProduct.installmentsInfo = true },
            { $0.monthly?.storeProduct.subscriptionPeriod?.value = 2 },
            { $0.annual?.storeProduct.subscriptionPeriod?.unit = .week },
            { $0.monthly?.storeProduct.introductoryDiscount?.price = 1 },
            { $0.monthly?.storeProduct.introductoryDiscount?.paymentMode = .payAsYouGo },
            { $0.monthly?.storeProduct.introductoryDiscount?.numberOfPeriods = 0 },
            { $0.annual?.storeProduct.introductoryDiscount?.price = 1 },
            { $0.annual?.storeProduct.introductoryDiscount?.paymentMode = .payAsYouGo },
            { $0.annual?.storeProduct.introductoryDiscount?.numberOfPeriods = 0 },
            { $0.annual?.storeProduct.introductoryDiscount?.subscriptionPeriod.value = Int.max }
        ]
        for change in invalid {
            sdk.offer = .init()
            change(&sdk.offer)
            await reject(.unavailable, load)
        }
        sdk.offer = .init()
        let displayed = try await load()
        let shown = displayed[0]
        let changes: [(inout RevenueCat.Offering) -> Void] = [
            { $0.identifier = "second" }, { $0.annual?.identifier = "new-package" },
            { $0.annual?.storeProduct.localizedPriceString = "$42" }, { $0.annual?.storeProduct.price = 42 },
            { $0.annual?.storeProduct.currencyCode = "CAD"; $0.monthly?.storeProduct.currencyCode = "CAD" },
            { $0.annual?.storeProduct.subscriptionGroupIdentifier = "new"; $0.monthly?.storeProduct.subscriptionGroupIdentifier = "new" },
            { $0.annual?.storeProduct.introductoryDiscount?.numberOfPeriods = 1 }
        ]
        for change in changes {
            sdk.offer = .init()
            change(&sdk.offer)
            await reject(.changedOffer) { try await buy(shown) }
        }
        sdk.offer = .init()
        for eligibility in [Purchases.Eligibility.unknown, .ineligible] {
            sdk.eligibility = eligibility
            await reject(.changedOffer) { try await buy(shown) }
            await reject(.changedOffer) { try await buy(displayed[1]) }
        }
        sdk.eligibility = .eligible
        let current = try await load()[0]
        await reject(.accountChanged) { try await buy(shown) }
        sdk.duringEligibility = { LiveSession.active = LiveSession() }
        await reject(.accountChanged) { try await buy(current) }
        sdk.duringEligibility = nil
        LiveSession.active = first
        expect(sdk.transactions == 0 && verifications == 0)

        let storeChanges: [(inout Product) -> Void] = [
            { $0.id = "different" }, { $0.type = .consumable }, { $0.isFamilyShareable = true },
            { $0.price = 42 }, { $0.displayPrice = "$42" }, { $0.priceFormatStyle = .init(code: "CAD") },
            { $0.subscription = nil }, { $0.subscription?.subscriptionGroupID = "other" },
            { $0.subscription?.subscriptionPeriod.value = 6 }, { $0.subscription?.subscriptionPeriod.unit = .week },
            { $0.subscription?.pricingTerms[0].billingPlanType = .monthly },
            { $0.subscription?.introductoryOffer = nil }, { $0.subscription?.introductoryOffer?.type = .promotional },
            { $0.subscription?.introductoryOffer?.price = 1 }, { $0.subscription?.introductoryOffer?.paymentMode = .payUpFront },
            { $0.subscription?.introductoryOffer?.periodCount = 1 }, { $0.subscription?.introductoryOffer?.period.value = 3 },
            { $0.subscription?.eligible = false }
        ]
        for change in storeChanges {
            Product.fixture = [Product()]
            change(&Product.fixture[0])
            await reject(.changedOffer) { try await buy(current) }
        }
        for unavailable in [[], [Product(), Product()]] {
            Product.fixture = unavailable
            await reject(.changedOffer) { try await buy(current) }
        }
        Product.fixture = [Product()]
        Product.duringLookup = { throw URLError(.notConnectedToInternet) }
        await reject(.unavailable) { try await buy(current) }
        Product.duringLookup = { LiveSession.active = LiveSession() }
        await reject(.accountChanged) { try await buy(current) }
        Product.duringLookup = { AppStore.canMakePayments = false }
        LiveSession.active = first
        await reject(.unavailable) { try await buy(current) }
        AppStore.canMakePayments = true
        Product.duringLookup = nil
        expect(sdk.transactions == 0 && verifications == 0)

        LiveSession.active.account.billingVerificationPending = true
        await reject(.verification) { try await buy(current) }
        expect(sdk.transactions == 0)
        LiveSession.active = first

        typealias Checkout = Adapter.Checkout
        Vault.locked = true
        do {
            _ = try await buy(current)
            fatalError("Checkout without a durable marker")
        } catch { expect(sdk.transactions == 0) }
        Vault.locked = false
        sdk.cancel = true
        expect(try await buy(current) == nil)
        sdk.cancel = false
        expect(try Checkout.status(first) == .ready)
        sdk.error = .paymentPendingError
        await reject(.pending) { try await buy(current) }
        await reject(.unavailable) { try await buy(current) }
        expect(sdk.transactions == 2 && verifications == 0)
        app.clear()
        expect(try Checkout.status(first) == .approval)
        expect(try Checkout.afterRefresh(first) == .approval)
        LiveSession.active.account.paid = true
        LiveSession.active.account.revenueCat = true
        LiveSession.active.account.stale = true
        expect(try Checkout.afterRefresh(LiveSession.active, declined:true) == .approval)
        LiveSession.active = first
        await reject(.verification, load)
        LiveSession.active = LiveSession()
        expect(try Checkout.status(LiveSession.active) == .ready)
        await reject(.accountChanged) { try Checkout.afterRefresh(first, declined:true) }
        LiveSession.active = first
        LiveSession.active.account.billingVerificationPending = true
        expect(try Checkout.afterRefresh(LiveSession.active, declined:true) == .approval)
        LiveSession.active = first
        expect(try Checkout.afterRefresh(first, declined:true) == .ready)
        sdk.error = nil
        await reject(.verification) { try await buy(load()[0]) }
        expect(sdk.transactions == 3 && verifications == 1)
        expect(try Checkout.afterRefresh(first) == .verifying)
        await reject(.verification, load)
        expect(try Checkout.afterRefresh(first, declined:true) == .ready)
        sdk.duringPurchase = { LiveSession.active = LiveSession() }
        await reject(.accountChanged) { try await buy(load()[0]) }
        expect(sdk.transactions == 4 && verifications == 1)

        LiveSession.active = first
        LiveService.known = true
        LiveService.limits.reply -= 1
        let restored = try await app.restore(for: first, catalog: catalog) { _ in
            LiveSession.active.account.paid = true
            LiveSession.active.account.revenueCat = true
            return LiveSession.active
        }
        expect(try Checkout.status(restored) == .ready && Vault.records.isEmpty)
        LiveService.known = false
        LiveService.limits = first.account.plus
        expect(restored.account.paid && sdk.restores == 1 && sdk.transactions == 4)
        LiveSession.active = first
        sdk.duringPurchase = nil
        sdk.cancel = true
        sdk.eligibility = .ineligible
        let standard = try await load()
        await reject(.changedOffer) { try await buy(standard[0]) }
        Product.fixture[0].subscription?.eligible = false
        expect(try await buy(standard[0]) == nil)
        Product.fixture = [Product(id: "month", price: 5, displayPrice: "$5",
                                   subscription: .init(subscriptionPeriod: .init(unit: .month)))]
        await reject(.changedOffer) { try await buy(standard[1]) }
        Product.fixture[0].subscription?.introductoryOffer?.periodCount = 1
        await reject(.changedOffer) { try await buy(standard[1]) }
        Product.fixture[0].subscription?.eligible = false
        expect(try await buy(standard[1]) == nil)
        sdk.eligibility = .eligible
        let trial = try await load()[1]
        await reject(.changedOffer) { try await buy(trial) }
        Product.fixture[0].subscription?.eligible = true
        Product.fixture[0].subscription?.introductoryOffer?.paymentMode = .payUpFront
        await reject(.changedOffer) { try await buy(trial) }
        Product.fixture[0].subscription?.introductoryOffer?.paymentMode = .freeTrial
        Product.fixture[0].subscription?.introductoryOffer?.price = 1
        await reject(.changedOffer) { try await buy(trial) }
        Product.fixture[0].subscription?.introductoryOffer?.price = 0
        expect(try await buy(trial) == nil)
        sdk.offer.monthly?.storeProduct.introductoryDiscount = nil
        let regular = try await load()[1]
        await reject(.changedOffer) { try await buy(regular) }
        Product.fixture[0].subscription?.introductoryOffer = nil
        expect(try await buy(regular) == nil)
        expect(sdk.transactions == 8 && verifications == 1)
        sdk.offer = .init()
        Product.storefront = ["year": Product(), "month": month]
        sdk.offer.annual = nil
        expect(try await buy(verifiedOffers()[0]) == nil)
        sdk.offer = .init()
        sdk.offer.monthly = nil
        expect(try await buy(verifiedOffers()[0]) == nil)
        sdk.offer = .init()
        expect(try await buy(verifiedOffers()[0]) == nil)
        expect(sdk.transactions == 11 && verifications == 1)
        print("\(checks) offline sandbox adapter checks passed")
    }
}
