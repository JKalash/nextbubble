import Foundation
import NaturalLanguage

extension String {
    /// Match the service's visible-base check without modifying the original
    /// direction marks, combining characters or joiners in a real message.
    var hasVisibleText: Bool {
        unicodeScalars.contains { scalar in
            guard !scalar.properties.isDefaultIgnorableCodePoint, scalar.value != 0x2800 else { return false }
            switch scalar.properties.generalCategory {
            case .control, .format, .privateUse, .surrogate, .unassigned,
                 .nonspacingMark, .spacingMark, .enclosingMark,
                 .spaceSeparator, .lineSeparator, .paragraphSeparator:
                return false
            default:
                return true
            }
        }
    }
}

enum ChatLanguage: String, Codable, CaseIterable, Identifiable {
    case en, es, fr, it, pt, de
    var id: Self { self }

    var name: String {
        switch self {
        case .en: return "English"
        case .es: return "Spanish"
        case .fr: return "French"
        case .it: return "Italian"
        case .pt: return "Portuguese"
        case .de: return "German"
        }
    }

    // Keep name stable in provider instructions. UI labels follow the current locale.
    var displayName: String { Locale.current.localizedString(forLanguageCode: rawValue) ?? name }
    var code: String { rawValue.uppercased() }

    var nl: NLLanguage {
        switch self {
        case .en: return .english
        case .es: return .spanish
        case .fr: return .french
        case .it: return .italian
        case .pt: return .portuguese
        case .de: return .german
        }
    }
}

enum SpanishVariety: String, Codable, CaseIterable, Identifiable {
    case match, spain, mexico, latinAmerica
    var id: Self { self }

    var label: String {
        switch self {
        case .match: return "Match how they write"
        case .spain: return "Spain"
        case .mexico: return "Mexico"
        case .latinAmerica: return "Latin America (neutral)"
        }
    }

    var instruction: String {
        switch self {
        case .match: return "For Spanish, match the other person's regional variety and slang. If unclear, use everyday wording without local slang."
        case .spain: return "For Spanish, use casual Spanish from Spain."
        case .mexico: return "For Spanish, use casual Mexican Spanish."
        case .latinAmerica: return "For Spanish, use casual, neutral Latin American Spanish."
        }
    }
}

/// What you want out of a conversation. New use cases are new modes, not new code.
struct ChatMode: Codable, Equatable {
    var name: String
    var goal: String
    var style: String
    var rules: String
    var replyStyles: [String]
    /// For writing in my voice: which app and who I'm talking to (one of VoiceBank.shared?.relations).
    var app: String? = nil
    var talkingTo: String? = nil

    static let conversation = ChatMode(
        name: "Everyday conversation",
        goal: "Help me respond to the latest message in a way that fits the conversation.",
        style: "Natural, concise texting. Match my writing examples and use the tone the conversation calls for.",
        rules: "Keep the meaning and facts straight. Ask a short question if needed. Let me decide what to send.",
        replyStyles: ["Natural", "Warmer", "Direct"]
    )

    /// Always exactly three, padded from the default mode if needed.
    var threeStyles: [String] {
        let cleaned = replyStyles.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return Array((cleaned + Self.conversation.replyStyles).prefix(3))
    }
}

struct Preferences: Codable, Equatable {
    var primary: ChatLanguage {
        didSet { followsDeviceLanguage = false }
    }
    // nil denotes a legacy saved pair, which might have been customized.
    private(set) var followsDeviceLanguage: Bool?
    var partner: ChatLanguage
    var apiKey = ""
    /// Clipboard version at opt-in. Previously copied text is skipped.
    var clipboardOptInChangeCount: Int?
    var automaticTranslation: Bool?
    var automaticReplies: Bool?
    /// A separate opt-in. Screens shared before this date always require a tap.
    var automaticScreenshotsSince: Date?
    // Selecting text and copying it are separate authorizations.
    var automaticSelections: Bool?
    var previewDrafts: Bool?
    var model = Preferences.defaultModel
    var plannerModel = Preferences.defaultPlannerModel
    var spanish = SpanishVariety.match
    var aboutMe = ""
    /// Local first name for Try my Bubbleprint chat (from Apple Sign-In or edited locally; never sent to server).
    var displayName = ""
    /// Real messages I've sent, one per line. Reply ideas and translations copy this voice.
    var myTexts = ""
    var mode = ChatMode.conversation
    /// Legacy override for the separate planner and writer. Direct replies still use reasoning.
    var thinkFirst: Bool?

    static let defaultModel = "gpt-6-luna"
    static let defaultPlannerModel = "gpt-6.1-terra"
    /// Earlier default; it shuts down on 14 Jan 2027, so saved settings still using it move on.
    static let retiredModels = ["gpt-4.1-mini"]

