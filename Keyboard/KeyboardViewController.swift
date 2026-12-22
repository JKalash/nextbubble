import Combine
import SwiftUI
import UIKit

@MainActor
final class KeyboardState: ObservableObject {
    struct CaptureAttachment {
        let chat: SavedChat
        let continuation: CaptureContinuation
    }

    /// A possible match is a local preview only. The view passes an opaque
    /// token back so a delayed tap cannot approve a different conversation.
    struct HistoryOffer {
        let id = UUID()
        let created: Date
        fileprivate let chat: SavedChat
        fileprivate let field: DraftExcerpt
        fileprivate let clipboardVersion: Int
        var name: String { chat.name }
    }

    struct PasteReview {
        let id = UUID()
        let text: String
        let recipient: SavedChat?
        let field: DraftExcerpt
        let selectionID: UUID?
        var shownChatIDs: Set<UUID> = []
    }

    /// Local only. The host can expose just a suffix of a longer draft.
    struct ReplyPlacement {
        let id = UUID()
        let field: DraftExcerpt
        let reply: String
        let captureID: UUID?

        var canReplace: Bool { (field.after ?? "").isEmpty && !field.source.isEmpty }
        var leadingSpace: String {
            guard let last = field.before?.last, !last.isWhitespace, !"([{“".contains(last) else { return "" }
            return " "
        }
        var trailingSpace: String {
            guard let first = field.after?.first, !first.isWhitespace, !".,!?;:)]}”".contains(first) else { return "" }
            return " "
        }
        var insertion: String { leadingSpace + reply + trailingSpace }
    }

    @Published private(set) var placement: ReplyPlacement?
    @Published private(set) var pasteReview: PasteReview?
    @Published var preferences = Preferences()
    @Published var reviewing = false {
        didSet { if oldValue != reviewing { pasteRevision &+= 1 } }
    }
    // A PasteButton callback can outlive the button that requested it.
    // Capture only a revision in the view, never the contents of the field.
    private(set) var pasteRevision = 0
    @Published var isCompact = false
    @Published private(set) var returnAction = KeyboardReturnAction.lineBreak
    @Published private(set) var hasUndo = false
    /// I edited the suggestion I inserted: offer to remember my wording for this person.
    @Published private(set) var canRemember = false
    /// The wording I just remembered, so I can undo it.
    @Published private(set) var remembered: SavedChat.WordingUndo?
    @Published private(set) var wordingError: String?
    private var replyEdit: ReplyEdit?
    private var wordingCandidate: String?
    var rememberName: String? { replyEdit?.name }
    @Published private(set) var editing = false
    @Published private(set) var replying = false
    @Published private(set) var showsInlineReplies = false
    @Published private(set) var guidanceRequested = false
    @Published private(set) var replyInput: String?
    @Published private(set) var savedChats: [SavedChat] = []
    @Published private(set) var savedChatName: String?
    @Published private(set) var savedChatsError: String?
    @Published private(set) var preferredChat: SavedChat?
    @Published private(set) var historyOffer: HistoryOffer?
    @Published private(set) var followUp: HistoryOffer?
    @Published private(set) var waitingCapture: ChatCapture? {
        didSet { if historyOffer != nil { historyOffer = nil } }
    }
    var hasWaitingCapture: Bool { waitingCapture != nil }
    @Published var editingCaptureLineID: UUID?
    @Published private(set) var captureReview: ChatCapture? {
        didSet {
            if editingCaptureLineID != nil { editingCaptureLineID = nil }
        }
    }
    @Published private(set) var captureAttachment: CaptureAttachment?
    @Published private(set) var captureNotice: String?
    @Published private(set) var captureReply: ChatCapture? {
        didSet { if captureReply == nil { recheck = nil } }
    }
    private var recheck: ChatCaptureInbox.Recheck?
    var recheckID: UUID? { recheck?.id }
    @Published private(set) var captureHistoryName: String?
    let chat: Conversation
    let incoming: Conversation
    let outgoing: Conversation
    private let injectedBoard: UIPasteboard?
    private var clipboard: UIPasteboard { injectedBoard ?? .general }

    init(pasteboard: UIPasteboard? = nil,
         makeClient: @escaping (Preferences) -> AIClient = { AIClient(settings: $0) }) {
        injectedBoard = pasteboard
        chat = Conversation(makeClient: makeClient)
        incoming = Conversation(makeClient: makeClient)
        outgoing = Conversation(makeClient: makeClient)
    }

    @Published private(set) var latestIncoming: String?
    @Published private(set) var clipboardNotice: String?
    private var readingClipboard = false
    private var automaticPastePaused = false
    @Published private(set) var needsKeyboardSwitch = false
    private var practiceField: UUID?
    private var draftJob: Task<Void, Never>?
    private var draftAnchor: DraftExcerpt?
    @Published private(set) var hasEditableDraft = false
    @Published private(set) var manualDraftPreview = false
    @Published private(set) var autoApplyDraft = false
    @Published private(set) var autoTranslateTarget: ChatLanguage?
    private var autoTranslateDocument: UUID?
    private var autoTranslateSuppressedDraft: String?
    private var screenshotJob: Task<Void, Never>?
    private let savedChatStore = SavedChatStore.keychain

    private struct UndoEdit {
        let document: UUID
        let expectedBefore: String
        let after: String?
        let inserted: String
        let original: String
        let copyVersion: Int?

        func matches(_ current: DraftExcerpt) -> Bool {
            guard current.document == document, !current.hasSelection,
                  (current.after ?? "") == (after ?? ""), let before = current.before, !before.isEmpty else { return false }
            return before.hasSuffix(expectedBefore) || (before.count >= min(16, inserted.count) && expectedBefore.hasSuffix(before))
        }
    }
    private var undoEdit: UndoEdit? { didSet { hasUndo = undoEdit != nil } }
    private var undoAnchor: DraftExcerpt?
    private var editTask: Task<Void, Never>?
    weak var owner: UIInputViewController?
    private var anchor: DraftExcerpt?
    private var pasted = false
    private var document: UUID?
    private var savedChatID: UUID?
    private var chatLanguage: ChatLanguage?
    private var lastCaptureCheck = Date.distantPast
    private var contextStarted: Date?
    private var confirmedChat: SavedChat?

    #if NEXTBUBBLE_HOSTED
    // Allowance refreshes don't change authorization. A new login (even of
    // the same person), a consent change or losing access must drop the panel.
    private var profile: Vault.CaptureContext?
    private func currentProfile() -> Vault.CaptureContext? {
        guard owner?.hasFullAccess == true else { return nil }
        return try? Vault.captureContext()
    }
    #endif
    private var profileRevision = 0
    private var isVisible = false

    // Check at the polling boundary and before actions on existing context.
    // Plain typing must not require a Keychain lookup on each key.
    @discardableResult
    private func profileIsCurrent() -> Bool {
        #if NEXTBUBBLE_HOSTED
        let latest = currentProfile()
        if latest != profile {
            clearSession()
            profile = latest
            if latest != nil {
                preferences = (try? Vault.load()) ?? Preferences()
                refreshStyleGrant()
                // A copy in flight during a switch belongs to neither new context nor user.
                if preferences.suggestsRepliesAutomatically { markClipboardHandled() }
            }
            return false
        }
        #endif
        return true
    }

    // Even in one compose field the host can silently move to another conversation.
    // Never use a previous chat on a fresh copy. Require confirmation after a gap.
    @discardableResult
    func expireContext(now: Date = Date(), verifySaved: Bool = false) -> Bool {
        if let offer = followUp,
           !(0..<300).contains(now.timeIntervalSince(offer.created)) ||
           (verifySaved && (try? savedChatStore.load(id: offer.chat.id)) != offer.chat) {
            followUp = nil
        }
        if let offer = historyOffer,
           !(0..<300).contains(now.timeIntervalSince(offer.created)) { historyOffer = nil }
        guard let started = contextStarted else { return false }
        let expired = !(0..<300).contains(now.timeIntervalSince(started))
        let changed = verifySaved && (confirmedChat.map {
            (try? savedChatStore.load(id: $0.id)) != $0
        } ?? false)
        guard expired || changed || owner?.hasFullAccess != true else { return false }
        clearReplyEdit()
        clearAssist()
        close()
        clipboardNotice = changed ? String(localized: "Saved chat changed. Choose it again.") : String(localized: "Copy or share a message to start again.")
        return true
    }

    @Published private(set) var replyAnchorText: String?
    var capturedReplyTitle: String? { captureReply.map { captureHistoryName ?? $0.title ?? String(localized: "Chat screenshot") } }

    func close() {
        if insertionIssue != nil { insertionIssue = nil }
        if followUp != nil { followUp = nil }
        if historyOffer != nil { historyOffer = nil }
        pasteRevision &+= 1
        placement = nil
        pasteReview = nil
        chat.reset()
        screenshotJob?.cancel()
        anchor = nil
        reviewing = false
        pasted = false
        replying = false
        showsInlineReplies = false
        guidanceRequested = false
        replyInput = nil
        savedChats = []
        savedChatName = nil
        savedChatsError = nil
        savedChatID = nil
        captureReview = nil
        captureAttachment = nil
        captureNotice = nil
        captureReply = nil
        replyAnchorText = nil
        captureHistoryName = nil
    }

    private func capture() -> DraftExcerpt? {
        guard let proxy = owner?.textDocumentProxy else { return nil }
        // Some hosts briefly have no document ID. Avoid bridging a nil NSUUID to Swift's UUID.
        guard let document = (proxy as AnyObject).value(forKey: "documentIdentifier") as? UUID else { return nil }
        return DraftExcerpt(document: document, before: proxy.documentContextBeforeInput,
                            selected: proxy.selectedText, after: proxy.documentContextAfterInput)
    }

    // Only the word just typed on our keys goes to the local spelling
    // dictionary. Never enumerate contacts or learn from the text field.
    struct WordChoices: Equatable {
        let typed: String
        let alternatives: [String]
        fileprivate let field: DraftExcerpt
    }
    @Published private(set) var wordChoices: WordChoices?
    private var spellingJob: Task<Void,Never>?
    private lazy var checker = UITextChecker()

    func hideWords() {
        spellingJob?.cancel()
        if wordChoices != nil { wordChoices = nil }
    }

    private func suggestWords(in field: DraftExcerpt) {
        // Reuse sync's post-edit snapshot. Taps and the delayed dictionary
        // lookup still re-read the field before using this word.
        spellingJob?.cancel()
        guard !editing, !reviewing, !showsInlineReplies, !hasWaitingCapture,
              let proxy = owner?.textDocumentProxy, allowsCorrection(proxy),
              !field.hasSelection, (field.after ?? "").isEmpty,
              let token = field.before?.suffix(33).split(omittingEmptySubsequences:false, whereSeparator:\.isWhitespace).last,
              (2...32).contains(token.count), token.allSatisfy(\.isLetter) else { hideWords(); return }
        let word = String(token)
        guard !LanguageDetector.preserveOriginalLanguage(word) else { hideWords(); return }
        // Keep the row in place between keystrokes while the dictionary
        // catches up. Instant emoji matches appear right away with zero lag.
        let emojis = EmojiSuggestions.matches(for: word)
        wordChoices = WordChoices(typed:word, alternatives:emojis, field:field)
        spellingJob = Task { [weak self] in
            do { try await Task.sleep(for:.milliseconds(90)) } catch { return }
            guard let self, !self.editing, !self.reviewing, !self.showsInlineReplies,
                  !self.hasWaitingCapture, !self.manualDraftPreview,
                  let proxy = self.owner?.textDocumentProxy, self.correctionContext(proxy) == field else { return }
            var options: [String] = []
            func offer(_ text:String) {
                guard text.lowercased() != word.lowercased(), !options.contains(text),
                      (2...35).contains(text.count), text.allSatisfy({ $0.isLetter || $0 == "'" || $0 == "’" }) else { return }
                options.append(text)
            }
            // Preview the same deterministic + local UITextChecker correction that Space will apply.
            var probe = self.correction
            if let change = probe.key(" ", at: field, language: self.chatLanguage ?? self.preferences.primary,
                                      lookup: { self.localAutocorrect($0) }), word.hasSuffix(change.remove) {
                offer(String(word.dropLast(change.remove.count)) + change.insert.trimmingCharacters(in:.whitespaces))
            }
            let preferred = self.chatLanguage ?? self.preferences.primary
            let languages = UITextChecker.availableLanguages
            let language = KeyboardLocale.checkerLanguage(for: preferred, available: languages)
                ?? KeyboardLocale.checkerLanguage(for: self.preferences.primary, available: languages)
            var misspelled = false
            if let language {
                let range = NSRange(word.startIndex...,in:word)
                let miss = self.checker.rangeOfMisspelledWord(in:word, range:range, startingAt:0, wrap:false, language:language)
                if miss == range, word.count >= 3, let first = self.checker.guesses(forWordRange:range, in:word, language:language)?.first {
                    misspelled = true
                    offer(first)
                }
                if options.count < 2 && emojis.isEmpty {
                    for completion in self.checker.completions(forPartialWordRange:range, in:word, language:language) ?? [] {
                        offer(completion)
                        if options.count == 2 { break }
                    }
                }
            }
            // For validly spelled emoji keywords, lead with the emoji chips.
            // For typos, keep the spelling fix first.
            let combined = misspelled ? (options + emojis) : (emojis + options)
            guard !combined.isEmpty else { self.hideWords(); return }
            self.wordChoices = WordChoices(typed:word, alternatives:Array(combined.prefix(2)), field:field)
        }
    }

    func chooseWord(_ value: String, from options: WordChoices) {
        guard !editing, !reviewing, !hasWaitingCapture, wordChoices == options,
              value == options.typed || options.alternatives.contains(value),
              let proxy = owner?.textDocumentProxy, correctionContext(proxy) == options.field,
              let change = correction.accept(value, replacing:options.typed, at:options.field) else {
            hideWords()
            return
        }
        hideWords()
        applyKeyChange(change, to:options.field, proxy:proxy)
    }

    private var correction = TypingCorrection()

    // A replacement may span several host callbacks. Keep accepting both
    // thumbs during that edit, but never replay across fields or dismissal.
    private enum PendingKey { case type(String), delete }
    private var pendingKeys: [PendingKey] = []
    private var correctingDocument: UUID?
    var correctingWord: Bool { correctingDocument != nil }

