import XCTest
@testable import KeyboardHost

final class ServiceContractTests: XCTestCase {
    struct Challenge: Decodable { let nonce: String }
    struct Login: Decodable { let account: LiveAccount; let token: String }

    @MainActor func testIdentityInterruptionAllowsOneReplyRetryButRejectionEndsAccess() async throws {
        for code in ["synthetic-overdue", "synthetic-rejected"] {
            let challenge: Challenge = try await LiveService.call("challenge")
            let login: Login = try await LiveService.call("sign-in", data:["nonce":challenge.nonce, "code":code])
            let current = LiveSession(token:login.token, account:login.account, host:LiveService.host, consent:true)
            try current.save()
            let approval = try XCTUnwrap(LiveSession.approvedToken)
            let chat = Conversation()
            defer {
                chat.reset()
                try? Vault.eraseAccountData(host:current.host, id:login.account.accountID)
                try? current.remove()
            }
            func settle() async throws {
                for _ in 0..<120 {
                    if !chat.isBusy { return }
                    try await Task.sleep(for:.milliseconds(25))
                }
                throw TranslateIssue("Expected the identity check and reply request to finish")
            }
            chat.reply(to:"Can you cover the early shift?", with:Preferences(preferredLanguages:["en"]))
            try await settle()
            XCTAssertNil(chat.coaching)
            if code == "synthetic-rejected" {
                XCTAssertEqual(chat.coachError,LiveService.signIn)
                XCTAssertFalse(chat.canRetry)
                XCTAssertNil(LiveSession.current())
                continue
            }
            XCTAssertEqual(LiveSession.approvedToken,approval)
            XCTAssertTrue(chat.canRetry)
            chat.retryApprovedContext()
            try await settle()
            XCTAssertEqual(chat.coaching?.replies.first?.reply,"Let me check")
            XCTAssertEqual(LiveSession.approvedToken,approval)
            // HTTP delivery can finish just before the database settles the reservation.
            var account: LiveAccount = try await LiveService.call("account", method:"GET", token:login.token)
            for _ in 0..<20 {
                if account.held?.reply == 0 { break }
                try await Task.sleep(for:.milliseconds(50))
                account = try await LiveService.call("account", method:"GET", token:login.token)
            }
            XCTAssertEqual(account.remaining.reply,login.account.remaining.reply-1)
            XCTAssertEqual(account.held?.reply,0)
        }
    }

    @MainActor func testRemoteLogoutClearsVisibleTranslationAndRestoresAllowance() async throws {
        func signIn(_ code:String) async throws -> Login {
            let challenge: Challenge = try await LiveService.call("challenge")
            return try await LiveService.call("sign-in",data:["nonce":challenge.nonce,"code":code])
        }
        let login = try await signIn("synthetic-stream")
        let current = LiveSession(token:login.token,account:login.account,host:LiveService.host,consent:true)
        try current.save()
        let meaning = Conversation()
        defer {
            meaning.reset()
            try? Vault.eraseAccountData(host:current.host,id:login.account.accountID)
            try? current.remove()
        }
        var settings = Preferences()
        settings.primary = .en
        meaning.translateOnly("¿Un café mañana?",origin:.incoming,with:settings,direction:Direction(from:.es,to:.en))
        for _ in 0..<120 {
            if !meaning.translation.isEmpty || !meaning.isBusy { break }
            try await Task.sleep(for:.milliseconds(25))
        }
        XCTAssertEqual(meaning.translation,"Coffee")
        XCTAssertTrue(meaning.isBusy)
        // Keep the Keychain untouched. The service must interrupt the old
        // stream even when the keyboard cannot observe the remote logout.
        let result: [String:Bool] = try await LiveService.call("logout",token:login.token)
        XCTAssertEqual(result["ok"],true)
        let fresh = try await signIn("synthetic-resume")
        XCTAssertEqual(fresh.account.accountID,login.account.accountID)
        for _ in 0..<120 {
            if !meaning.isBusy { break }
            try await Task.sleep(for:.milliseconds(25))
        }
        XCTAssertFalse(meaning.isBusy)
        XCTAssertTrue(meaning.translation.isEmpty)
        XCTAssertNotNil(meaning.error)
        let account: LiveAccount = try await LiveService.call("account",method:"GET",token:fresh.token)
        XCTAssertEqual(account.remaining.translation,login.account.remaining.translation)
    }