    /// Respect the user's ordered language preferences, independent of region or keyboard layout.
    /// The second language is only a fallback for older direction-selection code.
    init() {
        self.init(preferredLanguages: Locale.preferredLanguages)
        followsDeviceLanguage = true
    }

    init(preferredLanguages: [String]) {
        let supported = preferredLanguages.compactMap { identifier -> ChatLanguage? in
            guard let code = Locale.Language(identifier: identifier).languageCode?.identifier else { return nil }
            return ChatLanguage(rawValue: code.lowercased())
        }
        let base = supported.first ?? .en
        primary = base
        partner = supported.first { $0 != base } ?? (base == .en ? .es : .en)
    }

    mutating func setExplanationLanguage(_ choice: ChatLanguage?, preferredLanguages: [String] = Locale.preferredLanguages) {
        let defaults = Preferences(preferredLanguages: preferredLanguages)
        primary = choice ?? defaults.primary
        partner = defaults.primary == primary ? defaults.partner : defaults.primary
        followsDeviceLanguage = choice == nil
    }

    // Only the explicit choice survives entering a new profile. No text, key or consent is copied.
    var newProfileLanguage: Preferences? {
        guard followsDeviceLanguage == false else { return nil }
        var result = Preferences()
        result.setExplanationLanguage(primary)
        return result
    }

    // Settings saved by older versions lack newer keys. Missing or unreadable values fall back to defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = Preferences()
        let savedPrimary = try? c.decode(ChatLanguage.self, forKey: .primary)
        let follows = try? c.decode(Bool.self, forKey: .followsDeviceLanguage)
        followsDeviceLanguage = savedPrimary == nil ? true : follows
        primary = follows == true ? base.primary : savedPrimary ?? base.primary
        partner = follows == true ? base.partner : (try? c.decode(ChatLanguage.self, forKey: .partner)) ?? base.partner
        apiKey = (try? c.decodeIfPresent(String.self, forKey: .apiKey)) ?? base.apiKey
        clipboardOptInChangeCount = (try? c.decodeIfPresent(Int.self, forKey: .clipboardOptInChangeCount)) ?? nil
        automaticTranslation = (try? c.decodeIfPresent(Bool.self, forKey: .automaticTranslation)) ?? nil
        automaticReplies = (try? c.decodeIfPresent(Bool.self, forKey: .automaticReplies)) ?? nil
        automaticSelections = try? c.decodeIfPresent(Bool.self, forKey: .automaticSelections)
        automaticScreenshotsSince = try? c.decodeIfPresent(Date.self, forKey: .automaticScreenshotsSince)
        previewDrafts = (try? c.decodeIfPresent(Bool.self, forKey: .previewDrafts)) ?? nil
        model = (try? c.decodeIfPresent(String.self, forKey: .model)) ?? base.model
        if Self.retiredModels.contains(model.trimmingCharacters(in: .whitespacesAndNewlines)) { model = Self.defaultModel }
        plannerModel = (try? c.decodeIfPresent(String.self, forKey: .plannerModel)) ?? base.plannerModel
        thinkFirst = (try? c.decodeIfPresent(Bool.self, forKey: .thinkFirst)) ?? nil
        // Upgrade the stock pair together. Never silently replace a custom writer or planner.
        if modelName == "gpt-5.4-mini", plannerModelName == "gpt-5.4", thinkFirst != true {
            model = Self.defaultModel
            plannerModel = Self.defaultPlannerModel
        }
        spanish = (try? c.decodeIfPresent(SpanishVariety.self, forKey: .spanish)) ?? base.spanish
        aboutMe = (try? c.decodeIfPresent(String.self, forKey: .aboutMe)) ?? base.aboutMe
        displayName = (try? c.decodeIfPresent(String.self, forKey: .displayName)) ?? base.displayName
        myTexts = (try? c.decodeIfPresent(String.self, forKey: .myTexts)) ?? base.myTexts
        #if NEXTBUBBLE_HOSTED
        // Never import a developer key, custom reply mode or private biography into the hosted flow.
        apiKey = ""
        aboutMe = ""
        mode = .conversation
        spanish = .match
        model = Self.defaultModel
        plannerModel = Self.defaultPlannerModel
        thinkFirst = nil
        #else
        let savedMode = (try? c.decodeIfPresent(ChatMode.self, forKey: .mode)) ?? base.mode
        // Retire the old built-in preset in saved settings.
        mode = savedMode.name == "Grindr – meet up" ? .conversation : savedMode
        #endif
        if primary == partner { partner = primary == .en ? .es : .en }
    }

    var pair: [ChatLanguage] { [primary, partner] }

    var translatesAutomatically: Bool { automaticTranslation ?? (clipboardOptInChangeCount != nil) }
    var suggestsRepliesAutomatically: Bool { automaticReplies == true }
    var plansReplies: Bool {
        thinkFirst ?? (modelName != Self.defaultModel || plannerModelName != Self.defaultPlannerModel)
    }

    mutating func setAutomaticReplies(_ enabled: Bool, pasteboardVersion: Int) {
        if enabled, !suggestsRepliesAutomatically || clipboardOptInChangeCount == nil {
            clipboardOptInChangeCount = pasteboardVersion
        } else if !enabled {
            clipboardOptInChangeCount = nil
            automaticScreenshotsSince = nil
            automaticSelections = nil
        }
        automaticReplies = enabled
        automaticTranslation = enabled
    }

    /// Automatic drafts use a language learned from this conversation, never the default second language.
    func automaticDraftDirection(for text: String, chatLanguage: ChatLanguage?) -> Direction? {
        guard let chatLanguage, chatLanguage != primary,
              let source = LanguageDetector.confidentLanguage(in: text), source != chatLanguage else { return nil }

        // A multilingual writer can draft in a third language. Avoid sending
        // brief guesses or obvious language switches automatically. Manual
        // translation is still available for those and longer exchanges.
        if source != primary, text.split(whereSeparator: { !$0.isLetter }).count < 3 { return nil }
        let clauses = text.split(whereSeparator: { $0.isNewline || ".,;:!?".contains($0) })
        if clauses.count > 1 {
            guard clauses.count <= 8 else { return nil }
            for clause in clauses where clause.filter(\.isLetter).count >= 6 {
                if let language = LanguageDetector.confidentLanguage(in: String(clause)), language != source {
                    return nil
                }
            }
        }
        return Direction(from: source, to: chatLanguage)
    }

    var modelName: String {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultModel : trimmed
    }

    var plannerModelName: String {
        let trimmed = plannerModel.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultPlannerModel : trimmed
    }

    /// Direction picked on the phone. `theirs` is the language the other person has been using.
    func direction(for text: String, origin: InputOrigin, theirs: ChatLanguage? = nil) -> Direction {
        let destination = theirs == primary ? partner : (theirs ?? partner)
        let fallback = origin == .incoming ? (theirs ?? primary) : primary
        let source = LanguageDetector.confidentLanguage(in: text)
            ?? LanguageDetector.detect(text, pair: [primary, destination], fallback: fallback)
        // An outgoing draft may use a third language. Prefer the current
        // conversation unless the draft is already written in that language.
        if origin == .writing, let theirs, theirs != primary, source != theirs {
            return Direction(from: source, to: theirs)
        }
        return Direction(from: source, to: source == primary ? destination : primary)
    }
}

