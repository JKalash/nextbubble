import Foundation

/// Revision semantics of the shared Keychain, in memory. No real user defaults,
/// device credentials, or provider requests are used in these checks.
private final class FakeMetricsStore: @unchecked Sendable {
    private let lock = NSLock()
    private var item: (LocalMetrics, Data)?
    private var conflict = true

    var store: LocalMetrics.Store {
        LocalMetrics.Store(
            read: { self.lock.withLock { self.item } },
            insert: { value in self.lock.withLock {
                if self.item == nil { self.item = (value, Data()) }
            } },
            replace: { value, revision in self.lock.withLock {
                if self.conflict { self.conflict = false; return false }
                guard self.item?.1 == revision else { return false }
                self.item = (value, Data(UUID().uuidString.utf8))
                return true
            } },
            remove: { self.lock.withLock { self.item = nil } }
        )
    }
}

private final class MetricsHTTP: URLProtocol {
    static var answer: Data = Data()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.answer)
        client?.urlProtocolDidFinishLoading(self)
    }

    static func respond(with coaching: Coaching) throws {
        let payload = String(decoding: try JSONEncoder().encode(coaching), as: UTF8.self)
        answer = try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": payload]]]])
    }
}

@main enum MetricsChecks {
    @MainActor static func main() async throws {
        var count = 0
        func check(_ condition: Bool, _ why: String) {
            precondition(condition, why)
            count += 1
        }
        let store = FakeMetricsStore().store
        func snapshot() throws -> LocalMetrics { try store.read()!.value }
        func wait(_ done: () throws -> Bool) async throws {
            for _ in 0..<200 {
                if try done() { return }
                try await Task.sleep(for: .milliseconds(10))
            }
            throw TranslateIssue("Metrics check timed out")
        }

        check(try store.read() == nil, "off by default")
        check(LocalMetrics.Ticket(.reply, store: store) == nil, "no automatic enrollment")
        check(LocalMetrics.EditTracker(store: store) == nil, "No tracking without metrics consent")
        try store.reset()
        check(try store.read() == nil, "reset cannot opt in")
        try store.setEnabled(true)
        let empty = try snapshot()
        check(empty.requestsPerInsertion == nil && empty.averageReplySeconds == nil, "no division by zero")
        check(empty.estimatedCostPerInsertion(reply: 1, guidance: 2, translation: 3) == nil, "no cost before use")
        let legacy = try JSONDecoder().decode(LocalMetrics.self, from: JSONEncoder().encode(empty))
        check(legacy.automaticTiming == nil, "old records decode without copy timings")
        check(legacy.activeDays == 0 && legacy.smallEdits == 0 && legacy.substantialEdits == 0, "Legacy counts start empty")
        let midnight = Date(timeIntervalSince1970: 86400 * 20000)
        var daily = LocalMetrics.Ticket(.reply, store: store, now: midnight)!
        daily.append(.translation, now: midnight.addingTimeInterval(86399))
        daily.append(.guidance, now: midnight.addingTimeInterval(86400))
        daily.append(.reply, now: midnight)
        daily.append(.translation, now: midnight.addingTimeInterval(86400 * 7))
        daily.append(.insertion)
        check(await daily.saved?.value == true, "Daily metrics completed")
        check(try snapshot().activeDays == 3, "Count request days once, even with late arrivals and gaps")
        check(try snapshot().uneditedInsertions == 1, "An insertion has no observed edit at first")
        let tracker = LocalMetrics.EditTracker(store: store)!
        tracker.settle(before: "ok", after: "", source: .reply)
        tracker.settle(before: "hey", after: "hey", source: .reply)
        tracker.settle(before: "check", after: "check it", source: .practice)
        tracker.settle(before: "ok", after: "ok🤷🏽‍♀️", source: .reply)
        tracker.settle(before: "ok", after: "totally different", source: .reply)
        LocalMetrics.EditTracker(store: store)!.settle(before: "we can meet", after: "I would rather call", source: .translation)
        LocalMetrics.EditTracker(store: store)!.settle(before: "aqui mismo", after: "aquí mismo!", source: .polish)
        try await wait { try snapshot().smallEdits + snapshot().substantialEdits >= 3 }
        let measured = try snapshot()
        check(measured.smallEdits == 2 && measured.substantialEdits == 1, "Count first eligible settled edit once per insertion")
        check(measured.translationCorrections == 1 && measured.polishCorrections == 1, "Count draft corrections separately")
        let buckets = try JSONSerialization.jsonObject(with: JSONEncoder().encode(measured)) as! [String: Any]
        let counts = buckets["activity"] as! [String: Int]
        check(counts == ["days":3,"latestDay":20007,"small":2,"substantial":1,"translations":1,"polishes":1],
              "Only aggregate counts and one UTC day number persist")
        let staleTracker = LocalMetrics.EditTracker(store: store)!
        try store.reset()
        staleTracker.settle(before: "before", after: "after", source: .reply)
        var timing = LocalMetrics.AutomaticTiming()
        for _ in 0..<10 { timing.record(.milliseconds(2000)) }
        for _ in 0..<8 { timing.record(.milliseconds(2001)) }
        timing.record(.seconds(4))
        check(timing.percentile(95) == nil, "require at least twenty automatic results")
        timing.record(.seconds(35))
        check(timing.withinTwoSeconds == 10 && timing.count == 20, "two-second threshold includes equality")
        check(timing.percentile(50) == "≤ 2 s" && timing.percentile(95) == "≤ 4 s", "nearest-rank time bounds")
        check(timing.percentile(100) == "> 30 s", "overflow bucket")
        let histogram = try JSONSerialization.jsonObject(with: JSONEncoder().encode(timing)) as! [String: [Int]]
        check(histogram == ["buckets":timing.buckets], "store counts only")
        var ticket = LocalMetrics.Ticket(.reply, store: store)!
        ticket.append(.ready(.milliseconds(1500), automatic: .seconds(3)))
        ticket.append(.insertion)
        check(await ticket.saved?.value == true, "retry a stale revision")
        check(try snapshot().substantialEdits == 0 && snapshot().activeDays == 1, "Stale edits ignored after reset")
        try store.setEnabled(true)
        check(try snapshot().averageReplySeconds == 1.5, "retoggling on preserves earlier timings")
        check(try snapshot().automaticTiming?.withinTwoSeconds == 0, "observed clipboard time is separate from network time")
        try store.reset()
        check(try snapshot().automaticTiming == nil, "reset also removes timing buckets")
        ticket.append(.edit)
        check(await ticket.saved?.value == false, "stale edits ignored after reset")
        check(try snapshot().edited == 0, "clear counters")
        var late = LocalMetrics.Ticket(.reply, store: store)!
        try store.setEnabled(false)
        try store.setEnabled(true)
        late.append(.ready(.seconds(2)))
        check(await late.saved?.value == false, "new consent cannot authorize an old response")

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MetricsHTTP.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var prefs = Preferences()
        prefs.primary = .en
        prefs.apiKey = "fixture"
        let chat = Conversation(metrics: store) { AIClient(settings: $0, session: session, voice: nil) }
        chat.rehearse(.plans)
        chat.recordInsertion()
        chat.recordEdit()
        chat.reply(to: "", with: prefs)
        var approved = ChatThread()
        approved.add(.them, "Are the doors open?", language: .en)
        // Only nil is a deliberate request to answer the selected history.
        // Never answer a stale question because a new paste had no visible text.
        for invalid in ["   ", "\u{200D}", String(repeating:"👍🏽", count:3_000) + "?"] {
            chat.reply(to:invalid, using:approved, with:prefs)
            check(!chat.isBusy && !chat.canRetry && chat.coachError != nil && chat.replyContext == nil,
                  "Reject an invalid copy before using history or counting an attempt")
            chat.translateOnly(invalid,origin:.incoming,with:prefs)
            try await wait { !chat.isBusy }
            check(chat.translationRetryID == nil && chat.error != nil,
                  "An invalid copy requires new text, never a translation retry")
        }
        check(try snapshot().replyRequests == 0 && snapshot().translationRequests == 0,
              "Rejected text is excluded from pilot measurements")
        let lone = ChatCapture(title: nil, lines: [.init(speaker: .them, text: "¡Sí!")])
        for latest in [nil, "¡Sí!"] as [String?] {
            chat.reply(to: latest, using: lone.thread, with: prefs)
            check(!chat.isBusy && !chat.canRetry && chat.coachError != nil &&
                  chat.replyContext?.turns.count == 1, "An isolated screen or repeated paste asks for the missing question locally")
        }
        var question = ChatThread()
        question.add(.me, "tea?", language: .en)
        chat.reply(to: "yeah", using: question, with: prefs)
        check(chat.thinking && chat.coachError == nil, "A short answer with a question can request replies")
        chat.reset()
        chat.reply(to: "cancel immediately", with: prefs)
        chat.reset()
        try MetricsHTTP.respond(with: KeyboardPracticeSample.plans.coaching)
        chat.reply(to: "Are we on for tomorrow?", with: prefs)
        try await wait { !chat.isBusy }
        check(chat.coaching?.replies.count == 3, "live route stubbed")
        chat.refine("\u{200D}")
        check(!chat.isBusy && chat.replyIntent == nil && chat.coaching?.replies.count == 3,
              "Invisible instructions leave the offered replies alone")
        chat.requestGuidance()
        try await wait { !chat.isBusy }
        chat.recordInsertion()
        chat.recordInsertion()
        chat.reset()
        chat.recordEdit()
        chat.recordEdit()
        try await wait { try snapshot().edited == 1 }
        check(try snapshot().replyRequests == 1, "exclude local practice, cancellation before start and invalid input")
        check(try snapshot().guidanceRequests == 1, "separate guidance")
        check(try snapshot().usableReplies == 1, "only the first result is timed")
        check(try snapshot().inserted == 1 && snapshot().edited == 1, "count first edit once across panel close")

        check(try snapshot().uneditedInsertions == 0, "First observed reply edit removes the insertion from the unchanged count")
        chat.reply(to: "What time?", with: prefs)
        try await wait { !chat.isBusy }
        chat.recordDismissal()
        chat.recordDismissal()
        try await wait { try snapshot().dismissed == 1 }
        let beforeStop = try snapshot().replyRequests
        chat.reply(to: "Stop contacting me", with: prefs)
        check(!chat.isBusy && chat.coaching?.replies.isEmpty == true, "direct boundary stays local")
        check(try snapshot().replyRequests == beforeStop, "local no-reply decisions do not spend a request")
        try MetricsHTTP.respond(with: Coaching(read: "Stop", nextMove: "Do not reply", replies: []))
        chat.reply(to: "I've already asked you to stop contacting me.", with: prefs)
        try await wait { !chat.isBusy }
        check(chat.coaching?.replies.isEmpty == true, "boundary recognized")
        chat.recordInsertion()
        MetricsHTTP.answer = Data("data: {\"choices\":[{\"delta\":{\"content\":\"hello\"},\"finish_reason\":\"stop\"}]}\n\n".utf8)
        chat.translateOnly("hola", origin: .incoming, with: prefs)
        try await wait { try !chat.isBusy && snapshot().translationRequests == 1 && snapshot().replyRequests == 3 }
        let total = try snapshot()
        check(total.replyRequests == 3 && total.usableReplies == 2, "boundary has no suggestion to time")
        check(total.dismissed == 1 && total.inserted == 1 && total.edited == 1, "dismissal is explicit and distinct from insertion")
        check(total.requestsPerInsertion == 5, "all logical operations per insertion")
        check(total.estimatedCostPerInsertion(reply: 3, guidance: 4, translation: 1) == 14, "cost includes all operations")
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(total)) as! [String: Any]
        check(Set(object.keys) == ["generation", "replyRequests", "guidanceRequests", "translationRequests",
                                   "usableReplies", "inserted", "edited", "dismissed", "totalSeconds", "activity"], "aggregate fields only")
        check(object.values.compactMap { $0 as? String }.allSatisfy { UUID(uuidString: $0) != nil }, "no stored free text")
        try store.reset()
        try MetricsHTTP.respond(with: KeyboardPracticeSample.plans.coaching)
        chat.reply(to: "When are you free?", with: prefs)
        try await wait { !chat.isBusy }
        chat.refine("only after five")
        try await wait { !chat.isBusy }
        MetricsHTTP.answer = Data("invalid response".utf8)
        chat.refine("actually decline")
        check(chat.previousRepliesID == nil && chat.coaching == nil, "old replies stay hidden during the update")
        try await wait { !chat.isBusy }
        let failed = chat.previousRepliesID!
        check(chat.canRetry && chat.coaching == nil, "failed revision cannot silently offer the opposite choice")
        chat.restoreReplies(UUID())
        check(chat.previousRepliesID == failed, "ignore a stale restore action")
        chat.restoreReplies(failed)
        check(chat.coaching?.replies.count == 3 && chat.replyIntent == "only after five" && chat.coachError == nil,
              "restore the matching previous intent and replies together")
        chat.recordInsertion()
        try await wait { try snapshot().inserted == 1 && snapshot().replyRequests == 3 }
        check(try snapshot().usableReplies == 2, "restoring a result preserves its ticket without another generation")
        chat.refine("a different direction")
        try await wait { !chat.isBusy }
        let stale = chat.previousRepliesID!
        try MetricsHTTP.respond(with: Coaching(read: "Stop", nextMove: "Do not reply", replies: []))
        chat.retryApprovedContext()
        try await wait { !chat.isBusy }
        chat.restoreReplies(stale)
        check(chat.coaching?.replies.isEmpty == true && chat.previousRepliesID == nil,
              "successful no-reply guidance permanently retires the earlier choices")
        chat.reset()
        chat.restoreReplies(stale)
        check(chat.coaching == nil && chat.replyIntent == nil, "a closed conversation cannot restore anything")
        try store.setEnabled(false)
        check(try store.read() == nil, "opting out deletes diagnostics")
        print("Passed \(count) local diagnostics checks")
    }
}
