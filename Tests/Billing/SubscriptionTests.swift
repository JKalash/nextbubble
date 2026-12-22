import StoreKit
import StoreKitTest
import XCTest
@testable import BillingHost

@MainActor final class SubscriptionTests: XCTestCase {
    let productID = "invalid.billing.test.plus"

    private func profile(owner: UUID = UUID()) throws -> LiveSession {
        XCTAssertEqual(Vault.host, "billing.invalid")
        let limits = Allowance(reply:3,guidance:1,translation:5)
        let account = LiveAccount(accountID:UUID(),appAccountToken:owner,paid:false,
            productID:productID,remaining:limits,cap:limits,plus:limits,
            expires:Date().addingTimeInterval(3600),reset:Date())
        let user = LiveSession(token:UUID().uuidString,account:account,host:Vault.host)
        try user.save()
        return user
    }

    private func storeKit() throws -> SKTestSession {
        let url = try XCTUnwrap(Bundle.main.url(forResource:"Products",withExtension:"storekit"))
        let store = try SKTestSession(contentsOf:url)
        store.resetToDefaultState()
        store.disableDialogs = true
        store.clearTransactions()
        return store
    }

    /// A simulator that has just started can briefly return an empty catalogue.
    private func testProduct() async throws -> Product {
        for _ in 0..<100 {
            if let product = try await Product.products(for:[productID]).first { return product }
            try await Task.sleep(for:.milliseconds(100))
        }
        throw TranslateIssue("The simulated store returned no product.")
    }

    private func syntheticReceipt(_ store: SKTestSession, owner: UUID) async throws -> StoreAccess.Receipt {
        // Only SKTestSession creates transactions. No sign-in, purchase sheet or AppStore.sync().
        let simulated = try await store.buyProduct(identifier:productID,options:[.appAccountToken(owner)])
        XCTAssertEqual(simulated.environment,.xcode)
        XCTAssertEqual(simulated.appAccountToken,owner)
        // SKTestSession can return before StoreKit 2 publishes this purchase.
        // Never accept the previous test's receipt or repeat the purchase.
        for _ in 0..<50 {
            if let receipt = await StoreKit.Transaction.latest(for:productID) {
                let item = try receipt.payloadValue
                if item.id == simulated.id && item.appAccountToken == owner { return receipt }
            }
            try await Task.sleep(for:.milliseconds(100))
        }
        throw TranslateIssue("Missing StoreKit receipt for the simulated purchase.")
    }

    private func expect(_ issue: StoreAccess.Issue, action: () async throws -> Void) async {
        do { try await action(); XCTFail("Expected failure") }
        catch { XCTAssertEqual(error as? StoreAccess.Issue,issue) }
    }

    private func unfinished() async -> Bool {
        for await entry in StoreKit.Transaction.unfinished where entry.unsafePayloadValue.productID == productID {
            return true
        }
        return false
    }

    func testEmptyRestoreAndPrice() async throws {
        let store = try storeKit()
        defer { store.clearTransactions() }
        let user = try profile()
        defer { try? user.remove() }
        let restored = try await StoreAccess.restoreCurrent(user)
        XCTAssertNil(restored)
        let product = try await testProduct()
        let price = try XCTUnwrap(StoreAccess.price(for:product,account:user.account))
        XCTAssertTrue(price.contains(product.displayPrice))
        XCTAssertTrue(price.lowercased().contains("month"))
        var incomplete = user.account
        incomplete.appAccountToken = nil
        XCTAssertNil(StoreAccess.price(for:product,account:incomplete))
    }

    func testPendingAndCancelledCheckoutCannotGrantAccessOrSendAReceipt() async throws {
        let store = try storeKit()
        let owner = UUID()
        let user = try profile(owner:owner)
        defer { store.clearTransactions(); try? user.remove() }
        BillingTransport.prepare(user,paid:true)
        let product = try await testProduct()
        var calls = 0
        let cancelled = try await StoreAccess.purchase(product,for:user) { item, account in
            calls += 1
            XCTAssertEqual(item.id,productID)
            XCTAssertEqual(account,owner)
            return .userCancelled
        }
        XCTAssertNil(cancelled)
        await expect(.pending) {
            _ = try await StoreAccess.purchase(product,for:user) { _,_ in
                calls += 1
                return .pending
            }
        }
        XCTAssertEqual(calls,2)
        XCTAssertEqual(BillingTransport.count,0)
        XCTAssertTrue(store.allTransactions().isEmpty)
        XCTAssertFalse(try XCTUnwrap(LiveSession.current()).account.paid)
    }