struct Direction: Equatable {
    let from: ChatLanguage
    let to: ChatLanguage
    init(from: ChatLanguage, to: ChatLanguage) {
        self.from = from
        self.to = to
    }
}

/// Only copies marked by the companion app and matching a fixed sample can enter practice.
enum KeyboardPracticeSample: String, CaseIterable, Identifiable {
    case plans, spanish, cinema

    static let marker = "com.jkalash.nextbubble.practice"
    static let draftMarker = "com.jkalash.nextbubble.outgoing-draft"
    var id: String { rawValue }
    var message: String {
        switch self {
        case .cinema: "¿Te vienes al cine esta noche? 🎬"
        case .plans: "Still up for coffee tomorrow?"
        case .spanish: "¿te apetece quedar luego? sin compromiso"
        }
    }

    var coaching: Coaching {
        switch self {
        case .plans:
            Coaching(read: "They’re checking whether tomorrow still works.",
                     nextMove: "If you’re unsure, leave it open and ask for a time before committing.",
                     replies: [
                        Suggestion(style: "Check", reply: "let me check, what time?", meaning: ""),
                        Suggestion(style: "Interested", reply: "yeah would love to", meaning: ""),
                        Suggestion(style: "Decline", reply: "gonna pass this time, thanks tho", meaning: "")
                     ])
        case .cinema:
            Coaching(read: "Are you coming to the movies tonight?",
                     nextMove: "Check the time before deciding.",
                     replies: [
                        Suggestion(style: "Interested", reply: "me apunto! a qué hora? 🍿", meaning: "I’m in! What time?"),
                        Suggestion(style: "Ask", reply: "qué peli vais a ver?", meaning: "What movie are you seeing?"),
                        Suggestion(style: "Decline", reply: "hoy no puedo, otro día!", meaning: "I can’t today, another time!")
                     ])
        case .spanish:
            Coaching(read: "Want to meet up later? No pressure.",
                     nextMove: "They haven’t suggested a time. Ask when if you’re interested but unsure you can make it.",
                     replies: [
                        Suggestion(style: "Ask when", reply: "a qué hora?", meaning: "What time?"),
                        Suggestion(style: "Interested", reply: "me apetece, te confirmo luego", meaning: "I’d like to. I’ll confirm later."),
                        Suggestion(style: "Decline", reply: "hoy no, gracias", meaning: "Not today, thanks.")
                     ])
        }
    }
}