    private func enqueueDuringCorrection(_ key: PendingKey) -> Bool {
        guard editing else { return false }
        if let correctingDocument, capture()?.document == correctingDocument {
            pendingKeys.append(key)
        }
        return true
    }

    private func finishCorrection(in field: DraftExcerpt, applied: TypingCorrection.Change?) {
        correctingDocument = nil
        editing = false
        guard let applied, let latest = capture(), applied.matches(latest, from: field),
              owner?.textDocumentProxy.isSecureTextEntry != true else {
            pendingKeys.removeAll()
            correction = .init()
            sync()
            return
        }
        sync(after: applied)
        while !editing && !pendingKeys.isEmpty {
            guard let draftAnchor, draftAnchor.document == field.document, capture() == draftAnchor,
                  owner?.textDocumentProxy.isSecureTextEntry != true else {
                pendingKeys.removeAll()
                return
            }
            switch pendingKeys.removeFirst() {
            case .type(let text): type(text)
            case .delete: deleteCharacter()
            }
        }
    }

    private func allowsCorrection(_ proxy: UITextDocumentProxy) -> Bool {
        proxy.isSecureTextEntry != true && proxy.autocorrectionType != .no &&
            (proxy.keyboardType ?? .default) == .default &&
            UserDefaults.standard.object(forKey: TypingCorrection.preferenceKey) as? Bool != false
    }

    private func correctionContext(_ proxy: UITextDocumentProxy) -> DraftExcerpt? {
        allowsCorrection(proxy) ? capture() : nil
    }

    // The host can reuse a document ID when switching conversations. Check
    // the visible text both on host callbacks and before the next key, since
    // the callback may arrive late. Moving a caret preserves the same text.
    private func checkHostDraft(_ field: DraftExcerpt?) {
        guard contextStarted != nil, practiceField == nil, !editing,
              let previous = draftAnchor ?? anchor, previous != field else { return }
        if let field, field.document == previous.document {
            let text = (field.before ?? "") + (field.selected ?? "") + (field.after ?? "")
            if text == (previous.before ?? "") + (previous.selected ?? "") + (previous.after ?? "") { return }
            if text.isEmpty, owner?.textDocumentProxy.hasText == false {
                // A cleared field can still offer the optional recent chat
                // on the next copy. Keep active Auto-Translate ON for this same
                // conversation screen across sent messages.
                clearReplyEdit()
                close()
                latestIncoming = nil
                chatLanguage = nil
                incoming.reset()
                autoTranslateSuppressedDraft = nil
                return
            }
        }
        close()
        clearAssist()
    }

    // Some hosts synchronously call textDidChange from insertText. The
    // explicit post-key sync below observes the completed edit once.
    private var writingKey = false

    // A host can change the field before its next callback. Don't attribute
    // an edit to a reply that is no longer at this exact insertion point.
    private func keyContext(_ proxy: UITextDocumentProxy) -> DraftExcerpt? {
        let current = correctionContext(proxy)
        let field = current ?? ((contextStarted != nil || undoAnchor != nil) ? capture() : nil)
        checkHostDraft(field)
        if let undoAnchor, owner?.hasFullAccess != true || proxy.isSecureTextEntry == true ||
            field != undoAnchor {
            clearUndo()
        }
        return current
    }