    @MainActor func testDamagedReplyAndInterruptedMeaningRecoverIndependently() async throws {
        let challenge: Challenge = try await LiveService.call("challenge")
        let login: Login = try await LiveService.call("sign-in",data:["nonce":challenge.nonce,"code":"synthetic-recovery"])
        let current = LiveSession(token:login.token,account:login.account,host:LiveService.host,consent:true)
        try current.save()
        let reply = Conversation(), meaning = Conversation()
        defer {
            reply.reset()
            meaning.reset()
            try? Vault.eraseAccountData(host:current.host,id:login.account.accountID)
            try? current.remove()
        }
        func settled() async throws -> LiveAccount {
            for _ in 0..<120 {
                if !reply.isBusy && !meaning.isBusy {
                    let info: LiveAccount = try await LiveService.call("account",method:"GET",token:login.token)
                    if info.held?.translation == 0 && info.held?.reply == 0 { return info }
                }
                try await Task.sleep(for:.milliseconds(25))
            }
            throw TranslateIssue("Expected both results and allowance settlements")
        }
        let settings = Preferences(preferredLanguages:["en"])
        let question = "¿Te viene bien mañana a las ocho?"
        reply.reply(to:question,with:settings)
        meaning.translateOnly(question,origin:.incoming,with:settings,direction:Direction(from:.es,to:.en))
        for _ in 0..<120 {
            if !reply.isBusy && !meaning.translation.isEmpty { break }
            try await Task.sleep(for:.milliseconds(25))
        }
        XCTAssertNil(reply.coaching)
        XCTAssertEqual(reply.coachError,"No complete result came through. Try again.")
        XCTAssertTrue(reply.canRetry)
        XCTAssertEqual(meaning.translation,"Does tomorrow")
        XCTAssertFalse(meaning.finished)
        reply.retryApprovedContext()
        let partial = try await settled()
        XCTAssertEqual(reply.coaching?.read,"Tomorrow at 8?")
        XCTAssertEqual(reply.coaching?.replies.first?.reply,"Dónde?")
        XCTAssertTrue(meaning.translation.isEmpty)
        XCTAssertNotNil(meaning.error)
        XCTAssertEqual(partial.remaining.reply,login.account.remaining.reply-1)
        XCTAssertEqual(partial.remaining.translation,login.account.remaining.translation)

        meaning.retryIncomingTranslation(try XCTUnwrap(meaning.translationRetryID))
        let recovered = try await settled()
        XCTAssertTrue(meaning.finished)
        XCTAssertEqual(meaning.translation,"Does tomorrow at eight work?")
        XCTAssertEqual(reply.coaching?.replies.first?.reply,"Dónde?")
        XCTAssertEqual(recovered.remaining.reply,partial.remaining.reply)
        XCTAssertEqual(recovered.remaining.translation,partial.remaining.translation-1)
    }