    func testRetryAfterOutageAndLostDelivery() async throws {
        let store = try storeKit()
        let owner = UUID()
        let user = try profile(owner:owner)
        defer { store.clearTransactions(); try? user.remove() }
        let receipt = try await syntheticReceipt(store,owner:owner)
        BillingTransport.prepare(user,status:503)
        await expect(.retry) { _ = try await StoreAccess.verify(receipt,for:user) }
        BillingTransport.prepare(user,status:422)
        await expect(.rejected) { _ = try await StoreAccess.verify(receipt,for:user) }
        BillingTransport.prepare(user,paid:false)
        await expect(.retry) { _ = try await StoreAccess.verify(receipt,for:user) }
        let retained = await unfinished()
        XCTAssertTrue(retained)
        XCTAssertFalse(try XCTUnwrap(LiveSession.current()).account.paid)
        BillingTransport.prepare(user,paid:true)
        await StoreAccess.recover()
        XCTAssertTrue(try XCTUnwrap(LiveSession.current()).account.paid)
        let pending = await unfinished()
        XCTAssertFalse(pending)
        let restored = try await StoreAccess.restoreCurrent(user)
        XCTAssertTrue(try XCTUnwrap(restored).account.paid)
    }

    func testTemporaryOutageRecoversWithoutAnotherPurchaseOrManualRestore() async throws {
        let store = try storeKit()
        let owner = UUID()
        let user = try profile(owner:owner)
        defer { store.clearTransactions(); try? user.remove() }
        let receipt = try await syntheticReceipt(store,owner:owner)
        BillingTransport.prepare(user,status:503)
        await expect(.retry) { _ = try await StoreAccess.verify(receipt,for:user) }
        XCTAssertEqual(BillingTransport.count,1)
        let retained = await unfinished()
        XCTAssertTrue(retained)
        BillingTransport.prepare(user,paid:true)
        for _ in 0..<50 {
            if LiveSession.current()?.account.paid == true, !(await unfinished()) { break }
            try await Task.sleep(for:.milliseconds(100))
        }
        XCTAssertTrue(try XCTUnwrap(LiveSession.current()).account.paid)
        let pending = await unfinished()
        XCTAssertFalse(pending)
        XCTAssertEqual(BillingTransport.count,1)
        XCTAssertEqual(store.allTransactions().count,1)
    }

    func testRetryStopsWhenTheLoginChangesOrVerificationIsRejected() async throws {
        for action in ["login", "rejection", "manual restore"] {
            let store = try storeKit()
            let owner = UUID()
            let user = try profile(owner:owner)
            defer { store.clearTransactions(); try? LiveSession.current()?.remove() }
            let receipt = try await syntheticReceipt(store,owner:owner)
            BillingTransport.prepare(user,status:503)
            await expect(.retry) { _ = try await StoreAccess.verify(receipt,for:user) }
            switch action {
            case "login":
                _ = try profile(owner:owner)
            case "rejection":
                BillingTransport.prepare(user,status:422)
                await expect(.rejected) { _ = try await StoreAccess.verify(receipt,for:user) }
            default:
                BillingTransport.prepare(user,paid:true)
                _ = try await StoreAccess.restoreCurrent(user)
            }
            BillingTransport.prepare(user,paid:true)
            try await Task.sleep(for:.milliseconds(3400))
            XCTAssertEqual(BillingTransport.count,0,action)
            XCTAssertEqual(LiveSession.current()?.account.paid,action == "manual restore",action)
            let pending = await unfinished()
            XCTAssertEqual(pending,action != "manual restore",action)
        }
    }

