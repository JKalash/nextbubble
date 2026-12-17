#if NEXTBUBBLE_SALES
import Foundation
import StoreKit

extension StoreAccess {
    static let changed = Notification.Name("NextBubbleBillingChanged")
    typealias Receipt = VerificationResult<StoreKit.Transaction>

    enum Issue: LocalizedError {
        case differentOwner, invalid, unavailable, restricted, pending, retry, rejected

        var errorDescription: String? {
            switch self {
            case .differentOwner: return NSLocalizedString("Use the NextBubble account you purchased with, then restore purchases.", tableName: "Account", comment: "")
            case .invalid: return NSLocalizedString("The App Store couldn’t verify this purchase. Try restoring it later.", tableName: "Account", comment: "")
            case .unavailable: return NSLocalizedString("Can’t load the subscription right now. Check your connection and try again.", tableName: "Account", comment: "")
            case .restricted: return NSLocalizedString("Purchases are restricted on this device. You can still restore purchases.", tableName: "Account", comment: "")
            case .pending: return NSLocalizedString("Your purchase is awaiting approval. Plus will activate after approval and verification.", tableName: "Account", comment: "")
            case .retry: return NSLocalizedString("We couldn’t check your purchase right now. Don’t buy again. Check your connection, then restore purchases.", tableName: "Account", comment: "")
            case .rejected: return NSLocalizedString("This purchase couldn’t be verified. Check your Apple Account and the NextBubble account you purchased with.", tableName: "Account", comment: "")
            }
        }
    }

    // Only the configured auto-renewable product can be sold. This build
    // doesn't advertise promotional prices or introductory offers.
    static func price(for product: Product, account: LiveAccount) -> String? {
        guard account.appAccountToken != nil, account.productID == product.id,
              product.type == .autoRenewable, let subscription = product.subscription,
              subscription.introductoryOffer == nil else { return nil }
        let length = subscription.subscriptionPeriod.formatted(product.subscriptionPeriodFormatStyle)
        guard !length.isEmpty else { return nil }
        return "\(product.displayPrice) / \(length)"
    }

    private static func owner(_ session: LiveSession, productID: String) throws -> UUID {
        let active = try current(session)
        // A foreground recovery or delayed response can arrive while a
        // deletion is unresolved. Leave the purchase unfinished for review.
        guard active.pendingDeletion != true, session.pendingDeletion != true,
              let owner = active.account.appAccountToken, session.account.appAccountToken == owner,
              productID == session.account.productID, productID == active.account.productID else {
            throw Issue.unavailable
        }
        return owner
    }

    private struct Key: Hashable {
        let login: String
        let transaction: UInt64
        let signed: Date
    }

    // Launch recovery, the updates listener and an explicit restore may see
    // the same transaction. Serialize different versions so an older response
    // cannot arrive late and overwrite a refund.
    private static var checks: [Key:Task<LiveSession,Error>] = [:]
    private static var lastCheck: Key?

    // One finite retry loop per delivery. Keep the receipt in memory only.
    // Retry verification, never purchase or AppStore.sync(). A manual restore
    // shares an in-flight check and can end the wait early.
    private static var retries: [Key:Task<Void,Never>] = [:]

    private static func retryDelivery(_ result: Receipt, session: LiveSession, key: Key) {
        guard retries[key] == nil else { return }
        retries[key] = Task {
            defer { if !Task.isCancelled { retries[key] = nil } }
            for delay in [3, 15, 60] {
                do {
                    try await Task.sleep(for:.seconds(delay))
                    _ = try current(session)
                    _ = try await verify(result,for:session)
                    return
                } catch Issue.retry { continue }
                catch { return }
            }
        }
    }

