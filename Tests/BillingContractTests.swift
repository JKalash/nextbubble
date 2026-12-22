#if !targetEnvironment(simulator)
#error("Test host only")
#endif
import XCTest
import StoreKit
import StoreKitTest
@testable import BillingHost

/// Xcode catalogue -> production Swift client -> loopback service -> temporary PostgreSQL.
@MainActor final class BillingContractTests: XCTestCase {
    let productID = "invalid.billing.test.plus"
    struct Challenge: Decodable { let nonce: String }
    struct Login: Decodable { let account: LiveAccount; let token: String }

    private func login(_ code: String) async throws -> LiveSession {
        let challenge: Challenge = try await LiveService.call("challenge")
        let answer: Login = try await LiveService.call("sign-in",data:["code":code,"nonce":challenge.nonce])
        XCTAssertEqual(answer.account.productID,productID)
        XCTAssertNotNil(answer.account.appAccountToken)
        XCTAssertFalse(answer.account.paid)
        let session = LiveSession(token:answer.token,account:answer.account,host:Vault.host)
        try session.save()
        return session
    }

    private func latest(where condition: (StoreKit.Transaction) -> Bool) async throws -> StoreAccess.Receipt {
        for _ in 0..<50 {
            if let proof = await StoreKit.Transaction.latest(for:productID),
               condition(try proof.payloadValue) { return proof }
            try await Task.sleep(for:.milliseconds(100))
        }
        throw TranslateIssue("Missing StoreKit update.")
    }

    private func waitForDelivery(_ id: UInt64, paid: Bool) async throws {
        for _ in 0..<50 {
            var pending = false
            for await entry in StoreKit.Transaction.unfinished where entry.unsafePayloadValue.id == id {
                pending = true
            }
            if !pending && LiveSession.current()?.account.paid == paid { return }
            try await Task.sleep(for:.milliseconds(100))
        }
        throw TranslateIssue("StoreKit update did not settle.")
    }

    private func useTranslation() async throws {
        var settings = Preferences()
        settings.primary = .en
        let result = try await AIClient(settings:settings).translate(
            "¿Un café?",direction:Direction(from:.es,to:.en)) { _ in }
        XCTAssertEqual(result,"Coffee?")
    }

    /// A simulator that has just started can briefly return an empty catalogue.
    private func testProduct() async throws -> Product {
        for _ in 0..<100 {
            if let product = try await Product.products(for:[productID]).first { return product }
            try await Task.sleep(for:.milliseconds(100))
        }
        throw TranslateIssue("The simulated store returned no product.")
    }