    /// Fast, local, non-AI autocorrect backed by iOS's built-in UITextChecker.
    /// Skips valid words in either active language, Arabizi/slang, and proper nouns.
    private func localAutocorrect(_ word: String) -> String? {
        guard word.count >= 3, word.allSatisfy(\.isLetter),
              !LanguageDetector.preserveOriginalLanguage(word) else { return nil }
        let available = UITextChecker.availableLanguages
        let active = chatLanguage ?? preferences.primary
        guard let primary = KeyboardLocale.checkerLanguage(for: active, available: available)
            ?? KeyboardLocale.checkerLanguage(for: preferences.primary, available: available) else { return nil }
        let range = NSRange(word.startIndex..., in: word)
        // If spelled properly as typed (including proper nouns), leave it alone.
        guard checker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0, wrap: false, language: primary) == range else {
            return nil
        }
        // Don't mangle a valid word in the user's other language (bilingual chats).
        for other in [preferences.primary, preferences.partner] where other != active {
            if let code = KeyboardLocale.checkerLanguage(for: other, available: available),
               checker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0, wrap: false, language: code).location == NSNotFound {
                return nil
            }
        }
        guard let guess = checker.guesses(forWordRange: range, in: word, language: primary)?.first,
              guess.lowercased() != word.lowercased(),
              (2...35).contains(guess.count),
              guess.allSatisfy({ $0.isLetter || $0 == "'" || $0 == "’" }) else { return nil }
        return guess
    }

    func type(_ text: String) {
        guard !enqueueDuringCorrection(.type(text)), let proxy = owner?.textDocumentProxy else { return }
        let current = keyContext(proxy)
        if let change = correction.key(text, at: current, language: chatLanguage ?? preferences.primary,
                                       lookup: { self.localAutocorrect($0) }), let current {
            applyKeyChange(change, to: current, proxy: proxy, fallback: .type(text))
            return
        }
        writingKey = true
        proxy.insertText(text)
        writingKey = false
        sync(after: .init(remove: "", insert: text), offerWords: text.count == 1 && text.first?.isLetter == true)
    }

    func deleteCharacter() {
        guard !enqueueDuringCorrection(.delete), let proxy = owner?.textDocumentProxy else { return }
        let current = keyContext(proxy)
        if let change = correction.backspace(at: current), let current {
            applyKeyChange(change, to: current, proxy: proxy, fallback: .delete)
            return
        }
        writingKey = true
        proxy.deleteBackward()
        writingKey = false
        sync(after: deletion(from: draftAnchor ?? anchor ?? undoAnchor), offerWords: true)
    }

    private func deletion(from field: DraftExcerpt?) -> TypingCorrection.Change {
        let remove = field?.hasSelection == true ? "" : String(field?.before?.suffix(1) ?? "")
        return .init(remove: remove, insert: "")
    }

    private func applyKeyChange(_ change: TypingCorrection.Change, to field: DraftExcerpt,
                                proxy: UITextDocumentProxy, fallback: PendingKey? = nil) {
        hideWords()
        correctingDocument = field.document
        editing = true
        editTask = Task {
            var applied: TypingCorrection.Change?
            defer { if !Task.isCancelled { finishCorrection(in:field, applied:applied) } }
            guard !Task.isCancelled, capture() == field else { return }
            do {
                let gap = try await TextEdit.erase(change.remove, from: field, read: capture,
                                                   backspace: proxy.deleteBackward, restore: proxy.insertText)
                guard !Task.isCancelled, capture() == gap, proxy.isSecureTextEntry != true else { return }
                proxy.insertText(change.insert)
                applied = change
                // Allow a delayed write before deciding whether queued taps
                // still belong here. Never retry an insertion automatically.
                if !change.insert.isEmpty {
                    for _ in 0..<12 {
                        guard capture() == gap else { break }
                        try await Task.sleep(for: .milliseconds(4))
                    }
                }
            } catch {
                correction = .init()
                guard !Task.isCancelled, capture() == field, proxy.isSecureTextEntry != true else { return }
                switch fallback {
                case .type(let text):
                    proxy.insertText(text)
                    applied = .init(remove: "", insert: text)
                case .delete:
                    proxy.deleteBackward()
                    applied = deletion(from: field)
                case nil: break
                }
            }
        }
    }

    // A review can contain names or a shared screenshot before the first
    // request starts, so it has no contextStarted expiry to rely on yet.
    private var hadFullAccess = false
    private func checkAccess() {
        let allowed = owner?.hasFullAccess == true
        defer { hadFullAccess = allowed }
        guard hadFullAccess, !allowed else { return }
        waitingCapture = nil
        clearAssist()
        close()
    }

    private func invalidateChangedReview(_ field: DraftExcerpt?) {
        guard !editing, reviewing, replying, let anchor,
              field != anchor || owner?.textDocumentProxy.isSecureTextEntry == true else { return }
        // Once the field departs from its original value, returning to an
        // empty composer must never make this review usable again.
        close()
        clearAssist()
    }

    // Reuse the draft already being tracked for editing. No keystroke log,
    // assumption that a cleared field means the message was sent.
    // Keep an exact insertion boundary, even when the caret moves. Only
    // confirmed keyboard edits inside that span can become evidence.
    private struct ObservedInsertion {
        var id = UUID()
        let permission: UUID?
        let metric: LocalMetrics.EditTracker?
        let owner: Vault.CaptureContext
        let source: EditMemory.Source
        let language: ChatLanguage
        let mixed: Bool
        let before: String
        let prefix: String
        let suffix: String
        var field: DraftExcerpt
        var dirty = false
        let started = Date()

        var after: String {
            String(full(field).dropFirst(prefix.count).dropLast(suffix.count))
        }
        func full(_ field: DraftExcerpt) -> String {
            (field.before ?? "") + (field.selected ?? "") + (field.after ?? "")
        }
        mutating func advance(_ next: DraftExcerpt, key: TypingCorrection.Change?) -> Bool {
            guard next.document == field.document, Date().timeIntervalSince(started) < 600 else { return false }
            if let key {
                let left = field.before ?? ""
                guard !next.hasSelection, left.hasSuffix(key.remove),
                      left.dropLast(key.remove.count).hasPrefix(prefix),
                      (field.after ?? "").hasSuffix(suffix),
                      (next.after ?? "") == (field.after ?? ""),
                      (next.before ?? "") == String(left.dropLast(key.remove.count)) + key.insert,
                      !key.insert.contains(where: \.isNewline) else { return false }
                dirty = true
            } else if full(next) != full(field) { return false }
            field = next
            return true
        }
    }
    private var editGrant: UUID?
    private var tracked: ObservedInsertion?
    private var settleEdit: Task<Void, Never>?
    private var editWrite: Task<Void, Never>?

    private func endTracking() {
        settleEdit?.cancel()
        settleEdit = nil
        tracked = nil
    }

    private func saveTrackedEdit() {
        guard let item = tracked, item.dirty, canObserveEdit, item.permission == editGrant else { return }
        tracked?.dirty = false
        if item.after.utf8.count <= 360 {
            item.metric?.settle(before: item.before, after: item.after, source: item.source)
        }
        guard let permission = item.permission else { return }
        let previous = editWrite
        let id = item.id, owner = item.owner
        let pair = EditMemory.Pair(id: id, source: item.source, language: item.language,
                                   before: item.before, after: item.after, mixed: item.mixed)
        editWrite = Task.detached(priority: .utility) {
            await previous?.value
            _ = try? EditMemory.update(owner: owner, permission: permission) {
                $0.replaceObservation(id: id, with: pair)
            }
        }
    }

    private func observeInsertionEdit(_ field: DraftExcerpt?, key: TypingCorrection.Change?) {
        guard var item = tracked, !correctingWord else { return }
        guard !editing, canObserveEdit, let field, item.permission == editGrant,
              field.document == item.field.document else { endTracking(); return }
        if item.full(field).isEmpty && key == nil {
            saveTrackedEdit()
            #if NEXTBUBBLE_HOSTED
            if !item.dirty, item.after == item.before, item.owner.hasLogin, item.owner.consent,
               item.permission != nil, let grant = styleGrant {
                let owner = item.owner, language = item.language.rawValue
                let value = item.before, choice = item.source == .reply
                saveStyle(owner: owner, permission: grant) {
                    $0.portrait?.recordSelection(value, language: language, chosen:choice)
                }
            }
            #endif
            endTracking()
            return
        }
        guard item.advance(field, key: key) else { endTracking(); return }
        tracked = item
        // A verified backspace through the whole insertion withdraws an
        // earlier settled edit. Never follow the next, unrelated draft.
        if item.after.isEmpty || item.after.utf8.count > 360 {
            saveTrackedEdit()
            endTracking()
            return
        }
        guard key != nil else { return }
        settleEdit?.cancel()
        settleEdit = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard let self, self.capture() == self.tracked?.field else { return }
            self.saveTrackedEdit()
        }
    }

    private var styleGrant: UUID?
    private var styleOwner: Vault.CaptureContext?
    private var styleDocument: UUID?
    private var stylePending = false
    private var styleEdit: StyleEdit?
    private var styleJob: Task<Void, Never>?
    private var styleWrite: Task<Void, Never>?

    private func stopObservingDraft() {
        styleJob?.cancel()
        styleJob = nil
        styleDocument = nil
        styleEdit = nil
        stylePending = false
    }

    private func refreshStyleGrant() {
        guard owner?.hasFullAccess == true, let context = try? Vault.captureContext() else {
            editGrant = nil
            endTracking()
            stopObservingDraft()
            styleGrant = nil
            styleOwner = nil
            return
        }
        let grant = try? context.withCurrent { try TypingStyle.load().permission }
        let edits = try? context.withCurrent { try EditMemory.load().permission }
        if edits != editGrant || context != styleOwner { endTracking() }
        editGrant = edits
        if grant != styleGrant || context != styleOwner { stopObservingDraft() }
        styleGrant = grant
        styleOwner = context
    }

    private var canObserveDraft: Bool { styleGrant != nil && canObserveEdit }

    private var canObserveEdit: Bool {
        guard isVisible, owner?.hasFullAccess == true,
              let proxy = owner?.textDocumentProxy, proxy.isSecureTextEntry != true,
              (proxy.textContentType ?? nil) == nil,
              (proxy.keyboardType ?? .default) == .default,
              proxy.returnKeyType != .search, proxy.returnKeyType != .go,
              practiceField == nil, !reviewing, !hasWaitingCapture, !showsInlineReplies
        else { return false }
        return true
    }

    /// Count a composition at most once, on a pause, replacement with its
    /// translation, or a fast clear. All storage work happens off the key path.
    private func countTypedDraft() {
        defer { stopObservingDraft() }
        guard stylePending, canObserveDraft, let grant = styleGrant, let scope = styleOwner,
              let field = draftAnchor, field.document == styleDocument,
              let sample = DraftStyle(field.source) else { return }
        let baseline = styleEdit
        if let baseline, baseline.match(field.source) == nil { return }
        let authored = field.source.trimmingCharacters(in: .whitespacesAndNewlines)
        #if NEXTBUBBLE_HOSTED
        let collectForAI = baseline == nil && scope.hasLogin && scope.consent
            && EditMemory.safe(authored) && ClipboardFilter.allows(authored)
        #endif
        saveStyle(owner: scope, permission: grant) {
            if let baseline { $0.recordEdit(from: baseline.before, to: sample) }
            else { $0.record(sample) }
            #if NEXTBUBBLE_HOSTED
            if collectForAI {
                var portrait = $0.portrait ?? VoicePortrait()
                if portrait.enabled {
                    portrait.collect(authored, practice: false)
                    $0.portrait = portrait
                }
            }
            #endif
        }
    }

    /// The profile lock never waits, so a read or another write can turn a
    /// save away. Save in order and try again briefly instead of losing the
    /// sample. Every attempt checks the grant, so a pause still wins.
    private func saveStyle(owner: Vault.CaptureContext, permission: UUID,
                           _ change: @escaping @Sendable (inout TypingStyle) -> Void) {
        let previous = styleWrite
        styleWrite = Task.detached(priority: .utility) {
            await previous?.value
            for attempt in 0..<5 {
                if (try? TypingStyle.update(owner: owner, permission: permission, change)) != nil { return }
                try? await Task.sleep(for: .milliseconds(20 << attempt))
            }
        }
    }

    private func observeDraft(_ field: DraftExcerpt?, key: TypingCorrection.Change?) {
        guard styleGrant != nil else { return }
        if correctingWord { return } // finishCorrection verifies the final replacement
        guard canObserveDraft, !editing, let field, !field.hasSelection,
              (field.after ?? "").isEmpty else { stopObservingDraft(); return }
        if (field.before ?? "").isEmpty {
            if key == nil, field.document == styleDocument { countTypedDraft() }
            stopObservingDraft()
            if owner?.textDocumentProxy.hasText == false { styleDocument = field.document }
            return
        }
        if key != nil, let previous = draftAnchor, previous == undoAnchor,
           let receipt = undoEdit, receipt.inserted == previous.before,
           receipt.after?.isEmpty != false, let baseline = StyleEdit(receipt.inserted) {
            styleDocument = previous.document
            styleEdit = baseline
        }
        guard field.document == styleDocument, let previous = draftAnchor,
              previous.document == field.document, !previous.hasSelection else {
            stopObservingDraft()
            return
        }
        if key == nil && field == previous { return }
        // Reject paste, host replacements, cursor moves and truncated windows.
        let before = previous.before ?? ""
        guard let key, before.hasSuffix(key.remove), (previous.after ?? "").isEmpty,
              let text = field.before, text.utf16.count <= 600,
              text == String(before.dropLast(key.remove.count)) + key.insert,
              !key.insert.contains(where: \.isNewline)
        else { stopObservingDraft(); return }
        stylePending = true
        styleJob?.cancel()
        styleJob = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard let self, !Task.isCancelled, self.capture() == self.draftAnchor else { return }
            self.countTypedDraft()
        }
    }

    func sync(after key: TypingCorrection.Change? = nil, offerWords: Bool = false) {
        guard !writingKey else { return }
        if reviewing || showsInlineReplies || hasWaitingCapture || highlight != nil {
            guard profileIsCurrent() else { return }
            checkAccess()
        }
        let action = KeyboardReturnAction.forField(owner?.textDocumentProxy)
        if returnAction != action { returnAction = action }
        if let owner, needsKeyboardSwitch != owner.needsInputModeSwitchKey {
            needsKeyboardSwitch = owner.needsInputModeSwitchKey
        }
        let field = capture()
        // The host may change the kind of input without moving the caret,
        // or briefly expose no document at all. Never carry saved history
        // through that transition, even if the empty field later looks alike.
        if !editing, confirmedChat != nil || preferredChat != nil || captureAttachment != nil ||
            !savedChats.isEmpty || pasteReview?.recipient != nil,
           field == nil || !selectionFieldAllowed() {
            close()
            clearAssist()
            return
        }
        observeInsertionEdit(field, key: key)
        observeDraft(field, key: key)
        let afterKeyEdit: Bool
        if let key, contextStarted != nil || undoAnchor != nil || !pendingKeys.isEmpty {
            if let previous = draftAnchor ?? anchor ?? undoAnchor, let field {
                afterKeyEdit = key.matches(field, from: previous)
            } else { afterKeyEdit = false }
        } else { afterKeyEdit = key != nil }
        if !afterKeyEdit {
            // The host may swap the draft inside any one of the queued
            // writes, even after the correction itself was confirmed.
            if key != nil { pendingKeys.removeAll() }
            checkHostDraft(field)
        }
        if insertionIssue != nil { checkInsertionIssue(field) }
        if undoEdit != nil && (field == nil || owner?.hasFullAccess != true ||
            owner?.textDocumentProxy.isSecureTextEntry == true) { clearUndo() }
        // Host callbacks can move the selection away and back between taps.
        // Our own multi-step correction already checks each intermediate edit.
        if !editing && !afterKeyEdit {
            correction.observe(owner?.textDocumentProxy.isSecureTextEntry == true ? nil : field)
        }
        if let offer = historyOffer, field != offer.field || !selectionFieldAllowed() ||
            owner?.textDocumentProxy.hasText != false { historyOffer = nil }
        invalidateFollowUp(field)
        invalidateChangedReview(field)
        guard let context = field else {
            hideWords()
            if placement != nil || highlight != nil || hasEditableDraft || manualDraftPreview { close(); clearAssist() }
            return
        }
        if !offerWords, let options = wordChoices, options.field != context || owner?.textDocumentProxy.isSecureTextEntry == true {
            hideWords()
        }
        if !editing, let highlight, highlight.field != context || owner?.hasFullAccess != true || !selectionFieldAllowed() {
            if showsInlineReplies || reviewing { close(); clearAssist() }
            self.highlight = nil
            polishing = false
            draftJob?.cancel()
            outgoing.reset()
        }
        expireContext()
        if !editing, let edit = replyEdit {
            if !edit.isCurrent(context) || !selectionFieldAllowed() || owner?.hasFullAccess != true ||
                confirmedChat?.id != edit.chatID { clearReplyEdit() }
            else {
                // Keep Undo available through further typing, until the field
                // clears or its confirmed conversation ends.
                if afterKeyEdit, wordingError != nil { wordingError = nil }
                let current = edit.editedText(context)
                // A host-side field update is not a deliberate edit on our keys.
                if afterKeyEdit { wordingCandidate = current }
                else if current != wordingCandidate { wordingCandidate = nil }
                let available = remembered == nil && wordingCandidate != nil
                if canRemember != available { canRemember = available }
            }
        }
        if let document, document != context.document {
            editTask?.cancel()
            if correctingWord {
                pendingKeys.removeAll()
                correction = .init()
                correctingDocument = nil
                editing = false
            }
            disableAutoTranslate(persist: false)
            close()
            preferredChat = nil
            clearAssist()
        }
        document = context.document
        if !editing, let placement, placement.field != context || owner?.hasFullAccess != true ||
            owner?.textDocumentProxy.isSecureTextEntry == true {
            close()
            clearAssist()
        }
        if let pasteReview, pasteReview.field != context || owner?.hasFullAccess != true { close() }
        if showsInlineReplies, !reviewing, !editing, anchor != context { close() }
        if let previous = undoAnchor, previous != context {
            // A key press alone is not an edit. Count only the first
            // observable change on our keys, with the same trailing text.
            if afterKeyEdit, previous.document == context.document, !context.hasSelection,
               (previous.after ?? "") == (context.after ?? ""),
               (previous.before ?? "") != (context.before ?? "") {
                chat.recordEdit()
            }
            clearUndo()
        }
        let editable = canPrepareDraft(context)
        if hasEditableDraft != editable { hasEditableDraft = editable }
        if !editable && !context.hasSelection && (manualDraftPreview || outgoing.translating || outgoing.finished || outgoing.translationRetryID != nil) {
            cancelHighlightPreview()
        }
        if !editing { scheduleDraft(for: context, afterKeyEdit: afterKeyEdit) }
        if offerWords { suggestWords(in: context) }
    }

    /// Captures the current insertion point before an AI request.
    private func begin(pasted: Bool) -> DraftExcerpt? {
        guard profileIsCurrent(), !editing, placement == nil, let context = capture() else { return nil }
        pasteRevision &+= 1
        chat.reset()
        guidanceRequested = false
        anchor = context
        document = context.document
        self.pasted = pasted
        guard owner?.hasFullAccess == true else {
            chat.error = String(localized: "Turn on Allow Full Access for NextBubble in iOS Keyboard settings.")
            return nil
        }
        do {
            preferences = try Vault.load()
            return context
        } catch {
            chat.error = error.localizedDescription
            return nil
        }
    }

    func acceptsPaste(_ revision: Int) -> Bool {
        guard revision == pasteRevision, profileIsCurrent(), !editing,
              owner?.hasFullAccess == true, owner?.textDocumentProxy.isSecureTextEntry != true else { return false }
        sync()
        refreshCapture(force:true)
        return revision == pasteRevision && capture() != nil && !hasWaitingCapture &&
            placement == nil && pasteReview == nil && captureReview == nil
    }

    func pasteAndSuggest(_ text: String) {
        guard profileIsCurrent() else { return }
        guard !needsPasteReview(text, recipient: nil) else { return }
        receiveIncoming(text)
    }

    // Only manual Paste reaches this path. Filtered automatic copies stay skipped.
    private func needsPasteReview(_ text: String, recipient: SavedChat?) -> Bool {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ClipboardFilter.allows(message) else { return false }
        sync()
        guard !editing, owner?.hasFullAccess == true, let field = capture() else { return true }
        let shownChatIDs = Set(savedChats.map(\.id))
        markClipboardHandled()
        clearReplyEdit()
        clearAssist()
        close()
        guard (1...6000).contains(message.count) else {
            clipboardNotice = String(localized: "Paste a message up to 6,000 characters.")
            return true
        }
        reviewing = true
        replying = true
        document = field.document
        contextStarted = Date()
        pasteReview = PasteReview(text: message, recipient: recipient, field: field, selectionID: nil,
                                  shownChatIDs: shownChatIDs)
        return true
    }

    func confirmPaste(id: UUID) {
        sync()
        refreshCapture(force: true)
        guard let review = pasteReview, review.id == id, review.selectionID == nil, capture() == review.field,
              owner?.hasFullAccess == true, !hasWaitingCapture else { return }
        pasteReview = nil
        if let recipient = review.recipient {
            savedChats = [recipient]
            reply(to: review.text, savedChat: recipient.id, approved: true, shownChatIDs: review.shownChatIDs)
        } else {
            receiveIncoming(review.text)
        }
    }

    private func receiveIncoming(_ text: String, automaticVersion: Int? = nil,
                                 copyObserved: ContinuousClock.Instant? = nil) {
        let automatically = automaticVersion != nil
        sync()
        guard !editing, let current = capture() else { return }
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...6_000).contains(message.count) else { return }
        let candidate = recentCandidate(for: message, field: current)
        markClipboardHandled(version: automaticVersion)
        stopObservingDraft()
        clearReplyEdit()
        close()
        document = current.document
        if owner?.hasFullAccess == true, clipboard.contains(pasteboardTypes: [KeyboardPracticeSample.marker]) {
            // Keep the entire practice exchange offline, including guidance and subsequent edits.
            clearAssist()
            guard let sample = KeyboardPracticeSample.allCases.first(where: { $0.message == message }),
                  (!automatically || preferences.suggestsRepliesAutomatically) else { return }
            KeyboardSetupCheck.recordSamplePaste(automatic: automatically)
            anchor = current
            pasted = true
            showsInlineReplies = true
            replyAnchorText = sample.message
            practiceField = current.document
            chat.rehearse(sample)
            return
        }
        // A tagged sample is always local. A real copy may have lost access
        // while the host was changing focus or confirming the paste.
        guard !automatically || preferences.automaticHelpAvailable else {
            clearAssist()
            return
        }
        practiceField = nil
        contextStarted = Date()
        confirmedChat = nil
        latestIncoming = message
        // A fresh copy cannot identify its chat. Don't carry an earlier contact's language or voice across.
        preferredChat = nil
        chatLanguage = LanguageDetector.confidentLanguage(in: message)
        draftAnchor = nil
        outgoing.reset()
        incoming.reset()
        hideWords()
        if automatically, !(current.before ?? "").isEmpty || current.hasSelection || !(current.after ?? "").isEmpty {
            // An unrelated copy must never cause us to send an existing draft.
            // Show the gloss and wait for an actual edit before previewing their own wording.
            draftJob?.cancel()
            draftAnchor = current
            showMeaning(of: message)
        } else {
            requestInlineReply(automatically: automatically, copyObserved: copyObserved)
            if let candidate, showsInlineReplies, replyInput == message, anchor == current {
                followUp = candidate
            }
        }
    }

    // A copy never identifies a person. Keep a single optional shortcut to
    // the previously approved archive, never its one-off messages or draft.
    private func recentCandidate(for message: String, field: DraftExcerpt) -> HistoryOffer? {
        guard let previous = preferredChat, previous == confirmedChat, let started = contextStarted,
              (0..<300).contains(Date().timeIntervalSince(started)),
              owner?.hasFullAccess == true, selectionFieldAllowed(), field.document == document,
              owner?.textDocumentProxy.hasText == false, !field.hasSelection,
              (field.before ?? "").isEmpty, (field.after ?? "").isEmpty,
              !hasWaitingCapture, highlight == nil, practiceField == nil,
              ClipboardFilter.allows(message), !LanguageDetector.needsEarlierMessage(message),
              !LanguageDetector.explicitStop(message), message.contains(where: \.isLetter),
              !clipboard.contains(pasteboardTypes: [KeyboardPracticeSample.marker, KeyboardPracticeSample.draftMarker]),
              let chats = try? savedChatStore.list(), chats.contains(previous),
              CaptureContinuation.hasUniqueName(previous, among: chats) else { return nil }
        return HistoryOffer(created: started, chat: previous, field: field, clipboardVersion: clipboard.changeCount)
    }

    private func invalidateFollowUp(_ field: DraftExcerpt?) {
        guard let offer = followUp else { return }
        if owner?.hasFullAccess != true || !selectionFieldAllowed() || field != offer.field ||
            owner?.textDocumentProxy.hasText != false || clipboard.changeCount != offer.clipboardVersion {
            followUp = nil
        }
    }

    func useFollowUp(id: UUID) {
        sync()
        guard let offer = followUp, offer.id == id, !editing, !readingClipboard,
              showsInlineReplies, anchor == offer.field, anchor == capture(), placement == nil,
              !guidanceRequested, chat.replyIntent == nil, !chat.thinking,
              chat.coaching?.replies.isEmpty == false,
              let message = latestIncoming, replyInput == message, replyAnchorText == message else { return }
        followUp = nil
        // Do not start a new screenshot request from a delayed button.
        do {
            guard try ChatCaptureInbox.latest() == nil, !hasWaitingCapture, profileIsCurrent(),
                  try Vault.load().liveRepliesAvailable else { return }
            let chats = try savedChatStore.list()
            guard chats.contains(offer.chat), CaptureContinuation.hasUniqueName(offer.chat, among: chats) else {
                captureNotice = String(localized: "Saved chats changed. Check the conversation before using its history.")
                openReply()
                return
            }
            guard clipboard.changeCount == offer.clipboardVersion, capture() == offer.field else { return }
            let expanded = reviewing
            openReply()
            guard reviewing, replying, replyInput == message else { return }
            savedChats = chats
            reply(savedChat: offer.chat.id)
            if !expanded && savedChatID == offer.chat.id { reviewing = false }
        } catch {
            captureNotice = String(localized: "Couldn’t check your saved chats. Try again.")
            openReply()
        }
    }

    struct Highlight {
        let id = UUID()
        let field: DraftExcerpt
        let mixed: Bool
        var needsReview: Bool { mixed && !allowed }
        let detected: ChatLanguage?
        let target: ChatLanguage
        let allowed: Bool
    }
    @Published private(set) var highlight: Highlight?
    @Published private(set) var polishing = false

    private func selectionFieldAllowed() -> Bool {
        guard let proxy = owner?.textDocumentProxy, proxy.isSecureTextEntry != true else { return false }
        switch proxy.keyboardType ?? .default {
        case .default, .asciiCapable, .twitter: return true
        default: return false
        }
    }

    // Only the editable selection is available to an extension. Never use the
    // surrounding text for language detection or as implicit reply history.
    private func trackHighlight(_ field: DraftExcerpt) {
        guard field.hasSelection, field.document != practiceField, !editing, !reviewing, !hasWaitingCapture,
              selectionFieldAllowed(), owner?.hasFullAccess == true else { return }
        let text = field.source
        let allowed = text.unicodeScalars.count <= 6000 && ClipboardFilter.allows(text)
        let mixed = ClipboardFilter.canReviewArabiziSelection(text)
        let language = allowed ? LanguageDetector.confidentLanguage(in:text) : nil
        let other = chatLanguage.flatMap { $0 == preferences.primary ? nil : $0 } ?? preferences.partner
        let target = mixed || language.map { $0 != preferences.primary } == true ? preferences.primary : other
        let item = Highlight(field:field, mixed:mixed, detected:language, target:target, allowed:allowed)
        highlight = item
        guard allowed, let language, language != preferences.primary,
              preferences.automaticSelections == true, preferences.automaticHelpAvailable else { return }
        // Selection handles fire many intermediate updates. Wait for a stable selection.
        draftJob = Task { [weak self] in
            try? await Task.sleep(for:.milliseconds(650))
            guard !Task.isCancelled else { return }
            self?.answerHighlight(item, automatic:true)
        }
    }

    func reviewSelection(_ item: Highlight) {
        sync()
        refreshCapture(force:true)
        guard isVisible, profileIsCurrent(), !editing, !reviewing, !hasWaitingCapture,
              selectionFieldAllowed(), owner?.hasFullAccess == true, highlight?.id == item.id,
              capture() == item.field, item.needsReview else { return }
        draftJob?.cancel()
        close()
        anchor = item.field
        // Opening a review must not extend an existing chat’s lifetime.
        if contextStarted == nil { contextStarted = Date() }
        pasteReview = PasteReview(text:item.field.source,recipient:nil,field:item.field,selectionID:item.id)
        reviewing = true
        replying = true
    }

    func confirmSelection(_ id: UUID, includeReplies: Bool) {
        sync()
        refreshCapture(force:true)
        guard let review = pasteReview, review.id == id, let item = highlight,
              review.selectionID == item.id, item.needsReview, reviewing else { return }
        close()
        guard checkHighlight(item,automatic:false,reviewed:true) else { return }
        if includeReplies { startHighlightedReply(item) }
        else { translateHighlight(item,to:preferences.primary,polish:false) }
    }

    private func checkHighlight(_ item: Highlight, automatic: Bool, reviewed: Bool = false) -> Bool {
        guard isVisible, profileIsCurrent(), !editing, !reviewing, !hasWaitingCapture,
              highlight?.id == item.id, capture() == item.field,
              item.allowed || (reviewed && !automatic && item.needsReview),
              !automatic || !item.mixed, selectionFieldAllowed(), owner?.hasFullAccess == true else { return false }
        refreshCapture(force:true)
        guard !hasWaitingCapture, highlight?.id == item.id,
              let settings = try? Vault.load(), settings.primary == preferences.primary,
              !automatic || (settings.automaticSelections == true && settings.automaticHelpAvailable) else { return false }
        preferences = settings
        guard settings.liveRepliesAvailable else {
            if !automatic { outgoing.error = AIClient.connectionHint }
            return false
        }
        return true
    }

    func answerHighlight(_ item: Highlight, automatic: Bool = false) {
        guard checkHighlight(item, automatic:automatic), !showsInlineReplies else { return }
        startHighlightedReply(item)
    }

    private func startHighlightedReply(_ item: Highlight) {
        let message = item.field.source.trimmingCharacters(in:.whitespacesAndNewlines)
        draftJob?.cancel()
        close()
        clearReplyEdit()
        preferredChat = nil
        confirmedChat = nil
        outgoing.reset()
        incoming.reset()
        latestIncoming = message
        contextStarted = Date()
        chatLanguage = item.detected
        requestInlineReply(automatically:false, translateMixedSelection:item.mixed)
    }

    func prepareHighlight(_ item: Highlight, to target: ChatLanguage? = nil, polish: Bool = false) {
        guard checkHighlight(item, automatic:false) else { return }
        translateHighlight(item,to:target,polish:polish)
    }

    private func translateHighlight(_ item: Highlight, to target: ChatLanguage?, polish: Bool) {
        draftJob?.cancel()
        close()
        clearReplyEdit()
        incoming.reset()
        latestIncoming = nil
        if item.mixed {
            preferredChat = nil
            confirmedChat = nil
            chatLanguage = nil
        }
        polishing = polish
        let from = item.detected ?? preferences.primary
        let to = polish ? from : (target ?? item.target)
        draftAnchor = item.field
        outgoing.translateOnly(item.field.source, origin:.writing, with:preferences,
                               direction:Direction(from:from, to:to), polish:polish)
    }

    func useHighlightedMeaning() {
        guard let item = highlight, item.field == capture(), incoming.finished,
              incoming.source == item.field.source.trimmingCharacters(in:.whitespacesAndNewlines),
              owner?.hasFullAccess == true else { return }
        let value = incoming.translation
        close()
        anchor = item.field
        apply(value)
    }

    /// Retry the displayed preview only. A host field or account change may
    /// arrive before its callback, even when the words look identical.
    func retryDraft(_ id: UUID) {
        guard outgoing.translationRetryID == id, isVisible, !editing, profileIsCurrent() else { return }
        sync()
        refreshCapture(force: true)
        guard outgoing.translationRetryID == id else { return }
        guard !reviewing, !showsInlineReplies, !hasWaitingCapture, !readingClipboard,
              let field = draftAnchor, field == capture(), field.source == outgoing.source,
              field.document != practiceField, owner?.hasFullAccess == true, selectionFieldAllowed(),
              field.hasSelection ? highlight?.field == field : canPrepareDraft(field),
              canReuseMessage(), let settings = try? Vault.load(), settings.liveRepliesAvailable,
              outgoing.retryDraftPreview(id, with: settings) else {
            cancelHighlightPreview()
            return
        }
    }

    func cancelHighlightPreview() {
        draftJob?.cancel()
        outgoing.reset()
        manualDraftPreview = false
        autoApplyDraft = false
        polishing = false
    }

    // iOS can expose just a suffix of a longer message. Only offer these
    // actions at the end of a line, and show both excerpts before replacing.
    private func canPrepareDraft(_ field: DraftExcerpt) -> Bool {
        guard !field.hasSelection, field.document != practiceField, (field.after ?? "").isEmpty,
              owner?.hasFullAccess == true, selectionFieldAllowed() else { return false }
        return field.source.contains(where: \.isLetter)
    }

    func prepareDraft(polish: Bool, to target: ChatLanguage? = nil, autoApply: Bool = false) {
        guard profileIsCurrent(), !editing, !reviewing, !showsInlineReplies, !hasWaitingCapture,
              let field = draftAnchor, field == capture(), canPrepareDraft(field) else { return }
        refreshCapture(force:true)
        guard !hasWaitingCapture, field == draftAnchor, let settings = try? Vault.load() else { return }
        preferences = settings
        draftJob?.cancel()
        outgoing.reset()
        hideWords()
        manualDraftPreview = true
        autoApplyDraft = autoApply
        polishing = polish
        let text = field.source
        guard text.unicodeScalars.count <= 6000, ClipboardFilter.allows(text) else {
            outgoing.error = String(localized: "Highlight a shorter phrase without links or codes.")
            return
        }
        guard settings.liveRepliesAvailable else {
            outgoing.error = AIClient.connectionHint
            return
        }
        let guess = settings.direction(for:text, origin:.writing, theirs:chatLanguage)
        let language = polish ? guess.from : (target ?? guess.to)
        outgoing.translateOnly(text, origin:.writing, with:settings,
                               direction:Direction(from:guess.from, to:language), polish:polish)
    }

    private func persistAutoTranslate(_ target: ChatLanguage?) {
        guard var current = confirmedChat else { return }
        guard current.autoTranslate != target else { return }
        current.autoTranslate = target
        confirmedChat = current
        _ = try? savedChatStore.save(current)
        if let index = savedChats.firstIndex(where: { $0.id == current.id }) {
            savedChats[index] = current
        }
    }

    func enableAutoTranslate(to target: ChatLanguage, in doc: UUID? = nil, persist: Bool = true) {
        guard target != preferences.primary else { disableAutoTranslate(persist: persist); return }
        let activeDoc = doc ?? draftAnchor?.document ?? document ?? capture()?.document
        guard let activeDoc else { return }
        autoTranslateTarget = target
        autoTranslateDocument = activeDoc
        autoTranslateSuppressedDraft = nil
        if persist { persistAutoTranslate(target) }
    }

    func disableAutoTranslate(persist: Bool = true) {
        if autoTranslateTarget != nil { autoTranslateTarget = nil }
        autoTranslateDocument = nil
        autoTranslateSuppressedDraft = nil
        if autoApplyDraft && !manualDraftPreview {
            autoApplyDraft = false
            draftJob?.cancel()
            outgoing.reset()
        }
        if persist { persistAutoTranslate(nil) }
    }

    func toggleAutoTranslate(to preferred: ChatLanguage? = nil) {
        if autoTranslateTarget != nil && preferred == nil {
            disableAutoTranslate(persist: true)
            return
        }
        let defaultTarget: ChatLanguage = {
            if let preferred, preferred != preferences.primary { return preferred }
            if let chatLanguage, chatLanguage != preferences.primary { return chatLanguage }
            return preferences.partner
        }()
        enableAutoTranslate(to: defaultTarget, persist: true)
        if hasEditableDraft, let field = draftAnchor, field == capture(), canPrepareDraft(field) {
            if let direction = preferences.automaticDraftDirection(for: field.source, chatLanguage: defaultTarget) {
                prepareDraft(polish: false, to: direction.to, autoApply: true)
            }
        }
    }

    private func scheduleDraft(for context: DraftExcerpt, afterKeyEdit: Bool) {
        guard draftAnchor != context else { return }
        if !reviewing {
            pasteRevision &+= 1
            // A change can leave Paste visible (for example a space or a digit).
            if !hasEditableDraft && !showsInlineReplies { objectWillChange.send() }
        }
        let previous = draftAnchor
        if manualDraftPreview { manualDraftPreview = false }
        if autoApplyDraft { autoApplyDraft = false }
        if polishing { polishing = false }
        draftJob?.cancel()
        draftAnchor = context
        if let suppressed = autoTranslateSuppressedDraft, context.source != suppressed {
            if !context.source.hasVisibleText || context.source.count > suppressed.count + 2 {
                autoTranslateSuppressedDraft = nil
            }
        }
        // Publishing a reset of an already empty translation invalidates
        // the keyboard for each plain keystroke.
        if !outgoing.source.isEmpty || outgoing.isBusy || outgoing.error != nil || outgoing.finished {
            outgoing.reset()
        }
        if context.hasSelection {
            if showsInlineReplies && !reviewing { close() }
            trackHighlight(context)
            return
        }
        let autoActive = autoTranslateTarget != nil && autoTranslateDocument == context.document
        let activeTarget: ChatLanguage? = autoActive ? autoTranslateTarget : (preferences.suggestsRepliesAutomatically ? chatLanguage : nil)
        // A host can replace text or shift its visible window. Only our own
        // edits to an eligible, non-practice draft can start a preview or auto-translate.
        guard afterKeyEdit, let previous, previous.document == context.document,
              !editing, !reviewing, !showsInlineReplies, !hasWaitingCapture, hasEditableDraft,
              let target = activeTarget, target != preferences.primary,
              (previous.before ?? "") + (previous.selected ?? "") + (previous.after ?? "") !=
                (context.before ?? "") + (context.after ?? "") else { return }
        if autoActive && context.source == autoTranslateSuppressedDraft { return }
        #if NEXTBUBBLE_HOSTED
        // Use the grant from this keyboard session while typing. The delayed
        // task revalidates the exact account and grant before sending.
        guard profile?.consent == true else { return }
        #else
        guard preferences.liveRepliesAvailable else { return }
        #endif
        let expected = preferences
        let pauseMs = autoActive ? 1_000 : 550
        draftJob = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(pauseMs))
            guard let self, !Task.isCancelled, self.profileIsCurrent(), !self.editing,
                  !self.reviewing, !self.showsInlineReplies, !self.hasWaitingCapture,
                  self.canPrepareDraft(context), self.capture() == context,
                  self.draftAnchor == context else { return }
            if autoActive {
                guard self.autoTranslateTarget == target, self.autoTranslateDocument == context.document,
                      context.source != self.autoTranslateSuppressedDraft else { return }
            } else {
                guard expected.automaticHelpAvailable, self.chatLanguage == target,
                      !self.expireContext(verifySaved: true) else { return }
            }
            let draft = context.source
            guard ClipboardFilter.allows(draft) else { return }
            // The clipboard and screenshot timers can lag behind a new conversation.
            // Never send a pending draft if consent or its context changed meanwhile.
            do {
                if let share = try ChatCaptureInbox.latest() {
                    self.updateCaptureAvailability(share)
                    return
                }
                let settings = try Vault.load()
                if autoActive {
                    guard settings.liveRepliesAvailable,
                          let direction = settings.automaticDraftDirection(for: draft, chatLanguage: target) else { return }
                    self.autoApplyDraft = true
                    self.outgoing.translateOnly(draft, origin: .writing, with: settings,
                                                chatName: self.preferredChat?.name, direction: direction)
                } else {
                    guard settings == expected, settings.suggestsRepliesAutomatically, settings.automaticHelpAvailable,
                          !self.readingClipboard, !self.hasUnprocessedCopy,
                          let direction = settings.automaticDraftDirection(for: draft, chatLanguage: target) else { return }
                    self.outgoing.translateOnly(draft, origin: .writing, with: settings,
                                                chatName: self.preferredChat?.name, direction: direction)
                }
            } catch {
                // Storage unavailable. Leave the text local until the next edit.
                return
            }
        }
    }

    private var hasUnprocessedCopy: Bool {
        let version = clipboard.changeCount
        return version != preferences.clipboardOptInChangeCount &&
            version != (UserDefaults.standard.object(forKey: Self.clipboardVersionKey) as? Int) &&
            clipboard.hasStrings
    }

    /// A tap can beat the next automatic clipboard poll. Retire the earlier
    /// context without reading or consuming the new string. An explicit
    /// selection, offline practice and tap-only help don't follow the board.
    private func canReuseMessage() -> Bool {
        guard owner?.hasFullAccess == true else { return false }
        guard preferences.suggestsRepliesAutomatically, !automaticPastePaused,
              highlight == nil, practiceField == nil, contextStarted != nil,
              hasUnprocessedCopy else { return true }
        close()
        clearAssist()
        clipboardNotice = String(localized: "New copy. Previous suggestions cleared.")
        return false
    }

    func useDraftTranslation() {
        let wasAutoApplied = autoApplyDraft
        autoApplyDraft = false
        guard let draftAnchor, draftAnchor == capture(), outgoing.finished,
              owner?.hasFullAccess == true, selectionFieldAllowed(),
              manualDraftPreview || wasAutoApplied || canReuseMessage() else { return }
        // Once the user translates a draft into another language, keep Auto-Translate
        // ON for this conversation screen until they switch screens or toggle it off.
        if !polishing, let target = outgoing.direction?.to, target != preferences.primary {
            enableAutoTranslate(to: target, in: draftAnchor.document)
        }
        anchor = draftAnchor
        pasted = false
        countTypedDraft()
        apply(outgoing.translation)
    }

    private func clearAssist() {
        stopObservingDraft()
        if undoEdit != nil { clearUndo() }
        if followUp != nil { followUp = nil }
        if replyEdit != nil { clearReplyEdit() }
        hideWords()
        practiceField = nil
        manualDraftPreview = false
        autoApplyDraft = false
        autoTranslateTarget = nil
        autoTranslateDocument = nil
        autoTranslateSuppressedDraft = nil
        hasEditableDraft = false
        highlight = nil
        polishing = false
        contextStarted = nil
        confirmedChat = nil
        latestIncoming = nil
        preferredChat = nil
        incoming.reset()
        outgoing.reset()
        draftJob?.cancel()
        draftAnchor = nil
        screenshotJob?.cancel()
        chatLanguage = nil
    }

    func openReply() {
        guard profileIsCurrent() else { return }
        guard !editing, let context = capture() else { return }
        if showsInlineReplies {
            guard anchor == context, owner?.textDocumentProxy.isSecureTextEntry != true else {
                close()
                clearAssist()
                return
            }
            reviewing = true
            replying = true
            return
        }
        close()
        draftJob?.cancel()
        draftAnchor = nil
        outgoing.reset()
        anchor = context
        document = context.document
        reviewing = true
        replying = true
        replyInput = latestIncoming
        refreshCapture(force: true)
    }

    func suggestReply() {
        requestInlineReply(automatically: false)
    }

    func backToKeys() {
        placement = nil
        if showsInlineReplies, captureReview == nil {
            reviewing = false
        } else {
            close()
        }
        sync()
    }

    static let missingQuestion = Conversation.missingQuestion
    private func requestInlineReply(automatically: Bool, copyObserved: ContinuousClock.Instant? = nil,
                                    translateMixedSelection: Bool = false) {
        sync()
        guard !editing, !chat.thinking, captureReview == nil, let message = latestIncoming,
              canReuseMessage() else { return }
        showsInlineReplies = true
        replyInput = message
        replyAnchorText = message
        guard begin(pasted: true) != nil else { return }
        guard !automatically || (preferences.suggestsRepliesAutomatically && preferences.automaticHelpAvailable) else {
            showsInlineReplies = false
            return
        }
        guard preferences.liveRepliesAvailable else {
            chat.error = AIClient.connectionHint
            return
        }
        chat.reply(to: message, with: preferences, copyObserved: copyObserved)
        showReplyMeaning(message, translateMixedSelection:translateMixedSelection)
    }

    private func showReplyMeaning(_ message: String, translateMixedSelection: Bool = false) {
        guard chat.coachError != Self.missingQuestion else {
            // Include only the reviewed, adjacent answer bubbles in the
            // question prompt. Never combine unrelated clipboard copies.
            if let fragment = ChatThread.unansweredFragment(chat.replyContext?.turns ?? []),
               fragment.last?.text == message, fragment.dropFirst().allSatisfy({ $0.followsIncoming == true }) {
                replyInput = fragment.map(\.text).joined(separator: "\n")
            } else {
                replyInput = message
            }
            chatLanguage = nil
            incoming.reset()
            return
        }
        // The reply can use a longer exchange than a standalone translation.
        // Leave the contextual read in place instead of translating a suffix.
        guard chat.coachError == nil, AIClient.inputIssue(message) == nil else {
            incoming.reset()
            return
        }
        // Local guidance can cover several bubbles. Translating just the
        // final fragment could reverse the request and spend an allowance.
        showMeaning(of: message, translateMixedSelection:translateMixedSelection,
                    leaveHere: chat.coaching?.replies.isEmpty == true)
    }

    private func showMeaning(of message: String, translateMixedSelection: Bool = false, leaveHere: Bool = false) {
        if leaveHere || LanguageDetector.explicitStop(message) {
            chatLanguage = nil
            draftJob?.cancel()
            outgoing.reset()
            incoming.reset()
            return
        }
        if translateMixedSelection, let item = highlight, item.mixed,
           item.field.source.trimmingCharacters(in:.whitespacesAndNewlines) == message {
            // The user requested both results. Only the destination is known.
            // Neither the stream nor the replies should set a language for the next draft.
            chatLanguage = nil
            if incoming.source != message || incoming.direction?.to != preferences.primary {
                incoming.translateOnly(message, origin:.incoming, with:preferences,
                    direction:Direction(from:preferences.primary,to:preferences.primary))
            }
            return
        }
        guard let target = chatLanguage, target != preferences.primary,
              !LanguageDetector.containsArabizi(message) else { incoming.reset(); return }
        if incoming.source != message || incoming.direction?.from != target {
            incoming.translateOnly(message, origin: .incoming, with: preferences, theirs: target)
        }
    }

    func retryMeaning(_ id: UUID) {
        sync()
        refreshCapture(force: true)
        guard !editing, owner?.hasFullAccess == true, owner?.textDocumentProxy.isSecureTextEntry != true,
              !hasWaitingCapture, captureReview == nil, pasteReview == nil, placement == nil,
              showsInlineReplies || (reviewing && replying), let anchor, anchor == capture(),
              (replyAnchorText ?? replyInput) == incoming.source, contextStarted != nil, canReuseMessage(),
              let settings = try? Vault.load(), settings.liveRepliesAvailable,
              settings.primary == incoming.direction?.to else { return }
        incoming.retryIncomingTranslation(id)
    }

    func requestGuidance() {
        sync()
        refreshCapture(force: true)
        guard owner?.hasFullAccess == true, !editing, !chat.thinking, !hasWaitingCapture,
              let anchor, anchor == capture(), let coaching = chat.coaching, !coaching.replies.isEmpty,
              canReuseMessage() else { return }
        reviewing = true
        replying = true
        if guidanceRequested && chat.coachError == nil { return }
        followUp = nil
        guidanceRequested = true
        chat.requestGuidance()
    }

    func dismissSuggestions() {
        chat.recordDismissal()
        close()
        clearAssist()
    }

    func refreshCapture(force: Bool = false) {
        guard isVisible, profileIsCurrent(), !editing else { return }
        checkAccess()
        if insertionIssue != nil { checkInsertionIssue(capture()) }
        if reviewing { invalidateChangedReview(capture()) }
        expireContext()
        guard owner?.hasFullAccess == true else { return }
        let now = Date()
        expireCaptureResult(now: now)
        guard force || now.timeIntervalSince(lastCaptureCheck) >= 1.6 else { return }
        lastCaptureCheck = now
        expireContext(now: now, verifySaved: true)
        if followUp != nil { invalidateFollowUp(capture()) }
        updateCaptureAvailability(try? ChatCaptureInbox.latest(now: now))
        if let offer = historyOffer {
            guard let screen = waitingCapture, automaticCaptureAllowed(screen),
                  capture() == offer.field, owner?.textDocumentProxy.hasText == false,
                  clipboard.changeCount == offer.clipboardVersion,
                  (try? savedChatStore.load(id: offer.chat.id)) == offer.chat else {
                historyOffer = nil
                return
            }
        }
    }

    private func automaticCaptureAllowed(_ screen: ChatCapture) -> Bool {
        guard screen.canSuggestAutomatically, screen.isFresh(), selectionFieldAllowed(),
              owner?.hasFullAccess == true, let prefs = try? Vault.load(),
              prefs.suggestsRepliesAutomatically, prefs.automaticHelpAvailable,
              let optIn = prefs.automaticScreenshotsSince else { return false }
        return screen.capturedAt >= optIn
    }

    private func updateCaptureAvailability(_ latest: ChatCapture?) {
        guard let latest else {
            if hasWaitingCapture { waitingCapture = nil }
            if captureReview != nil {
                captureReview = nil
                captureAttachment = nil
                chat.reset()
                captureNotice = String(localized: "This screenshot is no longer available. Capture the chat again.")
            }
            return
        }
        guard waitingCapture != latest else { return }
        // A fresh share supersedes the last copied message. If the companion
        // edited the same capture, the keyboard must review the new labels too.
        let wasReviewing = reviewing
        waitingCapture = latest
        markClipboardHandled()
        clearAssist()
        close()
        // Check the latest consent again on handoff. A failed Keychain read always means review.
        guard !wasReviewing, !editing, automaticCaptureAllowed(latest),
              let field = capture(), !field.hasSelection, (field.before ?? "").isEmpty,
              (field.after ?? "").isEmpty, owner?.textDocumentProxy.hasText == false,
              let chats = try? savedChatStore.list() else { return }
        if let id = CaptureContinuation.suggestedChat(for: latest, among: chats) {
            // With two people named Mira the name alone isn't enough for
            // the user to confirm the proposed match from the bar.
            if let match = chats.first(where: { $0.id == id }),
               CaptureContinuation.hasUniqueName(match, among: chats) {
                historyOffer = HistoryOffer(created: Date(), chat: match, field: field, clipboardVersion: clipboard.changeCount)
            }
            return
        }
        openCaptureReview()
        guard captureReview == latest, capture() == field else { return }
        replyToCapture(id: latest.id)
    }

    func useOfferedHistory(id: UUID) {
        sync()
        guard !reviewing, !editing, let offer = historyOffer, offer.id == id,
              let screen = waitingCapture else { return }
        historyOffer = nil
        // Opening manual review first prevents a newer share from starting
        // an automatic reply during this tap. Revalidate the exact transcript,
        // saved version and unique overlap before attaching anything.
        openCaptureReview()
        guard captureReview == screen, automaticCaptureAllowed(screen),
              capture() == offer.field, clipboard.changeCount == offer.clipboardVersion else { return }
        loadSavedChats()
        guard savedChatsError == nil, savedChats.contains(offer.chat),
              CaptureContinuation.hasUniqueName(offer.chat, among: savedChats),
              CaptureContinuation.suggestedChat(for: screen, among: savedChats) == offer.chat.id,
              attachCaptureChat(id: offer.chat.id, to: screen.id) else { return }
        replyToCapture(id: screen.id, archiveID: offer.chat.id)
    }

    func discardCapture(id: UUID) {
        guard profileIsCurrent() else { return }
        guard let original = waitingCapture, original.id == id, captureReview?.id == id else { return }
        do {
            if try ChatCaptureInbox.consume(original) {
                waitingCapture = nil
                close()
            } else {
                refreshCapture(force: true)
            }
        } catch { captureNotice = error.localizedDescription }
    }

    func openCaptureReview() {
        sync()
        if !reviewing { openReply() }
        guard replying, !editing, pasteReview == nil else { return }
        guard owner?.hasFullAccess == true else {
            captureNotice = String(localized: "Turn on Allow Full Access for NextBubble in iOS Keyboard settings.")
            return
        }
        do {
            guard let capture = try ChatCaptureInbox.latest() else {
                waitingCapture = nil
                captureNotice = String(localized: "In the screenshot preview, choose Share → NextBubble. You can also paste a copied screenshot here.")
                return
            }
            waitingCapture = capture
            clearAssist()
            replyAnchorText = nil
            showsInlineReplies = false
            chat.reset()
            replyInput = nil
            savedChatID = nil
            savedChatName = nil
            chatLanguage = nil
            captureReply = nil
            captureHistoryName = nil
            captureNotice = nil
            captureReview = capture
            captureAttachment = nil
        } catch { captureNotice = error.localizedDescription }
    }

    func pasteScreenshot(from providers: [NSItemProvider], revision: Int) {
        guard acceptsPaste(revision), replying, let field = capture(), let image = providers.first else { return }
        screenshotJob?.cancel()
        captureNotice = String(localized: "Reading screenshot…")
        screenshotJob = Task { [weak self] in
            do {
                let context = try Vault.captureContext()
                let capture = try await ChatScreenshotOCR.capture(from: image)
                try Task.checkCancellation()
                guard let self, self.acceptsPaste(revision), self.replying, self.capture() == field else { return }
                try context.withCurrent { try ChatCaptureInbox.publish(capture) }
                self.openCaptureReview()
            } catch {
                guard !Task.isCancelled, let self, self.replying, self.capture() == field else { return }
                self.captureNotice = error.localizedDescription
            }
        }
    }

    // A correction updates only the one temporary screenshot. It retains the
    // original expiry and can never re-enable automatic suggestions on return.
    @discardableResult
    private func updateReview(_ expected: ChatCapture, change: (inout ChatCapture) -> Void) -> Bool {
        sync()
        refreshCapture(force:true)
        guard owner?.hasFullAccess == true, reviewing, !editing, captureReview == expected,
              waitingCapture == expected else { return false }
        var updated = expected.requiringReview()
        change(&updated)
        do {
            try ChatCaptureInbox.updateReview(updated, replacing: expected)
            waitingCapture = updated
            captureReview = updated
            captureNotice = nil
            // Approval to attach history was based on the earlier version.
            captureAttachment = nil
            return true
        } catch {
            refreshCapture(force:true)
            captureNotice = error.localizedDescription
            return false
        }
    }

    func changeCaptureSpeaker(in captureID: UUID, lineID: UUID) {
        guard let review = captureReview, review.id == captureID,
              let index = review.lines.firstIndex(where: { $0.id == lineID }) else { return }
        updateReview(review) { screen in
            switch screen.lines[index].speaker {
            case .them: screen.lines[index].speaker = .me
            case .me: screen.lines[index].speaker = .unknown
            case .unknown: screen.lines[index].speaker = .them
            }
        }
    }

    func swapCaptureSpeakers(in review: ChatCapture) {
        updateReview(review) { $0.swapSpeakers() }
    }

    func editLine(in review: ChatCapture, lineID: UUID, text: String) -> Bool {
        let cleaned = text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.count <= ChatCapture.maxLineLength,
              let index = review.lines.firstIndex(where: { $0.id == lineID }) else { return false }
        return updateReview(review) { $0.lines[index].text = cleaned }
    }

    func attachCaptureChat(id: UUID, to captureID: UUID) -> Bool {
        sync()
        guard let review = captureReview, review.id == captureID,
              let preview = savedChats.first(where: { $0.id == id }) else { return false }
        do {
            try validateChatChoice(preview)
            captureNotice = nil
            captureAttachment = makeCaptureAttachment(chat: preview, review: review)
            return true
        } catch { captureNotice = error.localizedDescription }
        return false
    }

    func detachCaptureChat() {
        captureAttachment = nil
        captureNotice = nil
    }

    private func makeCaptureAttachment(chat: SavedChat, review: ChatCapture) -> CaptureAttachment {
        CaptureAttachment(chat: chat, continuation: CaptureContinuation.build(archive: chat.thread, capture: review))
    }

    func replyToCapture(id: UUID, archiveID: UUID? = nil, keep: Bool = false) {
        sync()
        guard replying, let original = waitingCapture, original.id == id,
              let review = captureReview, review.id == id else { return }
        let now = Date()
        guard review.isFresh(now: now) else {
            refreshCapture(force: true)
            return
        }
        let screen = review.thread
        var history = screen
        var unstitchedScreenTurns: Int?
        guard let incomingText = screen.incomingText else {
            captureNotice = String(localized: "Mark a message as theirs to suggest a reply.")
            return
        }
        guard begin(pasted: true) != nil else { return }
        guard preferences.liveRepliesAvailable else {
            chat.error = AIClient.connectionHint
            return
        }
        var selected: SavedChat?
        var recovery: ChatCaptureInbox.Recheck?
        do {
            if let archiveID {
                guard let attachment = captureAttachment, attachment.chat.id == archiveID,
                      try savedChatStore.load(id: archiveID) == attachment.chat else {
                    captureAttachment = nil
                    throw TranslateIssue("This saved chat changed. Add it again to review the update.")
                }
                selected = attachment.chat
            }
            let newChat = keep && selected == nil ? review.conversationToKeep() : nil
            // Keep a revision-bound copy of the included screenshot lines only.
            // A failed save can restore it, and using history once can be undone
            // without putting that person's history or examples in the inbox.
            guard let correction = try ChatCaptureInbox.consumeForReply(original, now: now) else {
                captureReview = nil
                captureAttachment = nil
                captureNotice = String(localized: "This screenshot changed or expired. Review a fresh capture.")
                refreshCapture(force: true)
                return
            }
            recovery = correction
            captureReview = nil
            captureAttachment = nil
            waitingCapture = nil
            captureNotice = nil
            latestIncoming = nil
            incoming.reset()
            if let newChat {
                guard try savedChatStore.save(newChat) else {
                    throw TranslateIssue("This screenshot was already saved. Your saved copy hasn’t changed.")
                }
                selected = newChat
                captureHistoryName = newChat.name
                captureNotice = String(localized: "Saved for next time.")
            } else if let archive = selected {
                let continuation = CaptureContinuation.build(archive: archive.thread, capture: review)
                history = continuation.thread
                captureHistoryName = archive.name
                switch continuation.outcome {
                case .extended(let added) where keep:
                    let updated = try savedChatStore.continueChat(id: archive.id, with: review, expected: archive)
                    selected = updated.chat
                    if let index = savedChats.firstIndex(where: { $0.id == archive.id }) {
                        savedChats[index] = updated.chat
                    }
                    captureNotice = added == 1 ? String(localized: "Saved 1 new message.") : String(localized: "Saved \(added) new messages.")
                case .extended:
                    captureNotice = String(localized: "Used once. Your saved chat hasn’t changed.")
                case .alreadyIncluded:
                    captureNotice = String(localized: "These messages are already in the saved chat.")
                case .noReliableOverlap where review.needsQuestion:
                    // A name match cannot make an old question the one they
                    // just answered. Ask for the missing exchange locally.
                    history = screen
                    selected = nil
                    captureHistoryName = nil
                case .noReliableOverlap:
                    unstitchedScreenTurns = screen.turns.count
                    captureNotice = String(localized: "Combined the messages for this reply only.")
                }
            }
            confirmedChat = selected
            if let savedAuto = selected?.autoTranslate, savedAuto != preferences.primary {
                enableAutoTranslate(to: savedAuto, in: anchor?.document ?? draftAnchor?.document ?? document, persist: false)
            }
            contextStarted = Date()
            if let selected, CaptureContinuation.hasUniqueName(selected, among: savedChats) {
                preferredChat = selected
            } else {
                preferredChat = nil
            }
            replyAnchorText = incomingText
            savedChatID = selected?.id
            var receipt = review
            receipt.lines.removeAll()
            recheck = keep ? nil : correction
            captureReply = receipt
            chatLanguage = LanguageDetector.containsArabizi(incomingText) ? nil : history.languageForReply
            chat.reply(to: nil, using: history, with: preferences, unstitchedScreenTurns: unstitchedScreenTurns,
                       reviewedScreen: screen, savedChat: selected)
            if chat.replyContext?.mixed == true { chatLanguage = nil }
            showReplyMeaning(incomingText)
            showsInlineReplies = true
            reviewing = chat.coachError == Self.missingQuestion
        } catch {
            guard let recovery else {
                captureNotice = error.localizedDescription
                return
            }
            // Do not retry the write or request a reply on the user's behalf.
            // The empty slot must still be ours, even if a newer share was discarded.
            guard profileIsCurrent(), owner?.hasFullAccess == true else { return }
            let restored = (try? recovery.reopen()) == true
            refreshCapture(force: true)
            if restored, waitingCapture?.id == id {
                openCaptureReview()
                guard captureReview?.id == id else { return }
                loadSavedChats()
                captureNotice = error.localizedDescription + String(localized: " You can still use the screenshot once.")
            } else if waitingCapture == nil {
                captureNotice = String(localized: "Couldn’t save this screenshot. Share it again to try another reply.")
            }
        }
    }

    func recheckScreenshot(id: UUID) {
        sync()
        refreshCapture(force: true)
        guard reviewing, replying, !editing, placement == nil, !hasWaitingCapture,
              owner?.hasFullAccess == true, let anchor, anchor == capture(),
              let recheck, recheck.id == id, let originalID = captureReply?.id,
              canReuseMessage() else { return }
        do {
            guard try recheck.reopen() else {
                clearCapturedResult(String(localized: "This screenshot is no longer available. Share it again to review it."))
                refreshCapture(force: true)
                return
            }
            // Use the ordinary manual review path, including cancellation of
            // pending replies and translation. A newer handoff takes priority.
            refreshCapture(force: true)
            if waitingCapture?.id == originalID { openCaptureReview() }
        } catch {
            if profileIsCurrent() { captureNotice = error.localizedDescription }
        }
    }

    private func expireCaptureResult(now: Date = Date()) {
        guard let receipt = captureReply, !receipt.isFresh(now: now) else { return }
        clearCapturedResult(String(localized: "The captured reply expired. Capture the chat again."))
    }

    private func clearCapturedResult(_ notice: String) {
        placement = nil
        clearAssist()
        savedChatID = nil
        captureReply = nil
        replyInput = nil
        replyAnchorText = nil
        captureHistoryName = nil
        showsInlineReplies = false
        chatLanguage = nil
        incoming.reset()
        guidanceRequested = false
        chat.reset()
        captureNotice = notice
    }

    func loadSavedChats() {
        guard profileIsCurrent() else { return }
        guard owner?.hasFullAccess == true else {
            savedChatsError = String(localized: "Turn on Allow Full Access to use saved chats.")
            return
        }
        do {
            savedChats = try savedChatStore.list()
            if let preferredChat, !savedChats.contains(preferredChat) ||
                !CaptureContinuation.hasUniqueName(preferredChat, among: savedChats) {
                self.preferredChat = nil
            }
            savedChatsError = nil
        } catch { savedChatsError = error.localizedDescription }
    }

    func reply(to text: String? = nil, savedChat id: UUID? = nil) {
        reply(to: text, savedChat: id, approved: false)
    }

    // A name-only shortcut can become ambiguous between drawing the row
    // and tapping it. An explicit choice from disambiguated rows remains valid.
    private func validateChatChoice(_ preview: SavedChat, shownChatIDs: Set<UUID>? = nil) throws {
        let shown = shownChatIDs ?? Set(savedChats.map(\.id))
        let current = try savedChatStore.list()
        savedChats = current
        guard current.contains(preview),
              CaptureContinuation.hasUniqueName(preview, among: current.filter { !shown.contains($0.id) }) else {
            preferredChat = nil
            throw TranslateIssue("Saved chats changed. Check the conversation and choose it again.")
        }
    }

    private func reply(to text: String?, savedChat id: UUID?, approved: Bool, shownChatIDs: Set<UUID>? = nil) {
        guard profileIsCurrent() else { return }
        sync()
        // A system paste callback may arrive after the compose field changed.
        guard reviewing, pasteReview == nil, text != nil || canReuseMessage() else { return }
        let preview = savedChats.first { $0.id == id } ?? preferredChat.flatMap { $0.id == id ? $0 : nil }
        guard id == nil || preview != nil else { return }
        if let text, !approved, needsPasteReview(text, recipient: preview) { return }
        if !replying { openReply() }
        guard replying, captureReview == nil, begin(pasted: true) != nil else { return }
        followUp = nil
        captureReply = nil
        replyAnchorText = nil
        captureHistoryName = nil
        captureNotice = nil
        if let text {
            if clipboard.contains(pasteboardTypes: [KeyboardPracticeSample.marker]) {
                receiveIncoming(text)
                return
            }
            let latest = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !latest.isEmpty else { return }
            // This paste is for one reply. Closing the panel must not
            // restore a previous copy alongside the newly chosen chat.
            latestIncoming = nil
            replyInput = latest
            markClipboardHandled()
        }
        clearUndo()
        clearReplyEdit()
        contextStarted = Date()
        confirmedChat = nil
        savedChatID = id
        savedChatName = preview?.name
        guard (replyInput?.count ?? 0) <= 6_000 else {
            chat.coachError = String(localized: "Paste a message up to 6,000 characters.")
            return
        }
        guard let selected = preview else {
            guard let replyInput else { return }
            preferredChat = nil
            chatLanguage = LanguageDetector.confidentLanguage(in: replyInput)
            replyAnchorText = replyInput
            chat.reply(to: replyInput, with: preferences)
            showReplyMeaning(replyInput)
            return
        }
        do {
            try validateChatChoice(selected, shownChatIDs: shownChatIDs)
            savedChatName = selected.name
            confirmedChat = selected
            if let savedAuto = selected.autoTranslate, savedAuto != preferences.primary {
                enableAutoTranslate(to: savedAuto, in: anchor?.document ?? draftAnchor?.document ?? document, persist: false)
            }
            // A paste supplies context once. It is not consent to extend the archive.
            let current = selected
            chatLanguage = replyInput.flatMap { LanguageDetector.confidentLanguage(in: $0) } ?? current.thread.languageForReply
            preferredChat = CaptureContinuation.hasUniqueName(current, among: savedChats) ? current : nil
            replyAnchorText = replyInput ?? current.thread.incomingText
            chat.reply(to: replyInput, using: current.thread, with: preferences, savedChat: current)
            if let replyAnchorText {
                if LanguageDetector.containsArabizi(replyAnchorText) { chatLanguage = nil }
                showReplyMeaning(replyAnchorText)
            }
        } catch {
            savedChatID = nil
            savedChatName = nil
            preferredChat = nil
            chat.coachError = error.localizedDescription
        }
    }

    // An isolated "yeah" doesn't identify a conversation. A user can supply
    // just their own previous question, without choosing or creating a chat.
    func supplyQuestion(_ text: String, for answer: String) {
        sync()
        refreshCapture(force: true)
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard reviewing, replying, !editing, !hasWaitingCapture, captureReview == nil,
              chat.coachError == Self.missingQuestion, replyInput == answer,
              !question.isEmpty, question.unicodeScalars.count <= 600,
              let anchor, anchor == capture(), canReuseMessage(), begin(pasted: true) != nil else { return }
        guard preferences.liveRepliesAvailable else {
            chat.error = AIClient.connectionHint
            return
        }
        let language = LanguageDetector.confidentLanguage(in: question)
        var exchange = ChatThread()
        exchange.add(.me, question, language: language)
        exchange.add(.them, answer, language: language)
        chatLanguage = language
        replyAnchorText = answer
        contextStarted = Date()
        preferredChat = nil
        confirmedChat = nil
        savedChatID = nil
        savedChatName = nil
        showsInlineReplies = true
        reviewing = false
        chat.reply(to: nil, using: exchange, with: preferences)
    }

    func refineReply(_ direction: String) {
        sync()
        refreshCapture(force: true)
        guard reviewing, replying, !editing, owner?.hasFullAccess == true, !hasWaitingCapture,
              let anchor, anchor == capture(), chat.practice == nil, !chat.thinking, canReuseMessage() else { return }
        followUp = nil
        guidanceRequested = false
        chat.refine(direction)
    }

    func restoreReplies(_ id: UUID) {
        sync()
        refreshCapture(force: true)
        guard reviewing, replying, !editing, owner?.hasFullAccess == true, !hasWaitingCapture,
              owner?.textDocumentProxy.isSecureTextEntry != true,
              let anchor, anchor == capture(), placement == nil, canReuseMessage() else { return }
        chat.restoreReplies(id)
    }

    func retry(_ id: UUID) {
        guard isVisible, chat.replyFailureID == id, !chat.isBusy, !chat.retryBlocked,
              chat.error != nil || chat.coachError != nil else { return }
        sync()
        refreshCapture(force: true)
        guard !editing, owner?.hasFullAccess == true, !hasWaitingCapture, placement == nil,
              let anchor, anchor == capture(), !expireContext(verifySaved: true),
              chat.replyFailureID == id, canReuseMessage() else { return }
        if guidanceRequested { requestGuidance(); return }
        if chat.canRetry { chat.retryApprovedContext(); return }
        if capturedReplyTitle != nil { return }
        if reviewing && replying { reply(savedChat: savedChatID) }
        else { suggestReply() }
    }

    func applyInline(_ suggestion: Suggestion, captureID: UUID?) {
        guard showsInlineReplies, chat.coaching?.replies.contains(suggestion) == true else { return }
        chooseReply(suggestion.reply, captureID: captureID)
    }

    private func isCurrentReply(_ value: String, captureID: UUID?) -> Bool {
        guard !editing, !value.isEmpty, owner?.hasFullAccess == true,
              owner?.textDocumentProxy.isSecureTextEntry != true else { return false }
        // A screenshot can arrive after the suggestion was drawn, before the next timer tick.
        refreshCapture(force: true)
        return !hasWaitingCapture && captureID == captureReply?.id &&
            (showsInlineReplies || (reviewing && replying)) &&
            chat.coaching?.replies.contains(where: { $0.reply == value || $0.meaning == value }) == true &&
            canReuseMessage()
    }

    func chooseReply(_ value: String, captureID: UUID?) {
        guard placement == nil, isCurrentReply(value, captureID: captureID) else { return }
        guard let current = capture(), current == anchor else {
            chat.error = String(localized: "The draft changed. Go back to the keyboard and choose a reply again.")
            return
        }
        let occupied = !(current.before ?? "").isEmpty || !(current.after ?? "").isEmpty ||
            owner?.textDocumentProxy.hasText == true
        guard occupied, !current.hasSelection else {
            apply(value, captureID: captureID)
            return
        }
        placement = ReplyPlacement(field: current, reply: value, captureID: captureID)
        reviewing = true
    }

    func cancelPlacement() {
        placement = nil
    }

    func confirmPlacement(id: UUID, replace: Bool) {
        sync()
        guard reviewing, let choice = placement, choice.id == id, choice.field == anchor,
              choice.field == capture(), !replace || choice.canReplace,
              isCurrentReply(choice.reply, captureID: choice.captureID), placement?.id == id else { return }
        placement = nil
        apply(choice.reply, captureID: choice.captureID, replacing: replace, addition: replace ? nil : choice)
    }

    private func validateInsertion(anchor: DraftExcerpt, captureID: UUID?, isReply: Bool) throws {
        guard self.anchor == anchor, profileIsCurrent(), !expireContext(verifySaved: true) else {
            throw CancellationError()
        }
        guard owner?.hasFullAccess == true, owner?.textDocumentProxy.isSecureTextEntry != true else {
            close()
            clearAssist()
            throw CancellationError()
        }
        expireCaptureResult()
        guard captureID == captureReply?.id else { throw CancellationError() }
        if let fresh = try ChatCaptureInbox.latest() {
            updateCaptureAvailability(fresh)
            throw CancellationError()
        }
        guard (!isReply && manualDraftPreview) || canReuseMessage() else { throw CancellationError() }
    }

    /// Only confirmed replacements may erase the excerpt shown in the review.
    private func apply(_ suggestion: String, captureID: UUID? = nil, replacing: Bool = false,
                       addition: ReplyPlacement? = nil) {
        // Undo owns the entire insertion. Edit evidence owns only the
        // suggestion, excluding the draft and spaces added by placement.
        let value = addition?.insertion ?? suggestion
        guard profileIsCurrent(), !expireContext(verifySaved: true), captureID == captureReply?.id else { return }
        guard !editing, let anchor, let current = capture(), let proxy = owner?.textDocumentProxy else { return }
        let isReply = showsInlineReplies || (reviewing && replying)
        do {
            let count = try anchor.deletionsBeforeInsert(current: current, pasted: pasted && !replacing)
            let original = current.selected ?? ""
            let erased = count > 0 ? anchor.source : ""
            let prefix = String((current.before ?? "").dropLast(erased.count))
            let source: EditMemory.Source = isReply ? .reply : (polishing ? .polish : .translation)
            let language = isReply ? chat.replyLanguage : (outgoing.direction?.to ?? preferences.primary)
            // Capture the same scope used for suggestions before closing the
            // panel. A short edit may have too few words to detect it again.
            let mixed = isReply ? chat.replyContext?.mixed == true
                                : (polishing && LanguageDetector.usesArabiziSpelling(anchor.source))
            let eligible = isReply ? chat.coaching?.replies.contains(where: { $0.reply == suggestion }) == true
                                   : outgoing.finished && outgoing.translation == value
            let grant = editGrant
            let receipt = UndoEdit(document: current.document, expectedBefore: prefix + value, after: current.after,
                                   inserted: value, original: erased.isEmpty ? original : erased,
                                   copyVersion: preferences.suggestsRepliesAutomatically ? clipboard.changeCount : nil)
            performEdit {
                // The edit runs on the next turn of the main actor. Recheck
                // before the first deletion, including an explicit replacement.
                guard self.capture() == current else {
                    self.close()
                    self.clearAssist()
                    return
                }
                let revision = self.profileRevision
                let validate = {
                    try self.validateInsertion(anchor: anchor, captureID: captureID, isReply: isReply)
                }
                try validate()
                self.clearUndo()
                let gap = try await TextEdit.erase(erased, from: current, read: self.capture, backspace: proxy.deleteBackward,
                    restore: { original in
                        guard self.profileRevision == revision, proxy.isSecureTextEntry != true else { return }
                        proxy.insertText(original)
                    }, validateReplacement: validate)
                self.clearReplyEdit()
                proxy.insertText(value)
                let observed = try await self.observeInsertion(after: gap)
                guard self.profileRevision == revision, self.profileIsCurrent() else { return }
                guard let confirmed = observed, confirmed != gap, receipt.matches(confirmed) else {
                    self.reportInsertionIssue(observed, gap: gap, removed: erased, copyVersion: receipt.copyVersion)
                    return
                }
                if isReply, self.chat.coaching?.replies.contains(where: { $0.reply == value }) == true {
                    self.replyEdit = ReplyEdit(chatID: self.savedChatID, name: self.captureHistoryName ?? self.savedChatName,
                                               field: current, suggestion: value)
                }
                if current.hasSelection { self.clearAssist() }
                if isReply {
                    self.chat.recordInsertion()
                    self.latestIncoming = nil
                    self.incoming.reset()
                }
                self.close()
                self.undoEdit = receipt
                self.undoAnchor = confirmed
                self.endTracking()
                if eligible, grant == self.editGrant, let owner = self.styleOwner,
                   receipt.expectedBefore == confirmed.before, EditMemory.safe(suggestion) {
                    let metric = LocalMetrics.EditTracker()
                    guard metric != nil || grant != nil else { return }
                    self.tracked = ObservedInsertion(permission: grant, metric: metric, owner: owner, source: source,
                        language: language, mixed: mixed, before: suggestion, prefix: prefix + (addition?.leadingSpace ?? ""),
                        suffix: (addition?.trailingSpace ?? "") + (current.after ?? ""), field: confirmed)
                }
            }
        } catch { chat.error = error.localizedDescription }
    }

    private func clearReplyEdit() {
        replyEdit = nil
        wordingCandidate = nil
        canRemember = false
        remembered = nil
        wordingError = nil
    }

    private func withWordingOwner<T>(_ action: () throws -> T) throws -> T {
        #if NEXTBUBBLE_HOSTED
        guard let profile else { throw TranslateIssue("Choose the chat again.") }
        return try profile.withCurrent(action)
        #else
        return try action()
        #endif
    }

    func rememberWording() {
        guard profileIsCurrent(), !editing, remembered == nil else { return }
        guard owner?.hasFullAccess == true, selectionFieldAllowed() else { clearReplyEdit(); return }
        guard canRemember, !reviewing, !showsInlineReplies,
              !expireContext(verifySaved: true) else { return }
        do {
            // Validate the handoff and clipboard without reading the next copy.
            // A storage error must leave the draft local.
            if let latest = try ChatCaptureInbox.latest() {
                updateCaptureAvailability(latest)
                return
            }
            guard !hasWaitingCapture, !readingClipboard,
                  !preferences.suggestsRepliesAutomatically || !hasUnprocessedCopy,
                  let edit = replyEdit, let expected = confirmedChat, edit.chatID == expected.id,
                  let text = wordingCandidate, let field = capture(), edit.editedText(field) == text
            else { clearReplyEdit(); return }
            let example = SavedChat.Wording(id: UUID(), text: try VoiceLearning.checkedWording(text))
            let saved = try withWordingOwner { try savedChatStore.rememberEdit(example, in: expected) }
            confirmedChat = saved.chat
            if preferredChat?.id == saved.chat.id { preferredChat = saved.chat }
            remembered = saved.undo
            canRemember = false
            wordingError = nil
        } catch let issue as TranslateIssue {
            wordingError = issue.localizedDescription
        } catch { wordingError = String(localized: "Couldn’t save wording") }
    }

    func forgetRemembered() {
        guard profileIsCurrent() else { return }
        guard owner?.hasFullAccess == true, let remembered else { return }
        do {
            let updated = try withWordingOwner { try savedChatStore.undoRemember(remembered) }
            // Removing our own example is safe after a concurrent edit. Do
            // not silently adopt new history or the other editor's wording.
            var expected = confirmedChat
            expected?.undoRemember(remembered)
            guard expected == updated else {
                clearAssist()
                close()
                clipboardNotice = String(localized: "Saved chat changed. Choose it again.")
                return
            }
            confirmedChat = updated
            if preferredChat?.id == updated.id { preferredChat = updated }
            self.remembered = nil
            wordingError = nil
            sync()
        } catch { wordingError = String(localized: "Couldn’t undo save") }
    }

    // A replacement may be refused even after the host accepted every
    // deletion. Keep a short-lived, local recovery action for that exact gap.
    struct InsertionIssue {
        let id = UUID()
        fileprivate let started = ContinuousClock.now
        fileprivate let field: DraftExcerpt
        fileprivate let original: String?
        fileprivate let copyVersion: Int?
        var canRestore: Bool { original != nil }
    }
    @Published private(set) var insertionIssue: InsertionIssue?

    private func clearUndo() {
        undoEdit = nil
        undoAnchor = nil
        chat.discardInsertion()
    }

    private func checkInsertionIssue(_ field: DraftExcerpt?) {
        guard let issue = insertionIssue else { return }
        if issue.field != field || owner?.hasFullAccess != true ||
            owner?.textDocumentProxy.isSecureTextEntry == true ||
            issue.started.duration(to: .now) >= .seconds(30) {
            insertionIssue = nil
        }
    }

    func dismissInsertionIssue() { insertionIssue = nil }

    // Undo and Restore can both put private text back into the composer.
    // Recheck before writing even if a different chat has the same draft.
    private func canRestoreHere(since copyVersion: Int?) -> Bool {
        guard !hasWaitingCapture, !readingClipboard, !expireContext(verifySaved: true) else { return false }
        do {
            if let fresh = try ChatCaptureInbox.latest() {
                updateCaptureAvailability(fresh)
                return false
            }
        } catch { return false }
        // A copy already present when the user explicitly accepted Polish
        // or a selected-text edit predates the write. Only a newer one can
        // signal a handoff. Leave the pending copy untouched for the timer.
        return !preferences.suggestsRepliesAutomatically || automaticPastePaused ||
            copyVersion == clipboard.changeCount || !hasUnprocessedCopy
    }

    private func recovery(for id: UUID) -> InsertionIssue? {
        checkInsertionIssue(capture())
        guard let issue = insertionIssue, issue.id == id else { return nil }
        guard canRestoreHere(since: issue.copyVersion) else {
            insertionIssue = nil
            return nil
        }
        return issue
    }

    func restoreDraft(_ id: UUID) {
        guard profileIsCurrent(), !editing else { return }
        guard let issue = recovery(for: id), let original = issue.original,
              let proxy = owner?.textDocumentProxy else { return }
        // Never repeat an unconfirmed write on a timer. Only this tap may
        // put the deleted excerpt back, without deleting anything else.
        performEdit {
            guard self.recovery(for: id) != nil else { return }
            self.insertionIssue = nil
            try await self.writeOriginal(original, to: issue.field, using: proxy, copyVersion: issue.copyVersion)
        }
    }

    /// UITextDocumentProxy reports no status from insertText. Some hosts
    /// update their visible text on a later turn. The common path is one read.
    private func observeInsertion(after field: DraftExcerpt) async throws -> DraftExcerpt? {
        for attempt in 0...16 {
            try Task.checkCancellation()
            guard let observed = capture(), observed.document == field.document,
                  owner?.hasFullAccess == true, owner?.textDocumentProxy.isSecureTextEntry != true
            else { return nil }
            if observed != field || attempt == 16 { return observed }
            try await Task.sleep(for: .milliseconds(5))
        }
        return nil
    }

    private func reportInsertionIssue(_ observed: DraftExcerpt?, gap: DraftExcerpt, removed: String, copyVersion: Int?) {
        close()
        clearAssist()
        guard let observed, observed == capture(), profileIsCurrent(),
              owner?.hasFullAccess == true, owner?.textDocumentProxy.isSecureTextEntry != true else { return }
        let recoverable = observed == gap && !gap.hasSelection && !removed.isEmpty
        insertionIssue = InsertionIssue(field: observed, original: recoverable ? removed : nil, copyVersion: copyVersion)
    }

    private func writeOriginal(_ original: String, to gap: DraftExcerpt, using proxy: UITextDocumentProxy,
                               copyVersion: Int?) async throws {
        guard !original.isEmpty else { return }
        let receipt = UndoEdit(document: gap.document, expectedBefore: (gap.before ?? "") + original,
                               after: gap.after, inserted: original, original: "", copyVersion: copyVersion)
        proxy.insertText(original)
        let observed = try await observeInsertion(after: gap)
        if observed == gap || observed.map(receipt.matches) != true {
            reportInsertionIssue(observed, gap: gap, removed: original, copyVersion: copyVersion)
        }
    }

    func undo() {
        guard profileIsCurrent(), !editing, let receipt = undoEdit,
              let field = undoAnchor, let proxy = owner?.textDocumentProxy else { return }
        guard owner?.hasFullAccess == true, proxy.isSecureTextEntry != true,
              field == capture(), receipt.matches(field), canRestoreHere(since: receipt.copyVersion) else {
            clearUndo()
            return
        }
        performEdit {
            guard self.undoAnchor == field, self.capture() == field,
                  self.owner?.hasFullAccess == true, proxy.isSecureTextEntry != true,
                  self.canRestoreHere(since: receipt.copyVersion) else {
                self.clearUndo()
                return
            }
            self.clearUndo()
            if self.autoTranslateTarget != nil && receipt.original.hasVisibleText {
                self.autoTranslateSuppressedDraft = receipt.original
            }
            let revision = self.profileRevision
            let gap = try await TextEdit.erase(receipt.inserted, from: field, read: self.capture,
                backspace: proxy.deleteBackward, restore: { original in
                    guard self.profileRevision == revision, proxy.isSecureTextEntry != true else { return }
                    proxy.insertText(original)
                }, validateReplacement: {
                    guard self.profileRevision == revision, self.profileIsCurrent(),
                          self.owner?.hasFullAccess == true, proxy.isSecureTextEntry != true,
                          self.canRestoreHere(since: receipt.copyVersion) else {
                        throw CancellationError()
                    }
                })
            self.clearReplyEdit()
            self.close()
            try await self.writeOriginal(receipt.original, to: gap, using: proxy, copyVersion: receipt.copyVersion)
        }
    }

    private func performEdit(_ operation: @escaping @MainActor () async throws -> Void) {
        editing = true
        editTask = Task {
            defer {
                editing = false
                if !Task.isCancelled {
                    // Insertion and Undo are not fresh typing. Invalidate the
                    // preview without automatically translating the result.
                    draftAnchor = nil
                    sync()
                }
            }
            guard !Task.isCancelled, profileIsCurrent() else { return }
            do { try await operation() }
            catch is CancellationError { return }
            catch { if !Task.isCancelled { reviewing = true; chat.error = error.localizedDescription } }
        }
    }

    func appear() {
        isVisible = true
        #if NEXTBUBBLE_HOSTED
        profile = currentProfile()
        #endif
        close()
        refreshPreferences()
        if owner?.hasFullAccess == true { KeyboardSetupCheck.recordKeyboardAvailable() }
        sync()
        refreshCapture(force: true)
    }

    func disappear() {
        if let tracked, capture() == tracked.field { saveTrackedEdit() }
        isVisible = false
        clearSession()
    }

    private func clearSession() {
        endTracking()
        editGrant = nil
        stopObservingDraft()
        styleGrant = nil
        styleOwner = nil
        profileRevision &+= 1
        chat.discardInsertion()
        automaticPastePaused = false
        clipboardNotice = nil
        correction = .init()
        editTask?.cancel()
        pendingKeys.removeAll()
        correctingDocument = nil
        editing = false
        undoEdit = nil
        undoAnchor = nil
        document = nil
        clearReplyEdit()
        preferredChat = nil
        clearAssist()
        waitingCapture = nil
        close()
        preferences = Preferences()
    }

    func refreshPreferences() {
        guard isVisible, profileIsCurrent() else { return }
        refreshStyleGrant()
        let current = (try? Vault.load()) ?? Preferences()
        if current.primary != preferences.primary || current.partner != preferences.partner {
            // Invalidate the old language's work, including any result still
            // streaming or waiting behind a paste prompt. Leave the host text
            // and any unconsumed shared screenshot untouched.
            profileRevision &+= 1
            close()
            clearAssist()
            correction = .init()
            clipboardNotice = nil
            preferences = current
            sync()
        } else if current != preferences {
            preferences = current
        }
        if !current.suggestsRepliesAutomatically {
            clipboardNotice = nil
            automaticPastePaused = false
        }
    }

    // The screenshot timer runs less often than the clipboard timer. A share
    // can arrive before iOS asks to paste or while the prompt is on screen.
    // Even an immediately consumed share supersedes the older copy.
    private func copyStillCurrent(_ version: Int) -> Bool {
        guard isVisible, !hasWaitingCapture, captureReview == nil,
              UserDefaults.standard.object(forKey: Self.clipboardVersionKey) as? Int != version else { return false }
        do {
            guard let screen = try ChatCaptureInbox.latest() else { return true }
            updateCaptureAvailability(screen)
        } catch {
            // Leave the copy pending for the next poll if the inbox is unavailable.
        }
        return false
    }

    /// Only read once the host has an insertion point. It can be missing while the
    /// keyboard animates in or the user dismisses a message's Copy menu.
    func openClipboardIfEnabled(read: (UIPasteboard) -> String? = { $0.string }) {
        guard !readingClipboard, !automaticPastePaused, !editing, !hasWaitingCapture, captureReview == nil,
              preferences.suggestsRepliesAutomatically, owner?.hasFullAccess == true else { return }
        // A new copy must not replace a question, direction or selection mid-review.
        guard !reviewing, !manualDraftPreview, pasteReview == nil, capture()?.hasSelection != true else { return }
        let revision = profileRevision
        let board = clipboard
        let version = board.changeCount
        // First observation, before paste permission. iOS supplies no copy timestamp.
        let observed = ContinuousClock.now
        guard version != preferences.clipboardOptInChangeCount,
              UserDefaults.standard.object(forKey: Self.clipboardVersionKey) as? Int != version,
              board.hasStrings, let field = capture() else { return }
        refreshPreferences()
        guard revision == profileRevision, preferences.suggestsRepliesAutomatically, let baseline = preferences.clipboardOptInChangeCount,
              version != baseline else { return }
        // A group draft copied from the companion is outgoing text, never a new message.
        if board.contains(pasteboardTypes: [KeyboardPracticeSample.draftMarker]) {
            skipCopy(version, notice: String(localized: "Group draft copied. Paste it in your chat."))
            return
        }
        let practice = board.contains(pasteboardTypes: [KeyboardPracticeSample.marker])
        guard practice || canReadAutomaticCopy(version) else { return }
        // The system paste prompt can run the event loop and re-enter the timer.
        guard copyStillCurrent(version) else { return }
        readingClipboard = true
        defer { readingClipboard = false }
        let value = read(board)
        // disappear() clears preferences. Don't reload them for a dismissed keyboard.
        guard preferences.suggestsRepliesAutomatically, owner?.hasFullAccess == true,
              board.changeCount == version, !hasWaitingCapture, captureReview == nil else { return }
        refreshPreferences()
        guard revision == profileRevision, preferences.suggestsRepliesAutomatically, preferences.clipboardOptInChangeCount == baseline,
              copyStillCurrent(version) else { return }
        guard practice || canReadAutomaticCopy(version) else { return }
        guard let value else {
            if practice { KeyboardSetupCheck.invalidateAutomaticSample() }
            skipCopy(version, notice: String(localized: "Can’t read this copy. Tap Paste or allow paste in Settings."))
            automaticPastePaused = true
            return
        }
        guard ClipboardFilter.allows(value) else {
            skipCopy(version, notice: String(localized: "Skipped for privacy. Check the text before pasting."))
            return
        }
        // The user can also open review or select text during the paste prompt.
        guard !reviewing, !manualDraftPreview, capture()?.hasSelection != true else { return }
        guard !editing, capture()?.document == field.document else {
            skipCopy(version, notice: String(localized: "Text field changed. Tap Paste to use this copy."))
            return
        }
        receiveIncoming(value, automaticVersion: version, copyObserved: observed)
    }

    private static let clipboardVersionKey = "lastAutomaticPasteboardVersion"

    // Check on both sides of the system paste prompt. Mark blocked copies
    // handled so restoring access cannot upload text copied while inactive.
    private func canReadAutomaticCopy(_ version: Int) -> Bool {
        guard preferences.automaticHelpAvailable else {
            let notice = preferences.liveRepliesAvailable
                ? NSLocalizedString("Check AI access in NextBubble.", tableName: "Shared", comment: "")
                : AIClient.connectionHint
            skipCopy(version, notice: notice)
            return false
        }
        return true
    }

    private func skipCopy(_ version: Int, notice: String) {
        markClipboardHandled(version: version)
        if !reviewing {
            close()
            clearAssist()
        }
        clipboardNotice = notice
    }

    private func markClipboardHandled(version: Int? = nil) {
        if undoEdit != nil { clearUndo() }
        clipboardNotice = nil
        if version == nil { automaticPastePaused = false }
        guard preferences.clipboardOptInChangeCount != nil else { return }
        UserDefaults.standard.set(version ?? clipboard.changeCount, forKey: Self.clipboardVersionKey)
    }
}