struct Suggestion: Codable, Equatable {
    let style: String
    let reply: String
    let meaning: String
}

/// Usually three drafts. An explicit no-contact request can yield just guidance.
struct Coaching: Codable, Equatable {
    let read: String
    let nextMove: String
    let replies: [Suggestion]

    enum CodingKeys: String, CodingKey {
        case read, replies
        case nextMove = "next_move"
    }
}

struct TranslateIssue: LocalizedError {
    let message: String
    let retryable: Bool
    let compactMessage: String?
    init(_ message: String, retryable: Bool = true, compactMessage: String? = nil) {
        self.compactMessage = compactMessage.map { NSLocalizedString($0, tableName: "Shared", comment: "") }
        self.message = NSLocalizedString(message, tableName: "Shared", comment: "")
        self.retryable = retryable
    }
    var errorDescription: String? { message }
}

// Context before the caret is a host-provided excerpt. Never assume it is a whole field.
struct DraftExcerpt: Equatable {
    let document: UUID
    let before: String?
    let selected: String?
    let after: String?

    var hasSelection: Bool { !(selected ?? "").isEmpty }

    var source: String {
        if hasSelection { return selected ?? "" }
        return before?.components(separatedBy: .newlines).last ?? ""
    }

    func deletionsBeforeInsert(current: Self?, pasted: Bool) throws -> Int {
        // A person can select the exact previewed excerpt while this result is open.
        // Confirm both boundaries so an identical phrase elsewhere cannot be replaced.
        if !pasted, !hasSelection, !source.isEmpty, let current,
           current.document == document, current.selected == source, current.after == after,
           (current.before ?? "") == String((before ?? "").dropLast(source.count)) {
            return 0
        }
        guard self == current else {
            throw TranslateIssue("The text or cursor changed. Close this preview and translate again.")
        }
        // UIKit replaces a selection in one edit. Clipboard results otherwise insert at the caret.
        if hasSelection || pasted { return 0 }
        guard !source.isEmpty else {
            throw TranslateIssue("Select the original excerpt in the compose box, then tap Replace again.")
        }
        return source.count
    }
}

enum InputOrigin {
    case incoming, writing
}

// A proxy can delete a whole emoji or just its final component. Measure the actual
// UTF-16 suffix removed before issuing another backspace. The host can expose more
// preceding context as its text window shifts.
@MainActor
enum TextEdit {
    @discardableResult
    static func erase(_ suffix: String, from anchor: DraftExcerpt,
                      read: () -> DraftExcerpt?, backspace: () -> Void,
                      restore: (String) -> Void,
                      validateReplacement: (() throws -> Void)? = nil) async throws -> DraftExcerpt {
        var remaining = Array(suffix.utf16)
        let original = remaining
        var lastConfirmed = anchor
        do {
            while !remaining.isEmpty {
                try Task.checkCancellation()
                guard let before = read(), before == lastConfirmed, !before.hasSelection,
                      let visible = before.before, !visible.isEmpty else { throw changed() }
                let context = Array(visible.utf16)
                let overlap = min(context.count, remaining.count)
                guard context.suffix(overlap).elementsEqual(remaining.suffix(overlap)) else { throw changed() }
                let maximum = min(visible.last!.utf16.count, remaining.count)
                backspace()
                var observed: DraftExcerpt?
                for attempt in 0..<12 {
                    if let next = read(), next != before { observed = next; break }
                    if attempt < 11 { try await Task.sleep(nanoseconds: 4_000_000) }
                }
                guard let next = observed, next.document == before.document, !next.hasSelection,
                      (next.after ?? "") == (before.after ?? "") else { throw changed() }
                let updated = Array((next.before ?? "").utf16)
                // Prefer the longest matching overlap with the old window.
                guard let removed = (1...maximum).first(where: {
                    updated.suffix(context.count - $0).elementsEqual(context.dropLast($0))
                }) else { throw changed() }
                remaining.removeLast(removed)
                lastConfirmed = next
            }
            // Keep the edit reversible until the caller accepts the replacement.
            // A host may have taken several turns of the run loop to delete.
            if !original.isEmpty, let validateReplacement {
                try Task.checkCancellation()
                try validateReplacement()
                guard read() == lastConfirmed else { throw changed() }
            }
            return lastConfirmed
        } catch {
            if remaining.count < original.count, read() == lastConfirmed {
                restore(String(decoding: original.dropFirst(remaining.count), as: UTF16.self))
            }
            throw error
        }
    }

    private static func changed() -> TranslateIssue {
        TranslateIssue("The text field changed or stopped reporting edits. Check the draft before trying again.")
    }
}
