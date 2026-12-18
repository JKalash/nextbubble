import XCTest
import Security
@testable import KeyboardHost

final class HostedAccountTests: XCTestCase {
    private func fixture(consent: Bool = false, host: String = "synthetic.invalid", lifespan: Double = 60) -> LiveSession {
        let limits = Allowance(reply: 3, guidance: 1, translation: 10)
        let account = LiveAccount(accountID: UUID(), paid: false, productID: nil, remaining: limits,
            cap: limits, plus: limits, expires: Date().addingTimeInterval(lifespan), reset: Date())
        return LiveSession(token: UUID().uuidString, account: account, host: host, consent: consent)
    }

    func testDisplayedPlanIsBoundedByVerificationPeriodAndLogin() throws {
        let now = Date()
        let limits = fixture().account.cap
        let end = now.addingTimeInterval(600)
        var account = LiveAccount(accountID: UUID(), paid: true, productID: nil, remaining: limits,
            cap: limits, plus: limits, expires: end, reset: end)
        XCTAssertFalse(account.needsPlanRefresh(at:now)) // Other billing modes are unaffected.
        account.billingCustomerID = UUID()
        let deadline = now.addingTimeInterval(60)
        for period in [LivePlan.Period.trial, .paid, .grace] {
            account.revenueCat = LivePlan(plan:.annual, period:period, renews:false, expiresAt:end,
                                          verifiedUntil:deadline)
            XCTAssertFalse(account.needsPlanRefresh(at:now))
            XCTAssertTrue(account.needsPlanRefresh(at:deadline))
            XCTAssertEqual(account.revenueCat?.expiresAt,end)
            account.revenueCat = LivePlan(plan:.annual, period:period, renews:true, expiresAt:deadline,
                                          verifiedUntil:end)
            XCTAssertEqual(account.planDeadline,deadline)
            XCTAssertTrue(account.needsPlanRefresh(at:deadline))
        }
        account.revenueCat = LivePlan(plan:.monthly,period:.paid,renews:nil,
                                      expiresAt:end.addingTimeInterval(1),verifiedUntil:end.addingTimeInterval(2))
        XCTAssertEqual(account.planDeadline,end)
        account.billingVerificationPending = true
        XCTAssertTrue(account.needsPlanRefresh(at:now))
        account.billingVerificationPending = nil
        account.revenueCat?.verifiedUntil = nil
        let old = try JSONDecoder().decode(LiveAccount.self, from:JSONEncoder().encode(account))
        XCTAssertTrue(old.needsPlanRefresh(at:now))
        XCTAssertFalse(fixture().account.needsPlanRefresh(at:now))
    }

    func testRenewalRechecksOnceWithoutOverwritingCompanionOrLeakingAcrossConsent() async throws {
        var current = fixture(consent:true)
        let limits = current.account.cap
        let now = Date()
        current.consentID = UUID()
        var stale = LiveAccount(accountID:current.account.accountID, paid:true, productID:nil,
                               remaining:limits, cap:limits, plus:limits, expires:current.account.expires, reset:now)
        stale.proRequired = true
        stale.billingCustomerID = UUID()
        stale.revenueCat = LivePlan(plan:.annual,period:.trial,renews:true,expiresAt:now.addingTimeInterval(-1),
                                    verifiedUntil:now.addingTimeInterval(-1))
        current.account = stale
        try current.save()
        defer { try? current.remove() }
        var paid = stale
        paid.revenueCat = LivePlan(plan:.annual,period:.paid,renews:true,expiresAt:now.addingTimeInterval(3600),
                                   verifiedUntil:now.addingTimeInterval(45))
        let verified = paid
        let once = expectation(description:"One account check for both tools")
        once.assertForOverFulfill = true
        let check = SubscriptionCheck { _ in
            once.fulfill()
            try await Task.sleep(nanoseconds: 20_000_000)
            return verified
        }
        let client = AIClient(settings:Preferences())
        async let preview = client.renewedAccess(using:check)
        async let replies = client.renewedAccess(using:check)
        let proofs = try await [preview,replies]
        await fulfillment(of:[once],timeout:1)
        for proof in proofs {
            XCTAssertNoThrow(try client.approvedRequest(["kind":"translation"],proof:proof))
        }
        XCTAssertEqual(LiveSession.current()?.account.revenueCat?.period,.trial)
        let cached = try await client.renewedAccess(using:check)
        XCTAssertNoThrow(try client.approvedRequest(["kind":"reply"],proof:cached))
        var changed = verified
        changed.billingCustomerID = UUID()
        let mismatch = changed
        do {
            _ = try await client.renewedAccess(using: SubscriptionCheck { _ in mismatch })
            XCTFail("Another customer's grant must never be accepted")
        } catch { XCTAssertEqual((error as? TranslateIssue)?.retryable,false) }
        let deniedOnce = expectation(description:"A paused draft must not repeatedly check an inactive plan")
        deniedOnce.assertForOverFulfill = true
        let inactive = stale
        let denied = SubscriptionCheck { _ in
            deniedOnce.fulfill()
            return inactive
        }
        for _ in 1...3 {
            do {
                _ = try await client.renewedAccess(using:denied)
                XCTFail("Expired trial must not produce new access")
            } catch { XCTAssertEqual((error as? TranslateIssue)?.retryable,false) }
        }
        await fulfillment(of:[deniedOnce], timeout:1)
        let original = current
        do {
            _ = try await client.renewedAccess(using: SubscriptionCheck { _ in
                var withdrawn = original
                withdrawn.consentID = UUID()
                withdrawn.consent = false
                try Vault.putSession(withdrawn,replacing:original)
                return verified
            })
            XCTFail("Consent withdrawal during a lookup must stop the reply")
        } catch { XCTAssertFalse(try XCTUnwrap(LiveSession.current()).consent) }
        XCTAssertThrowsError(try client.approvedRequest(["kind":"reply"],proof:cached))
    }