    @MainActor func testLeavingChatReleasesBothPendingUsesForRetry() async throws {
        let challenge: Challenge = try await LiveService.call("challenge")
        let login: Login = try await LiveService.call("sign-in", data:["nonce":challenge.nonce,"code":"synthetic-last-use"])
        let current = LiveSession(token:login.token,account:login.account,host:LiveService.host,consent:true)
        try current.save()
        defer {
            try? Vault.eraseAccountData(host:current.host,id:login.account.accountID)
            try? current.remove()
        }
        var settings = Preferences()
        settings.primary = .en
        var client = AIClient(settings:settings)
        let example = SavedChat.Wording(id:UUID(),text:"sure thing")
        var chat = SavedChat(name:"Example")
        chat.remember(example)
        try SavedChatStore.keychain.save(chat)
        client.approvedChat = chat
        var thread = ChatThread()
        thread.add(.me,"working until five",language:.en)
        let en = Direction(from:.es,to:.en)
        // Leave one use of each kind. Both old requests will wait for cancellation.
        for _ in 0..<2 { _ = try await client.coaching(for:thread,language:.es,latest:"¿Un café?") }
        _ = try await client.translate("¿Un café?",direction:en) { _ in }
        func waitForHolds(_ count:Int) async throws -> LiveAccount {
            for _ in 0..<25 {
                let info: LiveAccount = try await LiveService.call("account",method:"GET",token:login.token)
                if info.held?.translation == count && info.held?.reply == count { return info }
                try await Task.sleep(for:.milliseconds(100))
            }
            throw TranslateIssue("Expected both pending counts to reach \(count)")
        }
        let oldReply = Conversation(), oldMeaning = Conversation()
        defer { oldReply.reset(); oldMeaning.reset() }
        oldReply.reply(to:"¿Sigue en pie?",using:thread,with:settings)
        oldMeaning.translateOnly("¿Sigue en pie?",origin:.incoming,with:settings,direction:en)
        let held = try await waitForHolds(1)
        XCTAssertEqual(held.remaining.reply,0)
        XCTAssertEqual(held.remaining.translation,0)
        let reply = Conversation(), meaning = Conversation()
        func settle() async throws {
            for _ in 0..<100 {
                if !reply.isBusy && !meaning.isBusy { return }
                try await Task.sleep(for:.milliseconds(25))
            }
            throw TranslateIssue("Reply and meaning did not settle")
        }
        thread.add(.them,"¿Un café?",language:.es)
        reply.reply(to:nil,using:thread,with:settings,savedChat:chat)
        meaning.translateOnly("¿Un café?",origin:.incoming,with:settings,direction:en)
        try await settle()
        XCTAssertTrue(reply.coachError?.contains("in progress") == true)
        XCTAssertTrue(meaning.error?.contains("in progress") == true)
        XCTAssertTrue(reply.canRetry)
        let retry = try XCTUnwrap(meaning.translationRetryID)
        oldReply.reset()
        oldMeaning.reset()
        let released = try await waitForHolds(0)
        XCTAssertEqual(released.remaining.reply,1)
        XCTAssertEqual(released.remaining.translation,1)
        reply.retryApprovedContext()
        meaning.retryIncomingTranslation(retry)
        try await settle()
        XCTAssertEqual(reply.coaching?.replies.first?.meaning,"After five?")
        XCTAssertEqual(meaning.translation,"Coffee?")
        let used = try await waitForHolds(0)
        XCTAssertEqual(used.remaining.reply,0)
        XCTAssertEqual(used.remaining.translation,0)
        XCTAssertNil(oldReply.coaching)
        XCTAssertTrue(oldMeaning.translation.isEmpty)
    }

    @MainActor func testRemovingWordingBetweenReplyAndFollowUpDoesNotSpendAnotherUse() async throws {
        let challenge: Challenge = try await LiveService.call("challenge")
        let login: Login = try await LiveService.call("sign-in", data:["nonce":challenge.nonce,"code":"synthetic-wording"])
        let current = LiveSession(token:login.token,account:login.account,host:LiveService.host,consent:true)
        try current.save()
        let conversation = Conversation()
        defer {
            conversation.reset()
            try? Vault.eraseAccountData(host:current.host,id:login.account.accountID)
            try? current.remove()
        }
        let store = SavedChatStore.keychain
        var settings = Preferences(preferredLanguages:["en"])
        settings.myTexts = "let me check"
        try Vault.save(settings)
        var saved = SavedChat(name:"excluded recipient")
        saved.add(.them,"Can you cover the early shift?",language:.en)
        let example = SavedChat.Wording(id:UUID(),text:"ma3 mum")
        saved.remember(example)
        // Simulate older entries created before the label check.
        saved.remember(.init(id:UUID(),text:"API key:"))
        saved.remember(.init(id:UUID(),text:"excluded value"))
        try store.save(saved)
        func settle() async throws {
            for _ in 0..<100 {
                if !conversation.isBusy { return }
                try await Task.sleep(for:.milliseconds(25))
            }
            throw TranslateIssue("Wording check timed out")
        }
        conversation.reply(to:nil,using:saved.thread,with:settings,savedChat:saved)
        try await settle()
        XCTAssertEqual(conversation.coaching?.read,"Original wording")
        let revised = try store.forget(example.id,in:saved.id)
        conversation.requestGuidance()
        try await settle()
        XCTAssertTrue(conversation.retryBlocked)
        XCTAssertEqual(conversation.coachError,"Saved chat changed. Choose it again.")
        conversation.reply(to:nil,using:revised.thread,with:settings,savedChat:revised)
        try await settle()
        XCTAssertEqual(conversation.coaching?.read,"General only")
        settings.myTexts = ""
        try Vault.save(settings)
        conversation.refine("decline")
        try await settle()
        XCTAssertTrue(conversation.retryBlocked)
        XCTAssertEqual(conversation.coachError,"Your examples changed. Choose the messages again.")
        let remaining: LiveAccount = try await LiveService.call("account",method:"GET",token:login.token)
        XCTAssertEqual(remaining.remaining.guidance,login.account.remaining.guidance)
        XCTAssertEqual(remaining.remaining.reply,login.account.remaining.reply - 2)
        conversation.reply(to:nil,using:revised.thread,with:settings,savedChat:revised)
        try await settle()
        XCTAssertEqual(conversation.coaching?.read,"No examples")
        conversation.requestGuidance()
        try await settle()
        XCTAssertEqual(conversation.coaching?.nextMove,"guidance")
    }