    private static func status(_ result: Receipt, session: LiveSession) async throws -> LiveAccount {
        let request = try LiveService.request("subscription",
            data:["transaction":result.jwsRepresentation], token:session.token)
        let data: Data
        let response: URLResponse
        do { (data,response) = try await AIClient.defaultSession.data(for:request) }
        catch is URLError { throw Issue.retry }
        guard let http = response as? HTTPURLResponse else { throw Issue.retry }
        switch http.statusCode {
        case 422: throw Issue.rejected
        case 403: throw Issue.unavailable
        case 429, 500...599: throw Issue.retry
        default: try LiveService.check(http,data,request:request)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { input in
            let raw = try input.singleValueContainer().decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
            guard let date = formatter.date(from:raw) else { throw Issue.retry }
            return date
        }
        guard let account = try? decoder.decode(LiveAccount.self,from:data) else { throw Issue.retry }
        return account
    }

    static func verify(_ result: Receipt, for session: LiveSession) async throws -> LiveSession {
        guard case .verified(let transaction) = result, transaction.productType == .autoRenewable else {
            throw Issue.invalid
        }
        let expected = try owner(session, productID:transaction.productID)
        guard transaction.appAccountToken == expected else { throw Issue.differentOwner }
        let key = Key(login:session.token, transaction:transaction.id, signed:transaction.signedDate)
        if let check = checks[key] { return try await check.value }
        let previous = lastCheck.flatMap { checks[$0] }
        let check = Task<LiveSession,Error> {
            _ = await previous?.result
            _ = try owner(session, productID:transaction.productID)
            let account = try await status(result, session:session)
            guard account.appAccountToken == expected, account.productID == transaction.productID else {
                throw Issue.invalid
            }
            _ = try owner(session, productID:transaction.productID)
            let updated = try update(session, with:account)
            NotificationCenter.default.post(name:changed, object:nil)
            // Server status includes billing grace. Leave a fresh, undelivered
            // purchase in the queue for a later retry.
            guard updated.account.paid || transaction.revocationDate != nil || transaction.isUpgraded ||
                    (transaction.expirationDate ?? .distantFuture) <= Date() else { throw Issue.retry }
            await transaction.finish()
            return try current(updated)
        }
        checks[key] = check
        lastCheck = key
        defer {
            checks.removeValue(forKey:key)
            if lastCheck == key { lastCheck = nil }
        }
        do {
            let delivered = try await check.value
            retries.removeValue(forKey:key)?.cancel()
            return delivered
        } catch Issue.retry {
            retryDelivery(result,session:session,key:key)
            throw Issue.retry
        } catch {
            retries.removeValue(forKey:key)?.cancel()
            throw error
        }
    }

    /// Check existing access before presenting the payment sheet. This also
    /// retries delivery after a successful purchase with a lost network reply.
    static func restoreCurrent(_ session: LiveSession) async throws -> LiveSession? {
        guard let id = session.account.productID else { throw Issue.unavailable }
        _ = try owner(session, productID:id)
        for await result in StoreKit.Transaction.currentEntitlements {
            guard result.unsafePayloadValue.productID == id else { continue }
            return try await verify(result, for:session)
        }
        _ = try current(session)
        return nil
    }

    static func purchase(_ product: Product, for session: LiveSession) async throws -> LiveSession? {
        try await purchase(product, for:session) { item, owner in
            try await item.purchase(options:[.appAccountToken(owner)])
        }
    }

    // Only the system checkout varies in simulator tests. Use the same
    // account selection, eligibility, restore and delivery checks in both.
    static func purchase(_ product: Product, for session: LiveSession,
                         checkout: (Product, UUID) async throws -> Product.PurchaseResult) async throws -> LiveSession? {
        guard price(for:product,account:session.account) != nil else { throw Issue.unavailable }
        if let existing = try await restoreCurrent(session) { return existing }
        let expected = try owner(session,productID:product.id)
        let active = try current(session)
        guard !active.account.paid else { return active }
        guard AppStore.canMakePayments else { throw Issue.restricted }
        switch try await checkout(product,expected) {
        case .success(let result): return try await verify(result, for:session)
        case .pending: throw Issue.pending
        case .userCancelled: return nil
        @unknown default: throw Issue.invalid
        }
    }

    private static func reconcile(_ result: Receipt) async {
        guard let session = LiveSession.current(), let owner = session.account.appAccountToken,
              case .verified(let item) = result, item.productID == session.account.productID,
              item.appAccountToken == owner else { return }
        // Unfinished deliveries can also recover on foregrounding or restore.
        _ = try? await verify(result, for:session)
    }

    static func listen() async {
        for await update in StoreKit.Transaction.updates {
            if Task.isCancelled { return }
            await reconcile(update)
        }
    }

    static func recover() async {
        guard LiveSession.current()?.account.productID != nil else { return }
        for await update in StoreKit.Transaction.unfinished {
            if Task.isCancelled { return }
            await reconcile(update)
        }
    }
}
#endif