    func testPendingRenewalKeepsRetryAndNeverUploadsBeforeVerification() async throws {
        var current = fixture(consent:true)
        current.consentID = UUID()
        current.account.billingCustomerID = UUID()
        current.account.proRequired = true
        current.account.billingVerificationPending = true
        try current.save()
        defer { try? current.remove() }
        let pending = current.account
        var paid = LiveAccount(accountID:pending.accountID, paid:true, productID:nil,
                               remaining:pending.plus, cap:pending.plus, plus:pending.plus,
                               expires:pending.expires, reset:pending.reset)
        paid.billingCustomerID = pending.billingCustomerID
        paid.proRequired = true
        paid.revenueCat = LivePlan(plan:.annual,period:.paid,renews:true,
                                   expiresAt:pending.expires,verifiedUntil:pending.expires)
        let verified = paid
        actor Responses {
            var count = 0
            func next(_ pending: LiveAccount, _ verified: LiveAccount) -> LiveAccount {
                count += 1
                return count == 1 ? pending : verified
            }
        }
        let responses = Responses()
        let check = SubscriptionCheck { _ in await responses.next(pending, verified) }
        let client = AIClient(settings:Preferences())
        let draft = ["kind":"translation", "text":"I can only stay for an hour"]
        for _ in 0..<3 {
            do {
                _ = try await client.renewedAccess(using:check)
                XCTFail("No proof until access is verified")
            } catch let issue as TranslateIssue {
                XCTAssertTrue(issue.retryable)
                XCTAssertEqual(issue.compactMessage, "Access check delayed. Retry shortly.")
            }
            XCTAssertThrowsError(try client.approvedRequest(draft))
        }
        let initialReads = await responses.count
        XCTAssertEqual(initialReads, 1)
        let response = try XCTUnwrap(HTTPURLResponse(url: URL(string:"https://synthetic.invalid/v1/assist")!,
                                                 statusCode:503, httpVersion:nil, headerFields:nil))
        XCTAssertThrowsError(try LiveService.check(response, Data(#"{"error":"allowance_unverified"}"#.utf8))) {
            XCTAssertEqual(($0 as? TranslateIssue)?.compactMessage, "Access check delayed. Retry shortly.")
            XCTAssertEqual(($0 as? TranslateIssue)?.retryable, true)
        }
        try await Task.sleep(for:.milliseconds(15100))
        let proof = try await client.renewedAccess(using:check)
        let retry = try client.approvedRequest(draft,proof:proof)
        let body = try XCTUnwrap(retry.httpBody)
        XCTAssertEqual(try JSONDecoder().decode([String:String].self, from:body),draft)
        let finalReads = await responses.count
        XCTAssertEqual(finalReads, 2)
        XCTAssertEqual(LiveSession.current()?.account.billingVerificationPending,true)
    }

    func testSubscriptionOnlyBlocksTextBeforeUploadAndPreservesLogin() throws {
        var current = fixture(consent: true)
        current.account.billingCustomerID = UUID()
        current.account.proRequired = true
        try current.save()
        defer { try? current.remove() }
        XCTAssertEqual(LiveSession.current()?.account.requiresPro, true)
        for kind in ["translation", "reply", "guidance"] {
            XCTAssertThrowsError(try AIClient(settings: Preferences()).approvedRequest(["kind":kind])) {
                XCTAssertEqual(($0 as? TranslateIssue)?.retryable, false)
            }
        }
        let response = try XCTUnwrap(HTTPURLResponse(url: URL(string:"https://synthetic.invalid/v1/assist")!,
                                                 statusCode:403, httpVersion:nil, headerFields:nil))
        XCTAssertThrowsError(try LiveService.check(response, Data(#"{"error":"pro_required"}"#.utf8))) {
            XCTAssertEqual(($0 as? TranslateIssue)?.compactMessage, "Check AI access in NextBubble.")
        }
        XCTAssertEqual(LiveSession.current()?.token, current.token)
        let limits = current.account.plus
        var paid = LiveAccount(accountID:current.account.accountID, paid:true, productID:nil,
            remaining:limits, cap:limits, plus:limits, expires:current.account.expires, reset:Date())
        paid.billingCustomerID = current.account.billingCustomerID
        paid.proRequired = true
        paid.revenueCat = LivePlan(plan:.annual, period:.trial, renews:false,
                                  expiresAt:Date().addingTimeInterval(30), verifiedUntil:Date().addingTimeInterval(15))
        current.account = paid
        try current.update()
        XCTAssertNoThrow(try AIClient(settings: Preferences()).approvedRequest(["kind":"translation"]))
        current.account.revenueCat = LivePlan(plan:.annual, period:.trial, renews:false, expiresAt:Date().addingTimeInterval(-5))
        try current.update()
        XCTAssertThrowsError(try AIClient(settings: Preferences()).approvedRequest(["kind":"translation"]))
    }

    func testHostedHasNoPersonalKeyFallbackOrImplicitConsent() throws {
        var settings = Preferences()
        settings.apiKey = "developer-fixture"
        let current = fixture()
        try current.save()
        defer { try? current.remove() }
        XCTAssertFalse(settings.liveRepliesAvailable)
        XCTAssertThrowsError(try AIClient(settings:Preferences()).approvedRequest(["text":"hello"]))
        var granted = current
        granted.consent = true
        try granted.save()
        XCTAssertTrue(settings.liveRepliesAvailable)
        let request = try AIClient(settings:Preferences()).approvedRequest(["text":"hello"])
        XCTAssertEqual(request.url?.absoluteString, "https://synthetic.invalid/v1/assist")
        XCTAssertEqual(request.value(forHTTPHeaderField:"Authorization"), "Bearer " + current.token)
        XCTAssertNotNil(request.value(forHTTPHeaderField:"Idempotency-Key"))
        try current.save()
        XCTAssertThrowsError(try AIClient(settings:Preferences()).approvedRequest(["text":"hello"]))
    }

    func testUnconfirmedDeletionRevokesAccessAndRejectsLateWrites() throws {
        for wasEnabled in [false, true] {
            let session = fixture(consent: wasEnabled)
            try session.save()
            defer { try? session.remove() }
            let old = try Vault.captureContext()
            let pending = try session.markingDeletionPending(true)
            XCTAssertTrue(try XCTUnwrap(Vault.activeSession()).pendingDeletion == true)
            XCTAssertFalse(pending.consent)
            XCTAssertNil(LiveSession.approvedToken)
            XCTAssertThrowsError(try old.withCurrent { try Vault.load() })
            XCTAssertThrowsError(try session.update())
            XCTAssertThrowsError(try pending.settingConsent(true, pasteboardVersion: 4, automatic: true))
            XCTAssertNil(try Vault.load().automaticReplies)
            try pending.update()
            let dismissed = try pending.markingDeletionPending(false)
            XCTAssertNil(try XCTUnwrap(Vault.activeSession()).pendingDeletion)
            XCTAssertFalse(dismissed.consent)
            XCTAssertNil(LiveSession.approvedToken)
            XCTAssertThrowsError(try pending.markingDeletionPending(true))
            XCTAssertThrowsError(try pending.update())
        }
    }

    func testDeletionReminderIsBoundToOneLogin() throws {
        let session = fixture()
        try session.save()
        let pending = try session.markingDeletionPending(true)
        let other = fixture(consent: true)
        try other.save()
        defer { try? other.remove() }
        XCTAssertThrowsError(try pending.markingDeletionPending(false))
        XCTAssertThrowsError(try pending.markingDeletionPending(true))
        XCTAssertNil(try XCTUnwrap(Vault.activeSession()).pendingDeletion)
        XCTAssertEqual(LiveSession.approvedToken?.token, other.token)
    }

    func testReplyContextCannotFollowASessionSwitch() throws {
        let first = fixture(consent:true)
        try first.save()
        let previous = AIClient(settings:Preferences())
        XCTAssertNoThrow(try previous.verifySession())
        let second = fixture(consent:true)
        try second.save()
        defer { try? second.remove() }
        XCTAssertThrowsError(try previous.approvedRequest(["kind":"guidance"]))
        XCTAssertThrowsError(try previous.verifySession())
        let fresh = AIClient(settings:Preferences())
        XCTAssertNoThrow(try fresh.approvedRequest(["kind":"reply"]))
        var denied = second
        denied.consent = false
        try denied.save()
        XCTAssertThrowsError(try fresh.verifySession())
        let unapproved = AIClient(settings:Preferences())
        try second.save()
        XCTAssertThrowsError(try unapproved.approvedRequest(["kind":"translation"]))
    }

    func testOldReplyCannotResumeAfterRegrantingTheSameLogin() throws {
        let user = fixture()
        try user.save()
        defer {
            try? Vault.eraseAccountData(host:user.host, id:user.account.accountID)
            try? user.remove()
        }
        let first = try user.settingConsent(true,pasteboardVersion:1,automatic:false)
        let stale = AIClient(settings:Preferences())
        let denied = try first.settingConsent(false,pasteboardVersion:2)
        let renewed = try denied.settingConsent(true,pasteboardVersion:3)
        XCTAssertEqual(first.token,renewed.token)
        XCTAssertNotEqual(first.consentID,renewed.consentID)
        XCTAssertThrowsError(try stale.approvedRequest(["kind":"reply"]))
        XCTAssertThrowsError(try stale.verifySession())
        let request = try AIClient(settings:Preferences()).approvedRequest(["kind":"reply"])
        XCTAssertEqual(request.value(forHTTPHeaderField:"Authorization"), "Bearer " + user.token)
    }

    func testExpiredOrDifferentDeploymentRequiresNewSignIn() throws {
        try fixture(consent:true, host:"previous.invalid").save()
        XCTAssertNil(LiveSession.current())
        try fixture(consent:true, lifespan:-1).save()
        XCTAssertNil(LiveSession.current())
        let restored = fixture()
        try restored.save()
        try restored.remove()
        XCTAssertNil(LiveSession.current())
    }

    func testSavedMessagesKeepTheirEndingsAndRejectOversizedEditsAtomically() throws {
        let session = fixture(consent:true)
        try session.save()
        defer {
            try? Vault.eraseAccountData(host:session.host,id:session.account.accountID)
            try? session.remove()
        }
        let store = SavedChatStore.keychain
        let saved = SavedChat(name:"Plans")
        try store.save(saved)
        let common = String(repeating:"👍🏽", count:2_990)
        let original = common + "Only after 6 tonight"
        let revised = common + "Actually after 8"
        XCTAssertEqual(original.unicodeScalars.count,6_000)
        _ = try store.append(id:saved.id,speaker:.them,text:original,language:.en)
        let first = try XCTUnwrap(store.load(id:saved.id))
        XCTAssertEqual(first.thread.turns.first?.text.unicodeScalars.count,6_000)
        XCTAssertTrue(first.thread.turns.first?.text.hasSuffix("Only after 6 tonight") == true)
        let preview = AIClient.ReplyContext(first.thread,language:.en,latest:revised)
        XCTAssertEqual(preview.turns.count,2)
        _ = try store.append(id:saved.id,speaker:.them,text:revised,language:.en)
        _ = try store.append(id:saved.id,speaker:.them,text:revised,language:.en)
        let stored = try XCTUnwrap(store.load(id:saved.id))
        XCTAssertEqual(stored.thread.turns.count,2)
        XCTAssertTrue(stored.thread.turns.last?.text.hasSuffix("Actually after 8") == true)
        let same = AIClient.ReplyContext(stored.thread,language:.en,latest:revised)
        XCTAssertEqual(same.turns.count,2)
        XCTAssertEqual(same.omitted,0)
        XCTAssertThrowsError(try store.append(id:saved.id,speaker:.me,text:original+"!",language:.en))
        XCTAssertTrue(try store.load(id:saved.id) == stored)
    }

    func testOnlyApprovedExamplesAndNoPersonalBank() throws {
        var settings = Preferences()
        settings.myTexts = "sure\nabc@example.com"
        settings.aboutMe = "excluded biography"
        settings.apiKey = "excluded key"
        var client = AIClient(settings:settings)
        client.voiceChat = "excluded title"
        var chat = SavedChat(name:"excluded recipient")
        chat.remember(.init(id:UUID(),text:"see ya"))
        client.approvedChat = chat
        let incoming = client.hostedInput(kind:"translation",language:.en,includeVoice:false)
        XCTAssertNil(incoming["personal"])
        XCTAssertNil(incoming["examples"])
        let reply = client.hostedInput(kind:"reply",language:.es)
        XCTAssertEqual(reply["personal"] as? [String],["see ya"])
        XCTAssertEqual(reply["examples"] as? [String],["sure","[email]"])
        let data = try JSONSerialization.data(withJSONObject:reply)
        XCTAssertFalse(String(decoding:data,as:UTF8.self).contains("excluded"))
    }

    func testPracticeRewriteReachesKeyboardWithoutSendingTheExercise() throws {
        let session = fixture(consent: true)
        try session.save()
        defer {
            try? Vault.eraseAccountData(host: session.host, id: session.account.accountID)
            try? session.remove()
        }
        let owner = try Vault.captureContext()
        // The keyboard may already exist when practice saves the last edit.
        let client = AIClient(settings: Preferences())
        XCTAssertNil(client.editMemory)
        let samples = ["marigolds for mum", "probably marigolds", "love the marigolds"].compactMap(DraftStyle.practice)
        let first = try XCTUnwrap(EditMemory.Pair(source: .practice, language: .en,
                                                   before: "let me check the marigolds", after: "lemme check the marigolds"))
        let final = PracticeFeedback(versions: ["let me ask the florist", "one second"], selected: 0,
                                     rewrite: "lemme ask the florist", language: .en)
        try EditMemory.update(owner: owner) {
            $0.setEnabled(true)
            $0.learnPractice(samples, edits: [first], feedback: final)
        }
        let loaded = try XCTUnwrap(client.editMemory)
        XCTAssertEqual(loaded.pairs.first?.before, "let me ask the florist")
        XCTAssertEqual(loaded.styled("let me check", language: .en, mixed: false), "lemme check")
        let input = client.hostedInput(kind: "reply", language: .en)
        XCTAssertTrue(try XCTUnwrap(input["styleHints"] as? [String]).contains("lowercase starts"))
        let body = try JSONSerialization.data(withJSONObject: input)
        let json = String(decoding: body, as: UTF8.self)
        for word in ["marigolds", "florist", "lemme"] { XCTAssertFalse(json.contains(word)) }
        try EditMemory.update(owner: owner) { $0.remove(first.id) }
        XCTAssertEqual(client.editMemory?.styled("let me check", language: .en, mixed: false), "let me check")
        try EditMemory.update(owner: owner) { $0.setEnabled(false) }
        XCTAssertNil(client.editMemory)
        XCTAssertNil(client.hostedInput(kind: "reply", language: .en)["styleHints"])
    }

    func testProtectedBubbleprintMigrationIsolationAndErasure() throws {
        let session = fixture(consent:true)
        try session.save()
        defer {
            try? Vault.eraseAccountData(host:session.host,id:session.account.accountID)
            try? session.remove()
        }
        let owner = try Vault.captureContext()
        var style = TypingStyle()
        style.setEnabled(true)
        var legacy = VoicePortrait()
        legacy.moves = [.init(topic:"soft",pattern:"You soften questions",evidence:"just wondering")]
        style.portrait = legacy
        let key = "counters-v1", service = "NextBubble Typing Style"
        XCTAssertTrue(try Vault.insertRevisioned(style,account:key,service:service))
        let migrated = try TypingStyle.load()
        XCTAssertEqual(migrated.portrait?.history?.count,1)
        XCTAssertEqual(migrated.portrait?.enabled,false)
        XCTAssertNil(try Vault.load(TypingStyle.self,account:key,service:service))
        try session.remove()
        XCTAssertThrowsError(try TypingStyle.update(owner:owner) { $0 = style })
        try session.save()
        XCTAssertEqual(try TypingStyle.load(),migrated)
        try Vault.eraseAccountData(host:session.host,id:session.account.accountID)
        XCTAssertEqual(try TypingStyle.load(),TypingStyle())
    }

    func testMixedTypingHintIsScopedToMixedRepliesAndPolish() throws {
        let session = fixture(consent: true)
        try session.save()
        defer {
            try? Vault.eraseAccountData(host: session.host, id: session.account.accountID)
            try? session.remove()
        }
        let samples = ["kifak habibi", "yalla bukra", "see you later"].compactMap { DraftStyle($0) }
        try TypingStyle.update(owner: Vault.captureContext()) { style in
            style.setEnabled(true)
            for sample in samples { style.record(sample) }
        }
        let client = AIClient(settings: Preferences())
        XCTAssertTrue(client.typingCues.contains(.arabizi))
        for mixed in [false, true] {
            var polish = client.hostedInput(kind: "translation", language: .es, includeVoice: false)
            client.addStyle(to: &polish, language: .es, mixed: mixed)
            for payload in [polish, client.hostedInput(kind: "reply", language: .es, mixed: mixed),
                            client.hostedInput(kind: "guidance", language: .es, mixed: mixed)] {
                let hints = try XCTUnwrap(payload["styleHints"] as? [String])
                XCTAssertTrue(hints.contains(WritingCue.lowercase.rawValue))
                XCTAssertEqual(hints.contains(WritingCue.arabizi.rawValue), mixed)
            }
        }
    }

    func testReactionLearningSendsOnlyAnOptedInHintForRepliesAndPolish() throws {
        let session = fixture(consent: true)
        try session.save()
        defer {
            try? Vault.eraseAccountData(host: session.host, id: session.account.accountID)
            try? session.remove()
        }
        let owner = try Vault.captureContext()
        try EditMemory.update(owner: owner) { memory in
            memory.setEnabled(true)
            for line in ["fictional marigolds", "fictional daisies"] {
                memory.learn(.init(source: .reply, language: .en, before: line + " 😅", after: line)!)
            }
        }
        let client = AIClient(settings: Preferences())
        let reply = client.hostedInput(kind: "reply", language: .en)
        var polish = client.hostedInput(kind: "translation", language: .en, includeVoice: false)
        client.addStyle(to: &polish, language: .en)
        for payload in [reply, polish] {
            XCTAssertEqual(payload["styleHints"] as? [String], ["rarely use emoji"])
            let body = try JSONSerialization.data(withJSONObject: payload)
            XCTAssertFalse(String(decoding: body, as: UTF8.self).contains("fictional"))
        }
        var translation = client.hostedInput(kind: "translation", language: .en)
        client.addStyle(to: &translation)
        XCTAssertNil(translation["styleHints"])
        XCTAssertNil(client.hostedInput(kind: "reply", language: .es)["styleHints"])
        try EditMemory.update(owner: owner) { $0.setEnabled(false) }
        XCTAssertNil(client.hostedInput(kind: "reply", language: .en)["styleHints"])
    }

    func testCachedWordingIsNotReusedAfterRemovingOrChangingExamples() throws {
        let session = fixture(consent:true)
        try session.save()
        defer {
            try? Vault.eraseAccountData(host:session.host, id:session.account.accountID)
            try? session.remove()
        }
        var settings = Preferences()
        settings.myTexts = "sure 7abibi"
        try Vault.save(settings)
        let client = AIClient(settings:settings)
        for kind in ["reply", "guidance", "translation"] {
            try Vault.save(settings)
            let input = client.hostedInput(kind:kind, language:.es)
            XCTAssertNoThrow(try client.approvedRequest(input))
            var changed = settings
            for replacement in ["", "talk later"] {
                changed.myTexts = replacement
                try Vault.save(changed)
                XCTAssertThrowsError(try client.approvedRequest(input)) { error in
                    XCTAssertEqual((error as? TranslateIssue)?.retryable, false)
                }
                let fresh = AIClient(settings:changed)
                XCTAssertNoThrow(try fresh.approvedRequest(fresh.hostedInput(kind:kind, language:.es)))
            }
        }
        let plain = client.hostedInput(kind:"translation",language:.en,includeVoice:false)
        XCTAssertNoThrow(try client.approvedRequest(plain))
    }

    func testForgettingOnePersonsWordingInvalidatesOnlyTheirPendingRequest() throws {
        let session = fixture(consent:true)
        try session.save()
        defer {
            try? Vault.eraseAccountData(host:session.host, id:session.account.accountID)
            try? session.remove()
        }
        let store = SavedChatStore.keychain
        let example = SavedChat.Wording(id:UUID(), text:"on my way 7abibi")
        func selectedChat() throws -> AIClient {
            var chat = SavedChat(name:"Same name")
            chat.remember(example)
            try store.save(chat)
            var client = AIClient(settings:Preferences())
            client.approvedChat = chat
            return client
        }
        let first = try selectedChat(), second = try selectedChat()
        let input = first.hostedInput(kind:"guidance", language:.en)
        XCTAssertNoThrow(try first.approvedRequest(input))
        let chat = try XCTUnwrap(first.approvedChat)
        let updated = try store.forget(example.id, in:chat.id)
        XCTAssertThrowsError(try first.approvedRequest(input))
        XCTAssertNoThrow(try second.approvedRequest(second.hostedInput(kind:"guidance", language:.en)))
        var fresh = first
        fresh.approvedChat = updated
        var history = fresh.hostedInput(kind:"reply", language:.en)
        history["history"] = [["speaker":"them", "text":"Still coming?"]]
        XCTAssertEqual(history["personal"] as? [String], [])
        XCTAssertNoThrow(try fresh.approvedRequest(history))
        _ = try store.append(id:chat.id, speaker:.them, text:"New plan", language:.en)
        XCTAssertThrowsError(try fresh.approvedRequest(history))
    }

    func testRevocationStopsFurtherRequestsButIgnoresEarlierSessions() throws {
        let old = fixture(consent:true)
        try old.save()
        let stale = try AIClient(settings:Preferences()).approvedRequest(["text":"hello"])
        let current = fixture(consent:true)
        try current.save()
        let request = try AIClient(settings:Preferences()).approvedRequest(["text":"hello"])
        let denied = HTTPURLResponse(url:request.url!,statusCode:401,httpVersion:nil,headerFields:nil)!
        XCTAssertThrowsError(try LiveService.check(denied, Data(), request:stale))
        XCTAssertEqual(LiveSession.current()?.token, current.token)
        XCTAssertThrowsError(try LiveService.check(denied, Data(), request:request))
        XCTAssertThrowsError(try AIClient(settings:Preferences()).approvedRequest(["text":"hello"]))
        let client = AIClient(settings: Preferences())
        XCTAssertThrowsError(try client.makeRequest(system:"ignored",user:"ignored",options:[:]))
    }

    func testEraseOnlyConversationDataInIsolatedHost() throws {
        let session = fixture(consent:true)
        try session.save()
        defer { try? session.remove() }
        var original = Preferences()
        original.setAutomaticReplies(true,pasteboardVersion:123)
        original.automaticScreenshotsSince = Date()
        original.myTexts = "fictional example"
        original.apiKey = "excluded"
        original.mode.name = "old mode"
        try Vault.save(original)
        XCTAssertEqual(try Vault.load().apiKey,"")
        XCTAssertEqual(try Vault.load().mode, .conversation)
        let item = ChatCapture(title:"Example",lines:[.init(speaker:.them,text:"Coffee?")])
        try ChatCaptureInbox.publish(item)
        let chat = try XCTUnwrap(item.conversationToKeep())
        try SavedChatStore.keychain.save(chat)
        try SavedChatStore.keychain.remember(.init(id:UUID(),text:"example"),in:chat.id)
        try LocalMetrics.setEnabled(true)
        try LocalConversationData.erase()
        let settings = try Vault.load()
        XCTAssertTrue(settings.myTexts.isEmpty)
        XCTAssertFalse(settings.suggestsRepliesAutomatically)
        XCTAssertNil(settings.automaticScreenshotsSince)
        XCTAssertNil(try LocalMetrics.load())
        XCTAssertNil(try ChatCaptureInbox.latest())
        XCTAssertTrue(try SavedChatStore.keychain.list().isEmpty)
        XCTAssertEqual(LiveSession.current()?.token,session.token)
        try LocalConversationData.erase()
    }

    func testPendingCheckoutSurvivesChatErasureAndDeletionRetryUntilConfirmed() throws {
        let first = fixture(consent:true), other = fixture()
        defer {
            for user in [first, other] {
                try? Vault.eraseAccountData(host:user.host, id:user.account.accountID)
                try? Vault.eraseCheckout(host:user.host, id:user.account.accountID)
                try? user.remove()
            }
        }
        let service = Vault.checkoutService
        func marker() throws -> String? { try Vault.load(String.self, account:"status", service:service) }
        try first.save()
        try Vault.save("approval", account:"status", service:service)
        let previous = try Vault.captureContext()
        try LocalConversationData.erase(expected:first)
        XCTAssertThrowsError(try previous.withCurrent { try marker() })
        XCTAssertEqual(try marker(), "approval")
        let current = try XCTUnwrap(LiveSession.current())
        let pending = try current.markingDeletionPending(true)
        try Vault.eraseAccountData(host:pending.host, id:pending.account.accountID)
        let dismissed = try pending.markingDeletionPending(false)
        XCTAssertEqual(try marker(), "approval")
        try dismissed.remove()
        XCTAssertNil(try marker())
        try other.save()
        XCTAssertNil(try marker())
        try Vault.save("verifying", account:"status", service:service)
        try dismissed.save()
        XCTAssertEqual(try marker(), "approval")
        // A delayed confirmation must always erase the original owner.
        try other.save()
        try Vault.eraseCheckout(host:first.host, id:first.account.accountID)
        XCTAssertEqual(try marker(), "verifying")
        try dismissed.save()
        XCTAssertNil(try marker())
    }

    func testSignedOutDataAndAccountMemoryDoNotMix() throws {
        let first = fixture(consent:true)
        let second = fixture(consent:true)
        let store = SavedChatStore.keychain
        try first.save()
        defer {
            try? Vault.eraseAccountData(host: first.host, id: first.account.accountID)
            try? Vault.eraseAccountData(host: second.host, id: second.account.accountID)
            try? Vault.eraseOfflineData()
            try? first.remove()
            try? second.remove()
        }
        try Vault.eraseOfflineData()
        var preferences = Preferences()
        preferences.myTexts = "first user's example"
        preferences.setAutomaticReplies(true, pasteboardVersion:123)
        try Vault.save(preferences)
        let capture = ChatCapture(title:"First",lines:[.init(speaker:.them,text:"Coffee?")])
        try ChatCaptureInbox.publish(capture)
        let chat = try XCTUnwrap(capture.conversationToKeep())
        try store.save(chat)
        try store.remember(.init(id:UUID(), text:"first wording"),in:chat.id)
        try LocalMetrics.setEnabled(true)
        try first.remove()
        XCTAssertTrue(try store.list().isEmpty)
        XCTAssertNil(try ChatCaptureInbox.latest())
        XCTAssertNil(try LocalMetrics.load())
        XCTAssertTrue(try Vault.load().myTexts.isEmpty)
        var guest = Preferences()
        guest.myTexts = "guest example"
        try Vault.save(guest)
        try second.save()
        XCTAssertTrue(try Vault.load().myTexts.isEmpty)
        XCTAssertFalse(try Vault.load().suggestsRepliesAutomatically)
        XCTAssertNil(try ChatCaptureInbox.latest())
        XCTAssertNil(try LocalMetrics.load())
        XCTAssertTrue(try store.list().isEmpty)
        XCTAssertThrowsError(try store.append(id:chat.id,speaker:.me,text:"wrong chat",language:.en))
        let other = SavedChat(name:"Second")
        try store.save(other)
        XCTAssertThrowsError(try LocalConversationData.erase(expected:first))
        XCTAssertEqual(try store.list(), [other])
        try second.remove()
        XCTAssertEqual(try Vault.load().myTexts,"guest example")
        let signedBackIn = LiveSession(token:UUID().uuidString, account:first.account, host:first.host)
        try signedBackIn.save()
        defer { try? signedBackIn.remove() }
        XCTAssertNil(LiveSession.approvedToken)
        XCTAssertNotNil(try LocalMetrics.load())
        XCTAssertEqual(try Vault.load().myTexts, "first user's example")
        XCTAssertEqual(try ChatCaptureInbox.latest(),capture)
        XCTAssertEqual(try store.list().first?.wording?.first?.text,"first wording")
        try Vault.eraseAccountData(host:second.host,id:second.account.accountID)
        XCTAssertNotNil(try store.load(id:chat.id))
        try second.save()
        XCTAssertTrue(try store.list().isEmpty)
    }

    func testStaleChatEditsCannotTouchMatchingIDsInAnotherProfile() throws {
        let first = fixture(consent:true), second = fixture(consent:true)
        let store = SavedChatStore.keychain
        let chat = SavedChat(name:"Morgan")
        let example = SavedChat.Wording(id:UUID(),text:"on my way")
        defer {
            try? Vault.eraseAccountData(host:first.host,id:first.account.accountID)
            try? Vault.eraseAccountData(host:second.host,id:second.account.accountID)
            try? first.remove()
            try? second.remove()
        }
        try first.save()
        let editor = try Vault.captureContext()
        try editor.withCurrent {
            XCTAssertTrue(try store.save(chat))
            try store.remember(example,in:chat.id)
        }
        let other = SavedChat(id:chat.id,name:"Rowan")
        try second.save()
        XCTAssertTrue(try store.save(other))
        let original = try store.remember(example,in:other.id)
        XCTAssertThrowsError(try editor.withCurrent { try store.load(id:chat.id) })
        XCTAssertThrowsError(try editor.withCurrent {
            try store.append(id:chat.id,speaker:.me,text:"leaving in five",language:.en)
        })
        XCTAssertThrowsError(try editor.withCurrent {
            try store.remember(.init(id:UUID(),text:"omw"),in:chat.id)
        })
        XCTAssertThrowsError(try editor.withCurrent { try store.forget(example.id,in:chat.id) })
        XCTAssertThrowsError(try editor.withCurrent { try store.remove(id:chat.id) })
        XCTAssertEqual(try store.list(),[original])
        try first.save()
        XCTAssertThrowsError(try editor.withCurrent { try store.remove(id:chat.id) })
        XCTAssertEqual(try store.list().first?.wording,[example])
    }

    func testVisibleProfileExpiresWithoutAnotherRequest() async throws {
        let session = fixture(consent:true,lifespan:2)
        try session.save()
        defer { try? session.remove() }
        let owner = try Vault.captureContext()
        XCTAssertTrue(owner.hasLogin)
        let changed = expectation(description:"A foreground session expired")
        let watcher = Task {
            try await owner.waitForChange()
            changed.fulfill()
        }
        defer { watcher.cancel() }
        await fulfillment(of:[changed],timeout:6)
        XCTAssertFalse(try Vault.captureContext().hasLogin)
        XCTAssertThrowsError(try owner.withCurrent { try SavedChatStore.keychain.list() })
    }

    func testFirstGrantRequiresAnExplicitChoiceAndIgnoresGuestClipboardConsent() throws {
        let user = fixture()
        try? LiveSession.current()?.remove()
        var guest = Preferences()
        guest.myTexts = "offline voice"
        guest.setAutomaticReplies(true, pasteboardVersion: 1)
        try Vault.save(guest)
        try user.save()
        defer {
            try? Vault.eraseAccountData(host:user.host, id:user.account.accountID)
            try? user.remove()
            try? Vault.eraseOfflineData()
        }
        XCTAssertThrowsError(try user.settingConsent(true,pasteboardVersion:3))
        XCTAssertNil(LiveSession.approvedToken)
        _ = try user.settingConsent(true,pasteboardVersion:3,automatic:false)
        XCTAssertEqual(try Vault.load().automaticReplies, false)
        XCTAssertEqual(try Vault.load().myTexts, "")
        XCTAssertNil(try Vault.load().clipboardOptInChangeCount)
    }

    func testOldSettingsCannotChangeSharingForANewProfileOrGrant() throws {
        let first = fixture(consent:true)
        let second = fixture(consent:true)
        try first.save()
        defer {
            try? Vault.eraseAccountData(host:first.host,id:first.account.accountID)
            try? Vault.eraseAccountData(host:second.host,id:second.account.accountID)
            try? second.remove()
        }
        let settings = try Vault.captureContext()
        _ = try settings.updateSuggestions { $0.setAutomaticReplies(true,pasteboardVersion:7) }
        XCTAssertEqual(try Vault.load().clipboardOptInChangeCount,7)
        _ = try first.settingConsent(false,pasteboardVersion:8)
        XCTAssertThrowsError(try settings.updateSuggestions { $0.automaticSelections = true })
        XCTAssertNotEqual(try Vault.load().automaticSelections,true)
        let setup = try Vault.captureContext()
        try second.save()
        XCTAssertThrowsError(try setup.updateSuggestions { $0.setAutomaticReplies(true,pasteboardVersion:9) })
        XCTAssertThrowsError(try settings.updateSuggestions { $0.automaticScreenshotsSince = Date() })
        XCTAssertNil(try Vault.load().automaticScreenshotsSince)
        XCTAssertFalse(try Vault.load().suggestsRepliesAutomatically)
    }

    func testFirstShareStaysOfflineAfterSignInAndConsent() throws {
        let user = fixture()
        try LiveSession.current()?.remove()
        try Vault.eraseOfflineData()
        defer {
            try? Vault.eraseAccountData(host: user.host, id: user.account.accountID)
            try? user.remove()
            try? Vault.eraseOfflineData()
        }
        let offline = try Vault.captureContext()
        KeyboardSetupCheck.recordKeyboardAvailable()
        XCTAssertEqual(CaptureReadiness.check(offline), .signedOut)
        let sample = ChatCapture(title: "Private contact", lines: [
            .init(speaker: .me, text: "I finish at five"),
            .init(speaker: .them, text: "Coffee at six?")
        ], clearSharedScreen: true)
        let approved = try sample.forShare(excluding: [], allowAutomatic: false)
        XCTAssertFalse(approved.canSuggestAutomatically)
        try offline.withCurrent { try ChatCaptureInbox.publish(approved) }

        try user.save()
        XCTAssertEqual(CaptureReadiness.check(try Vault.captureContext()), .needsConnection)
        XCTAssertNil(try ChatCaptureInbox.latest())
        XCTAssertThrowsError(try offline.withCurrent { try ChatCaptureInbox.publish(approved) })
        let signedIn = try user.settingConsent(true, pasteboardVersion: 3, automatic: true)
        XCTAssertEqual(CaptureReadiness.check(try Vault.captureContext()), .ready)
        XCTAssertNil(try ChatCaptureInbox.latest())
        try signedIn.remove()
        XCTAssertEqual(try ChatCaptureInbox.latest(), approved)
        XCTAssertTrue(try ChatCaptureInbox.consume(approved))
    }

    func testCaptureHandoffRejectsAccountSwitchConsentChangeAndErasure() throws {
        let first = fixture(consent:true)
        let second = fixture()
        let item = ChatCapture(title:"Example",lines:[.init(speaker:.them,text:"Coffee?")])
        try first.save()
        defer {
            try? Vault.eraseAccountData(host:first.host,id:first.account.accountID)
            try? Vault.eraseAccountData(host:second.host,id:second.account.accountID)
            try? first.remove()
            try? second.remove()
        }
        let started = try Vault.captureContext()
        try started.withCurrent { try ChatCaptureInbox.publish(item) }
        XCTAssertEqual(try ChatCaptureInbox.latest(),item)
        let paused = try first.settingConsent(false,pasteboardVersion:0)
        XCTAssertThrowsError(try started.withCurrent { try ChatCaptureInbox.latest() })
        XCTAssertThrowsError(try first.update())
        XCTAssertNil(LiveSession.approvedToken)
        XCTAssertThrowsError(try first.settingConsent(true,pasteboardVersion:0,automatic:false))
        _ = try paused.settingConsent(true,pasteboardVersion:0,automatic:false)
        XCTAssertThrowsError(try started.withCurrent { try ChatCaptureInbox.latest() })
        XCTAssertNotNil(try ChatCaptureInbox.latest())
        let beforeErase = try Vault.captureContext()
        try LocalConversationData.erase()
        XCTAssertThrowsError(try beforeErase.withCurrent { try ChatCaptureInbox.publish(item) })
        let beforeSwitch = try Vault.captureContext()
        XCTAssertThrowsError(try beforeSwitch.withCurrent {
            try second.save()
            try ChatCaptureInbox.publish(item)
        })
        XCTAssertThrowsError(try beforeSwitch.withCurrent { try ChatCaptureInbox.publish(item) })
        XCTAssertNil(try ChatCaptureInbox.latest())
        try first.save()
        XCTAssertNil(try ChatCaptureInbox.latest())
    }

    func testAutomaticSuggestionsStartAfterEachGrantAndNeverCarryAcrossLogins() throws {
        let first = fixture()
        try first.save()
        defer {
            try? Vault.eraseAccountData(host:first.host,id:first.account.accountID)
            try? first.remove()
        }
        var original = Preferences()
        original.setAutomaticReplies(true,pasteboardVersion:1)
        original.automaticScreenshotsSince = .distantPast
        try Vault.save(original)
        let now = Date()
        let enabled = try first.settingConsent(true,pasteboardVersion:4,now:now)
        XCTAssertEqual(try Vault.load().clipboardOptInChangeCount,4)
        XCTAssertEqual(try Vault.load().automaticScreenshotsSince,now)
        XCTAssertEqual(LiveSession.approvedToken?.token,enabled.token)
        try enabled.remove()
        let returning = LiveSession(token:UUID().uuidString,account:first.account,host:first.host)
        try returning.save()
        defer { try? returning.remove() }
        XCTAssertNil(LiveSession.approvedToken)
        XCTAssertThrowsError(try enabled.settingConsent(true,pasteboardVersion:7))
        let later = now.addingTimeInterval(60)
        let resumed = try returning.settingConsent(true,pasteboardVersion:10,now:later)
        XCTAssertEqual(try Vault.load().clipboardOptInChangeCount,10)
        XCTAssertEqual(try Vault.load().automaticScreenshotsSince,later)
        try Vault.save("damaged",account:"configuration")
        _ = try resumed.settingConsent(false,pasteboardVersion:0)
        XCTAssertNil(LiveSession.approvedToken)
    }

    func testOldSessionCannotRefreshOrDeleteNewLogin() throws {
        let first = fixture(consent:true)
        let second = fixture()
        try first.save()
        try second.save()
        defer { try? second.remove() }
        XCTAssertThrowsError(try first.update())
        try first.remove()
        XCTAssertEqual(LiveSession.current()?.token, second.token)
        XCTAssertNil(LiveSession.approvedToken)
        try second.remove()
        XCTAssertThrowsError(try second.update())
        XCTAssertNil(LiveSession.current())
    }

    func testEraseDoesNotRequireDecodingCorruptRecords() throws {
        let session = fixture(consent:true)
        try session.save()
        defer { try? session.remove() }
        try Vault.save("damaged",account:"configuration")
        try Vault.save("damaged",account:"latest-chat-screen-v1",service:"Smart Translate Captures")
        try Vault.save("damaged",account:"aggregate-v1",service:"NextBubble Local Diagnostics")
        try Vault.save("damaged",account:UUID().uuidString,service:"Smart Translate Saved Chats")
        XCTAssertThrowsError(try Vault.load())
        XCTAssertThrowsError(try ChatCaptureInbox.latest())
        try LocalConversationData.erase()
        XCTAssertTrue(try Vault.load().myTexts.isEmpty)
        XCTAssertFalse(try Vault.load().suggestsRepliesAutomatically)
        XCTAssertNil(try LocalMetrics.load())
        XCTAssertNil(try ChatCaptureInbox.latest())
        XCTAssertTrue(try SavedChatStore.keychain.list().isEmpty)
        XCTAssertNil(LiveSession.approvedToken)
        XCTAssertEqual(LiveSession.current()?.token,session.token)
    }

    func testOlderUnassignedRecordsStayQuarantinedAndCanBeErased() throws {
        let group = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey:"TranslateAccessGroup") as? String)
        XCTAssertTrue(group.contains("hosted-keyboard-tests"))
        try Vault.eraseUnassignedData()
        try Vault.eraseOfflineData()
        let session = fixture()
        defer {
            try? Vault.eraseAccountData(host:session.host, id:session.account.accountID)
            try? session.remove()
            try? Vault.eraseUnassignedData()
        }
        // The personal TestFlight build uses the same group and unscoped service.
        // Write the old payload directly so hosted decoding cannot sanitize the fixture.
        let personal: [String:Any] = [
            "apiKey":"fixture-personal-secret", "myTexts":"fixture-personal-example",
            "aboutMe":"fixture-personal-bio", "automaticReplies":true,
            "automaticSelections":true, "previewDrafts":true, "automaticTranslation":true,
            "clipboardOptInChangeCount":1, "automaticScreenshotsSince":Date().timeIntervalSinceReferenceDate
        ]
        let old: [String:Any] = [
            kSecClass as String:kSecClassGenericPassword, kSecAttrAccessGroup as String:group,
            kSecAttrService as String:"Smart Translate", kSecAttrAccount as String:"configuration",
            kSecValueData as String:try JSONSerialization.data(withJSONObject:personal)
        ]
        XCTAssertEqual(SecItemAdd(old as CFDictionary,nil), errSecSuccess)
        func assertIsolated() throws {
            XCTAssertTrue(try Vault.hasUnassignedData())
            XCTAssertNil(LiveSession.approvedToken)
            let settings = try Vault.load()
            XCTAssertTrue(settings.apiKey.isEmpty && settings.myTexts.isEmpty && settings.aboutMe.isEmpty)
            XCTAssertFalse(settings.suggestsRepliesAutomatically)
            XCTAssertNotEqual(settings.automaticSelections, true)
            XCTAssertNotEqual(settings.previewDrafts, true)
            XCTAssertNotEqual(settings.automaticTranslation, true)
            XCTAssertNil(settings.automaticScreenshotsSince)
            XCTAssertNil(settings.clipboardOptInChangeCount)
            XCTAssertThrowsError(try AIClient(settings:settings).approvedRequest(["kind":"reply"]))
        }
        try assertIsolated()
        try session.save()
        try assertIsolated()
        _ = try session.settingConsent(true, pasteboardVersion:7, automatic:false)
        let client = AIClient(settings:try Vault.load())
        let request = try client.approvedRequest(client.hostedInput(kind:"reply", language:.en))
        XCTAssertEqual(request.value(forHTTPHeaderField:"Authorization"), "Bearer " + session.token)
        let body = try XCTUnwrap(request.httpBody)
        XCTAssertFalse(String(decoding:body, as:UTF8.self).contains("fixture-personal-"))
        XCTAssertTrue(try Vault.hasUnassignedData())
        var current = try Vault.load()
        current.myTexts = "new hosted example"
        try Vault.save(current)
        try Vault.eraseUnassignedData()
        XCTAssertFalse(try Vault.hasUnassignedData())
        XCTAssertEqual(try Vault.load().myTexts,current.myTexts)
        XCTAssertEqual(LiveSession.approvedToken?.token,session.token)
        try session.remove()
        XCTAssertTrue(try Vault.load().myTexts.isEmpty)
    }

    func testNetworkLoginLimitIsSeparateFromResponseAndAccountLimits() throws {
        for path in ["sign-in", "challenge", "assist", "account", "subscription"] {
            let request = try LiveService.request(path)
            let response = HTTPURLResponse(url: try XCTUnwrap(request.url), statusCode: 429,
                                           httpVersion: nil, headerFields: nil)!
            let signIn = path == "sign-in" || path == "challenge"
            XCTAssertThrowsError(try LiveService.check(response, Data(#"{"error":"slow_down"}"#.utf8), request: request)) { error in
                XCTAssertEqual(error.localizedDescription.contains("this network"), signIn)
                XCTAssertEqual(error.localizedDescription.contains("in a minute"), signIn)
                XCTAssertFalse(error.localizedDescription.contains("Daily limit"))
            }
        }
    }

    func testUnreadableOutgoingTextAsksForANewCopy() throws {
        let request = try LiveService.request("assist")
        let response = HTTPURLResponse(url:try XCTUnwrap(request.url),statusCode:400,
                                       httpVersion:nil,headerFields:nil)!
        let payload = Data(#"{"error":"invalid_json"}"#.utf8)
        XCTAssertThrowsError(try LiveService.check(response,payload,request:request)) { error in
            XCTAssertEqual((error as? TranslateIssue)?.retryable,false)
            XCTAssertTrue(error.localizedDescription.contains("Copy it again"))
        }
    }

    func testPerToolAllowanceErrorsStayLocalAndIndependent() throws {
        let session = fixture(consent:true)
        try session.save()
        defer { try? session.remove() }
        let client = AIClient(settings:Preferences())
        let labels = [("translation","language previews","Language preview"),
                      ("reply","reply requests","Reply request"),
                      ("guidance","Think it through","Think it through request")]
        let baseline = try client.approvedRequest([:])
        let requests = try labels.map { try client.approvedRequest(["kind":$0.0]) }
        for (request, (kind, label, pending)) in zip(requests, labels) {
            XCTAssertEqual(Set((request.allHTTPHeaderFields ?? [:]).keys),
                           Set((baseline.allHTTPHeaderFields ?? [:]).keys))
            XCTAssertEqual(try JSONDecoder().decode([String:String].self, from:XCTUnwrap(request.httpBody)),
                           ["kind":kind])
            let response = try XCTUnwrap(HTTPURLResponse(url:XCTUnwrap(request.url), statusCode:429,
                                                          httpVersion:nil, headerFields:nil))
            XCTAssertThrowsError(try LiveService.check(response, Data(#"{"error":"daily_limit"}"#.utf8), request:request)) {
                XCTAssertTrue($0.localizedDescription.contains(label))
                XCTAssertEqual(($0 as? TranslateIssue)?.retryable, false)
            }
            XCTAssertThrowsError(try LiveService.check(response, Data(#"{"error":"allowance_pending"}"#.utf8), request:request)) {
                XCTAssertTrue($0.localizedDescription.contains(pending))
                XCTAssertEqual(($0 as? TranslateIssue)?.retryable, true)
            }
        }
    }

    func testOnlyFreshDailyBoundariesProduceALocalResetTime() throws {
        let url = URL(string:"https://synthetic.invalid/v1/assist")!
        let response = HTTPURLResponse(url:url,statusCode:429,httpVersion:nil,headerFields:nil)!
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        func issue(_ reset: Any, code: String = "daily_limit") throws -> TranslateIssue {
            let body = try JSONSerialization.data(withJSONObject:["error":code,"reset":reset])
            do { try LiveService.check(response,body) }
            catch let failure as TranslateIssue { return failure }
            XCTFail("The service denied this request")
            return TranslateIssue("unexpected success")
        }
        let date = Date().addingTimeInterval(3600)
        let raw = formatter.string(from: date)
        let time = date.formatted(date: .omitted, time: .shortened)
        let spent = try issue(raw)
        XCTAssertEqual(spent.compactMessage, "Daily limit · Resets at \(time)")
        XCTAssertTrue(spent.message.contains("Resets at \(time)"))
        XCTAssertFalse(spent.retryable)
        let pending = try issue(raw, code: "allowance_pending")
        XCTAssertTrue(pending.retryable)
        XCTAssertNil(pending.compactMessage)
        for invalid in [NSNull(), 1234, "later", formatter.string(from: Date().addingTimeInterval(-60)),
                        formatter.string(from: Date().addingTimeInterval(90000))] as [Any] {
            let fallback = try issue(invalid)
            XCTAssertTrue(fallback.message.contains("Open NextBubble"))
            XCTAssertNil(fallback.compactMessage)
            XCTAssertFalse(fallback.retryable)
        }
    }

    func testDailyLimitUsesConsumerWording() throws {
        let response = HTTPURLResponse(url:URL(string:"https://synthetic.invalid")!,statusCode:429,
                                      httpVersion:nil,headerFields:nil)!
        XCTAssertThrowsError(try LiveService.check(response, Data(#"{"error":"allowance_pending"}"#.utf8))) { error in
            XCTAssertTrue(error.localizedDescription.contains("in progress"))
            XCTAssertEqual((error as? TranslateIssue)?.retryable,true)
        }
        XCTAssertThrowsError(try LiveService.check(response, Data(#"{"error":"daily_limit"}"#.utf8))) { error in
            XCTAssertEqual((error as? TranslateIssue)?.retryable,false)
            XCTAssertTrue(error.localizedDescription.contains("Daily limit"))
            XCTAssertFalse(error.localizedDescription.contains("API"))
        }
    }
}