    func testReactionHintReachesProviderWithoutEditsAndDisappearsAfterDeletion() async throws {
        let challenge: Challenge = try await LiveService.call("challenge")
        let login: Login = try await LiveService.call("sign-in", data:["nonce":challenge.nonce,"code":"synthetic-reactions"])
        let current = LiveSession(token:login.token,account:login.account,host:LiveService.host,consent:true)
        try current.save()
        defer {
            try? Vault.eraseAccountData(host:current.host,id:login.account.accountID)
            try? current.remove()
        }
        let owner = try Vault.captureContext()
        let client = AIClient(settings: Preferences(preferredLanguages: ["en"]))
        var thread = ChatThread()
        thread.add(.them,"Can we reschedule the studio session?",language:.en)
        let first = try XCTUnwrap(EditMemory.Pair(source:.reply, language:.en,
            before:"check the marigolds 😅", after:"check the marigolds"))
        let second = try XCTUnwrap(EditMemory.Pair(source:.polish, language:.en,
            before:"try the dahlias ❤️", after:"try the dahlias"))
        try EditMemory.update(owner: owner) { memory in
            memory.setEnabled(true)
            memory.learn(first)
        }
        func expect(_ label: String) async throws {
            let result = try await client.coaching(for:thread, language:.en, guidance:false)
            XCTAssertEqual(result.read,label)
        }
        try await expect("No reaction preference")
        try EditMemory.update(owner: owner) { $0.learn(second) }
        try await expect("Fewer emoji")
        try EditMemory.update(owner: owner) { $0.remove(first.id) }
        try await expect("No reaction preference")
    }

    func testLongCorrectionsSurviveStorageAndReachReplyAndGuidanceIntact() async throws {
        let challenge: Challenge = try await LiveService.call("challenge")
        let login: Login = try await LiveService.call("sign-in",data:["nonce":challenge.nonce,"code":"synthetic-long"])
        let current = LiveSession(token:login.token,account:login.account,host:LiveService.host,consent:true)
        try current.save()
        defer {
            try? Vault.eraseAccountData(host:current.host,id:login.account.accountID)
            try? current.remove()
        }
        let store = SavedChatStore.keychain
        let saved = SavedChat(name:"Work")
        try store.save(saved)
        _ = try store.append(id:saved.id,speaker:.me,text:"older context",language:.en)
        let prefix = String(repeating:"👍🏽", count:2_995)
        for ending in ["Monday 5pm", "Friday 5pm", "Friday 7pm"] {
            _ = try store.append(id:saved.id,speaker:.them,text:prefix + ending,language:.en)
        }
        let read = try XCTUnwrap(store.load(id:saved.id))
        let latest = prefix + "Friday 8pm"
        let context = AIClient.ReplyContext(read.thread,language:.en,latest:latest)
        XCTAssertEqual(context.turns.count,4)
        XCTAssertEqual(context.omitted,1)
        XCTAssertEqual(context.turns.reduce(0) { $0 + $1.text.unicodeScalars.count },24_000)
        var client = AIClient(settings:Preferences(preferredLanguages:["en"]))
        client.approvedChat = read
        for guidance in [false,true] {
            let result = try await client.coaching(context,language:.en,thinkFirst:true,guidance:guidance)
            XCTAssertEqual(result.read,"Friday 8pm")
            XCTAssertEqual(result.nextMove,guidance ? "guidance" : "reply")
        }
        XCTAssertEqual(try store.load(id:saved.id)?.thread.turns.last?.text.suffix(10),"Friday 7pm")
    }