    func testRenewalDeletionRestoreAndRefund() async throws {
        XCTAssertEqual(Vault.host,"billing.invalid")
        let url = try XCTUnwrap(Bundle.main.url(forResource:"Products",withExtension:"storekit"))
        let store = try SKTestSession(contentsOf:url)
        store.resetToDefaultState()
        store.disableDialogs = true
        store.clearTransactions()
        defer {
            store.clearTransactions()
            try? LiveSession.current()?.remove()
        }
        let listener = Task { await StoreAccess.listen() }
        defer { listener.cancel() }
        let user = try await login("synthetic-only")
        defer { try? Vault.eraseAccountData(host:user.host,id:user.account.accountID) }
        let owner = try XCTUnwrap(user.account.appAccountToken)
        XCTAssertEqual(user.account.remaining.translation,2)
        _ = try user.settingConsent(true,pasteboardVersion:0,automatic:false)
        try await useTranslation()
        let product = try await testProduct()
        // A fresh simulator can show an Apple Account prompt even when the
        // catalogue disables dialogs. Only SKTestSession may create a purchase.
        let bought = try await StoreAccess.purchase(product,for:user) { item, account in
            XCTAssertEqual(item.id,productID)
            XCTAssertEqual(account,owner)
            let simulated = try await store.buyProduct(identifier:item.id,options:[.appAccountToken(account)])
            XCTAssertEqual(simulated.environment,.xcode)
            let receipt = try await latest { $0.id == simulated.id && $0.appAccountToken == account }
            return .success(receipt)
        }
        let paid = try XCTUnwrap(bought)
        XCTAssertTrue(paid.account.paid)
        XCTAssertTrue(paid.consent)
        XCTAssertEqual(paid.account.cap.translation,10)
        XCTAssertEqual(paid.account.remaining.translation,9)
        let repeatTap = try await StoreAccess.purchase(product,for:paid) { _,_ in
            XCTFail("Already delivered purchase must not open another checkout")
            return .userCancelled
        }
        XCTAssertEqual(repeatTap?.account.paid,true)
        XCTAssertEqual(store.allTransactions().count,1)
        let first = try await latest { $0.appAccountToken == owner }
        let original = try first.payloadValue
        XCTAssertEqual(original.environment,.xcode)
        try store.forceRenewalOfSubscription(productIdentifier:productID)
        let renewed = try await latest { $0.id != original.id }
        let renewal = try renewed.payloadValue
        XCTAssertEqual(renewal.originalID,original.originalID)
        XCTAssertEqual(renewal.appAccountToken,owner)
        try await waitForDelivery(renewal.id,paid:true)
        let current = try await StoreAccess.refresh(paid)
        XCTAssertTrue(current.account.paid)
        XCTAssertEqual(current.account.remaining.translation,9)

        var prefs = Preferences()
        prefs.myTexts = "only in the old account"
        try Vault.save(prefs)
        let result: [String:Bool] = try await LiveService.call("account",method:"DELETE",token:current.token)
        XCTAssertEqual(result["ok"],true)
        try current.remove()

        let other = try await login("synthetic-other")
        XCTAssertNotEqual(other.account.appAccountToken,owner)
        do {
            _ = try await StoreAccess.restoreCurrent(other)
            XCTFail("Restore accepted the wrong account")
        } catch { XCTAssertEqual(error as? StoreAccess.Issue,.differentOwner) }
        // Independently verify the same boundary on the service.
        do {
            let _: LiveAccount = try await LiveService.call("subscription",
                data:["transaction":renewed.jwsRepresentation],token:other.token)
            XCTFail("Service granted the wrong account")
        } catch { XCTAssertTrue(error.localizedDescription.contains("confirm this purchase")) }
        let otherStatus = try await StoreAccess.refresh(other)
        XCTAssertFalse(otherStatus.account.paid)

        let fresh = try await login("synthetic-only")
        defer { try? Vault.eraseAccountData(host:fresh.host,id:fresh.account.accountID) }
        XCTAssertNotEqual(fresh.account.accountID,user.account.accountID)
        XCTAssertEqual(fresh.account.appAccountToken,owner)
        XCTAssertTrue(try Vault.load().myTexts.isEmpty)
        // The same Apple subscription must restore without a second purchase.
        let restored = try await StoreAccess.restoreCurrent(fresh)
        let active = try XCTUnwrap(restored)
        XCTAssertTrue(active.account.paid)
        XCTAssertFalse(active.consent)
        XCTAssertEqual(active.account.remaining.translation,10)
        _ = try active.settingConsent(true,pasteboardVersion:0,automatic:false)
        for _ in 0..<3 { try await useTranslation() }
        let spent = try await StoreAccess.refresh(active)
        XCTAssertEqual(spent.account.remaining.translation,7)
        try store.refundTransaction(identifier:UInt(renewal.id))
        _ = try await latest { $0.id == renewal.id && $0.revocationDate != nil }
        try await waitForDelivery(renewal.id,paid:false)
        let free = try await StoreAccess.refresh(spent)
        XCTAssertFalse(free.account.paid)
        XCTAssertEqual(free.account.cap.translation,2)
        XCTAssertEqual(free.account.remaining.translation,0)
        do {
            try await useTranslation()
            XCTFail("Downgraded account exceeded free usage")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("Daily limit"))
            let time = free.account.reset.formatted(date: .omitted, time: .shortened)
            XCTAssertTrue(error.localizedDescription.contains("Resets at \(time)"))
            XCTAssertEqual((error as? TranslateIssue)?.retryable, false)
        }
    }
}