/// Let UIKit handle the user's keyboard sound preference. Key presses
/// already call playInputClick, which requires an opted-in input view.
private final class KeyboardInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}

final class KeyboardViewController: UIInputViewController {
    override func loadView() {
        inputView = KeyboardInputView(frame:.zero, inputViewStyle:.default)
    }

    private let state = KeyboardState()
    private var height: NSLayoutConstraint?
    private var keyboardTimer: AnyCancellable?
    private var panelWatch: AnyCancellable?
    private var hostWatch: AnyCancellable?

    /// Keep a normal typing height and leave the chat visible when the conversation panel opens.
    enum Heights {
        // The system supplies the globe/dictation area below the extension.
        static let typing: CGFloat = 48 + 4 * 56
        static let replies: CGFloat = 52
        static let panel: CGFloat = 380
        static let typingLandscape: CGFloat = 205
        static let repliesLandscape: CGFloat = 48
        static let panelLandscape: CGFloat = 230

        @MainActor static func height(for state: KeyboardState, compact: Bool) -> CGFloat {
            let keys = compact ? typingLandscape : typing
            if state.placement != nil { return keys }
            if state.reviewing {
                if compact { return panelLandscape }
                if let review = state.pasteReview, review.selectionID != nil, review.text.count <= 100 { return keys }
                // A short, single message fits the normal keyboard footprint.
                // Keep the taller review for editing, warnings and longer chats.
                if let screen = state.captureReview, screen.lines.count == 1,
                   let line = screen.lines.first, line.text.count <= 40, screen.sizeNotice == nil,
                   state.editingCaptureLineID == nil, state.captureAttachment == nil,
                   state.captureNotice == nil { return keys }
                return panel
            }
            return keys + (state.showsInlineReplies ? (compact ? repliesLandscape : replies) : 0)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        state.owner = self
        let child = UIHostingController(rootView: KeyboardSurface(state: state))
        addChild(child)
        child.view.translatesAutoresizingMaskIntoConstraints = false
        child.view.backgroundColor = .clear
        view.addSubview(child.view)
        NSLayoutConstraint.activate([
            child.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            child.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            child.view.topAnchor.constraint(equalTo: view.topAnchor),
            child.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        child.didMove(toParent: self)
        let constraint = view.heightAnchor.constraint(equalToConstant: Heights.typing)
        constraint.priority = .defaultHigh
        constraint.isActive = true
        height = constraint
        panelWatch = state.$reviewing.removeDuplicates()
            .combineLatest(state.$showsInlineReplies.removeDuplicates(),
                           state.$placement.map { $0 != nil }.removeDuplicates())
            .combineLatest(state.$captureReview, state.$editingCaptureLineID,
                           state.$captureAttachment.combineLatest(state.$captureNotice))
            .dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.resize(animated: true) }
    }

    private func resize(animated: Bool) {
        let compact = traitCollection.verticalSizeClass == .compact
        let target = Heights.height(for: state, compact: compact)
        guard height?.constant != target else { return }
        height?.constant = target
        if animated {
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
                self.view.superview?.layoutIfNeeded()
            }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        state.appear()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hostWatch = NotificationCenter.default.publisher(for: .NSExtensionHostDidBecomeActive)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.state.refreshPreferences() }
        // A paste prompt can dismiss the keyboard inside the first read.
        // Install both observers first so disappearance cancels them, and
        // run each tick on the main run loop without queuing a later Task.
        keyboardTimer = Timer.publish(every: 0.4, on: .main, in: .default)
            .autoconnect().sink { [weak self] _ in
                self?.state.refreshCapture()
                self?.state.openClipboardIfEnabled()
            }
        state.openClipboardIfEnabled()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let compact = traitCollection.verticalSizeClass == .compact
        if state.isCompact != compact { state.isCompact = compact }
        resize(animated: false)
    }

    override func textDidChange(_ textInput: UITextInput?) { state.sync() }
    override func selectionDidChange(_ textInput: UITextInput?) { state.sync() }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        hostWatch = nil
        keyboardTimer = nil
        state.disappear()
    }
}