    func testExcludedQuestionStaysOutOfHostedReplyAndGuidance() async throws {
        let challenge: Challenge = try await LiveService.call("challenge")
        let login: Login = try await LiveService.call("sign-in",data:["nonce":challenge.nonce,"code":"synthetic-gap"])
        let current = LiveSession(token:login.token,account:login.account,host:LiveService.host,consent:true)
        try current.save()
        defer {
            try? Vault.eraseAccountData(host:current.host,id:login.account.accountID)
            try? current.remove()
        }
        let reviewed = try ChatCapture(title:"Example",lines:[
            .init(speaker:.me,text:"cancel the trip?"),
            .init(speaker:.unknown,text:"private question"),
            .init(speaker:.them,text:"I can bring it")
        ]).reviewedForKeyboard()
        var saved = ChatThread()
        saved.add(.me,"I have the tickets",language:.en)
        let combined = CaptureContinuation.build(archive:saved,capture:reviewed)
        XCTAssertEqual(combined.outcome,.noReliableOverlap)
        let client = AIClient(settings:Preferences(preferredLanguages:["en"]))
        for guidance in [false,true] {
            let result = try await client.coaching(for:combined.thread, language:.en,
                unstitchedScreenTurns:reviewed.thread.turns.count, guidance:guidance)
            XCTAssertEqual(result.nextMove,guidance ? "guidance" : "reply")
        }
        let balance: LiveAccount = try await LiveService.call("account",method:"GET",token:login.token)
        XCTAssertEqual(balance.remaining.reply,login.account.remaining.reply - 1)
        XCTAssertEqual(balance.remaining.guidance,login.account.remaining.guidance - 1)
        XCTAssertEqual(balance.remaining.translation,login.account.remaining.translation)
    }

    func testMixedScreenUsesMeaningsAcrossBubblesAndRefundsAnIncompleteReply() async throws {
        let challenge: Challenge = try await LiveService.call("challenge")
        let login: Login = try await LiveService.call("sign-in", data:["nonce":challenge.nonce,"code":"synthetic-mixed"])
        let current = LiveSession(token:login.token,account:login.account,host:LiveService.host,consent:true)
        try current.save()
        defer {
            try? Vault.eraseAccountData(host:current.host,id:login.account.accountID)
            try? current.remove()
        }
        let screen = ChatCapture(title:"Example",lines:[
            .init(speaker:.me,text:"should we wait?"),
            .init(speaker:.them,text:"ma ra7 2e2dar abel l 8"),
            .init(speaker:.them,text:"dont wait 3layye")
        ])
        let client = AIClient(settings:Preferences(preferredLanguages:["en"]))
        var incomplete = client
        incomplete.replyIntent = "test missing meaning"
        do {
            _ = try await incomplete.coaching(for:screen.thread,language:.en)
            XCTFail("An unexplained mixed-language reply should never be offered")
        } catch { XCTAssertTrue(error.localizedDescription.contains("complete result"),error.localizedDescription) }
        let afterFailure: LiveAccount = try await LiveService.call("account",method:"GET",token:login.token)
        XCTAssertEqual(afterFailure.remaining.reply,login.account.remaining.reply)
        for guidance in [false,true] {
            let result = try await client.coaching(for:screen.thread,language:.en,guidance:guidance)
            XCTAssertEqual(result.replies.count,3)
            XCTAssertEqual(result.replies.map(\.meaning),["OK, we’ll start","Text me when you arrive?","Want us to save a seat?"])
            XCTAssertEqual(result.nextMove,guidance ? "guidance" : "reply")
        }
        let balance: LiveAccount = try await LiveService.call("account",method:"GET",token:login.token)
        XCTAssertEqual(balance.remaining.reply,login.account.remaining.reply - 1)
        XCTAssertEqual(balance.remaining.guidance,login.account.remaining.guidance - 1)
        XCTAssertEqual(balance.remaining.translation,login.account.remaining.translation)
    }