    func testUnconfirmedDeletionPausesDeliveryUntilReviewed() async throws {
        let store = try storeKit()
        let owner = UUID()
        let user = try profile(owner:owner)
        defer { store.clearTransactions(); try? user.remove() }
        let receipt = try await syntheticReceipt(store,owner:owner)

        // Interrupt delivery after the request but before its response.
        BillingTransport.prepare(user,paid:true) {
            _ = try! user.markingDeletionPending(true)
        }
        await expect(.unavailable) { _ = try await StoreAccess.verify(receipt,for:user) }
        let pending = try XCTUnwrap(LiveSession.current())
        XCTAssertTrue(pending.pendingDeletion == true)
        XCTAssertFalse(pending.account.paid)
        BillingTransport.prepare(pending,paid:true)
        await StoreAccess.recover()
        await expect(.unavailable) { _ = try await StoreAccess.restoreCurrent(pending) }
        XCTAssertEqual(BillingTransport.count,0)
        let retained = await unfinished()
        XCTAssertTrue(retained)

        _ = try pending.markingDeletionPending(false)
        await StoreAccess.recover()
        XCTAssertEqual(BillingTransport.count,1)
        XCTAssertTrue(try XCTUnwrap(LiveSession.current()).account.paid)
        XCTAssertNil(LiveSession.approvedToken)
        let remaining = await unfinished()
        XCTAssertFalse(remaining)
    }

    func testDifferentOwnerAndLoginChangeCannotGrantAccess() async throws {
        let store = try storeKit()
        defer { store.clearTransactions(); try? LiveSession.current()?.remove() }
        let owner = UUID()
        let receipt = try await syntheticReceipt(store,owner:owner)
        let other = try profile()
        BillingTransport.prepare(other,paid:true)
        await expect(.differentOwner) { _ = try await StoreAccess.restoreCurrent(other) }
        XCTAssertEqual(BillingTransport.count,0)
        let original = try profile(owner:owner)
        BillingTransport.prepare(original,paid:true) { try! other.save() }
        do {
            _ = try await StoreAccess.verify(receipt,for:original)
            XCTFail("An in-flight check accepted a superseded login")
        } catch { XCTAssertEqual(error.localizedDescription,LiveService.signIn) }
        XCTAssertEqual(BillingTransport.count,1)
        XCTAssertEqual(LiveSession.current()?.token,other.token)
        XCTAssertFalse(try XCTUnwrap(LiveSession.current()).account.paid)
        let retained = await unfinished()
        XCTAssertTrue(retained)
    }

    func testMismatchedServerOwnerCannotDeliverOrFinish() async throws {
        let store = try storeKit()
        let owner = UUID()
        let user = try profile(owner:owner)
        defer { store.clearTransactions(); try? user.remove() }
        let receipt = try await syntheticReceipt(store,owner:owner)
        var wrong = user
        wrong.account.appAccountToken = UUID()
        BillingTransport.prepare(wrong,paid:true)
        await expect(.invalid) { _ = try await StoreAccess.verify(receipt,for:user) }
        XCTAssertFalse(try XCTUnwrap(LiveSession.current()).account.paid)
        let retained = await unfinished()
        XCTAssertTrue(retained)
    }

    func testCoalescedVerificationAndRefund() async throws {
        let store = try storeKit()
        let owner = UUID()
        let user = try profile(owner:owner)
        defer { store.clearTransactions(); try? user.remove() }
        let receipt = try await syntheticReceipt(store,owner:owner)
        BillingTransport.prepare(user,paid:true)
        async let one = StoreAccess.verify(receipt,for:user)
        async let two = StoreAccess.verify(receipt,for:user)
        let (first,second) = try await (one,two)
        XCTAssertTrue(first.account.paid && second.account.paid)
        XCTAssertEqual(BillingTransport.count,1)
        let transaction = try receipt.payloadValue
        try store.refundTransaction(identifier:UInt(transaction.id))
        BillingTransport.prepare(user,paid:false)
        for _ in 0..<20 {
            if let result = await StoreKit.Transaction.latest(for:productID),
               try result.payloadValue.revocationDate != nil {
                let inactive = try await StoreAccess.verify(result,for:first)
                XCTAssertFalse(inactive.account.paid)
                return
            }
            try await Task.sleep(for:.milliseconds(100))
        }
        XCTFail("Missing Xcode refund")
    }
}