    func testAccountToReplyToDeletion() async throws {
        let challenge: Challenge = try await LiveService.call("challenge")
        let login: Login = try await LiveService.call("sign-in", data:["nonce":challenge.nonce,"code":"synthetic-only"])
        XCTAssertNil(login.account.productID)
        XCTAssertNil(login.account.appAccountToken)
        XCTAssertFalse(login.account.paid)
        XCTAssertEqual(login.account.remaining.reply,3)
        var current = LiveSession(token:login.token,account:login.account,host:LiveService.host)
        try current.save()
        defer {
            try? Vault.eraseAccountData(host:current.host, id:login.account.accountID)
            try? current.remove()
        }
        XCTAssertThrowsError(try AIClient(settings:Preferences()).approvedRequest(["kind":"reply"]))
        current.consent = true
        try current.save()
        var settings = Preferences()
        settings.primary = .en
        var client = AIClient(settings:settings)
        var chat = SavedChat(name:"Example")
        chat.remember(.init(id:UUID(),text:"sure thing"))
        try SavedChatStore.keychain.save(chat)
        client.approvedChat = chat
        var thread = ChatThread()
        thread.add(.me,"working until five",language:.en)
        do {
            _ = try await client.coaching(for:thread,language:.es,latest:"¿Opciones repetidas?")
            XCTFail("Repeated suggestions must not be offered")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("too similar"))
        }
        do {
            _ = try await client.coaching(for:thread,language:.es,latest:"¿Sin significado?")
            XCTFail("Invisible meaning must not be offered")
        } catch { XCTAssertTrue(error.localizedDescription.contains("complete result")) }
        do {
            _ = try await client.translate("vacío",direction:Direction(from:.es,to:.en)) { _ in
                XCTFail("Invisible translations must not be previewed")
            }
            XCTFail("Invisible translations must not count as complete")
        } catch { XCTAssertTrue(error.localizedDescription.contains("complete result")) }
        let afterRepeat: LiveAccount = try await LiveService.call("account",method:"GET",token:login.token)
        XCTAssertEqual(afterRepeat.remaining.reply,3)
        XCTAssertEqual(afterRepeat.remaining.translation,2)
        let message = "¿Un café?"
        let response = try await client.coaching(for:thread,language:.es,latest:message)
        XCTAssertEqual(response.replies.count,3)
        XCTAssertEqual(response.replies.first?.meaning,"After five?")
        var chunks: [String] = []
        let translation = try await client.translate(message,direction:Direction(from:.es,to:.en)) { chunks.append($0) }
        XCTAssertEqual(translation,"Coffee?")
        XCTAssertEqual(chunks,["Cof","Coffee?"])
        chunks.removeAll()
        let multilingual = try await client.translate("mixto",direction:Direction(from:.es,to:.en)) { chunks.append($0) }
        let expected = "\u{200F}أهلا\u{0085}cafe\u{0301}\u{2028}👨‍👧‍👦\u{2029}ma3 mum"
        XCTAssertTrue(multilingual.utf8.elementsEqual(expected.utf8))
        XCTAssertEqual(chunks,[expected])
        let mixed = try await client.coaching(for:thread,language:.en,latest:"ma ra7 2e2dar abel l 8, dont wait 3layye")
        XCTAssertEqual(mixed.read, "They can't make it before 8.")
        XCTAssertEqual(mixed.replies.map(\.meaning), ["Okay, no worries","Thanks","Okay"])
        client.replyIntent = "after work"
        let refined = try await client.coaching(for:thread,language:.es,latest:message)
        XCTAssertEqual(refined.read,"after work")
        let advice = try await client.coaching(for:thread,language:.es,latest:message,guidance:true)
        XCTAssertEqual(advice.nextMove,"guidance")
        do {
            _ = try await client.coaching(for:thread,language:.es,latest:message)
            XCTFail("No allowance remains")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("Daily limit"))
            let time = login.account.reset.formatted(date: .omitted, time: .shortened)
            XCTAssertTrue(error.localizedDescription.contains("Resets at \(time)"))
            XCTAssertEqual((error as? TranslateIssue)?.retryable, false)
        }
        let status: LiveAccount = try await LiveService.call("account",method:"GET",token:login.token)
        XCTAssertEqual(status.remaining.reply,0)
        XCTAssertEqual(status.remaining.guidance,0)
        XCTAssertEqual(status.remaining.translation,0)
        XCTAssertEqual(status.accountID,login.account.accountID)
        // Simulate deletion initiated elsewhere. This device has no opportunity
        // to clear its profile before the original account ceases to exist.
        var old = Preferences()
        old.myTexts = "old wording"
        old.setAutomaticReplies(true, pasteboardVersion: 1)
        try Vault.save(old)
        let result: [String:Bool] = try await LiveService.call("account",method:"DELETE",token:login.token)
        XCTAssertEqual(result["ok"],true)
        do {
            let _: LiveAccount = try await LiveService.call("account",method:"GET",token:login.token)
            XCTFail("Deleted account is still accessible")
        } catch { XCTAssertNil(LiveSession.current()) }
        let fresh: Challenge = try await LiveService.call("challenge")
        let replacement: Login = try await LiveService.call("sign-in", data:["nonce":fresh.nonce,"code":"synthetic-only"])
        XCTAssertNotEqual(login.account.accountID, replacement.account.accountID)
        let next = LiveSession(token:replacement.token,account:replacement.account,host:LiveService.host)
        try next.save()
        defer { try? next.remove() }
        XCTAssertTrue(try Vault.load().myTexts.isEmpty)
        XCTAssertNil(try Vault.load().automaticReplies)
        XCTAssertNil(LiveSession.approvedToken)
    }
}
