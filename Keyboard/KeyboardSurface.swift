import SwiftUI
import UniformTypeIdentifiers

struct KeyboardSurface: View {
    @ObservedObject var state: KeyboardState
    @ObservedObject private var outgoing: Conversation
    @ObservedObject private var chat: Conversation
    @State private var inspectingDraft = false
    @State private var replyPage = 0
    @State private var inspectingReply = false

    init(state: KeyboardState) {
        self.state = state
        outgoing = state.outgoing
        chat = state.chat
    }

    // Retain only the page number. Resolve all text from the current exchange.
    private var reviewedReply: Suggestion? {
        guard inspectingReply, state.showsInlineReplies, state.placement == nil,
              state.pasteReview == nil, state.captureReview == nil, !state.hasWaitingCapture,
              !chat.thinking, chat.error == nil, chat.coachError == nil,
              let replies = chat.coaching?.replies, replies.indices.contains(replyPage) else { return nil }
        return replies[replyPage]
    }

    private var hasDraft: Bool {
        outgoing.translating || outgoing.finished || outgoing.error != nil
    }

    var body: some View {
        let portraitKeys = !state.isCompact && !state.reviewing && !inspectingDraft
        VStack(spacing: portraitKeys ? 0 : 5) {
            if state.reviewing {
                HStack {
                    if state.placement != nil {
                        Button("Back to replies", systemImage: "chevron.left", action: state.cancelPlacement)
                            .font(.subheadline.weight(.semibold))
                    } else if reviewedReply != nil {
                        Button("All replies", systemImage: "chevron.left") { inspectingReply = false }
                            .font(.subheadline.weight(.semibold))
                    } else if state.pasteReview?.selectionID != nil {
                        Label("Check your selection",systemImage:"lock.shield")
                            .font(.subheadline.weight(.semibold))
                    } else {
                        Text(state.owner?.hasFullAccess == false ? String(localized: "Reply setup") :
                             state.captureReview != nil ? String(localized: "Check who said what") : String(localized: "Conversation"))
                            .font(.subheadline.weight(.semibold))
                    }
                    Spacer()
                    if state.needsKeyboardSwitch { globe }
                    if state.pasteReview?.selectionID != nil {
                        Button("Cancel",action:state.close).font(.subheadline.weight(.medium))
                    } else {
                        Button("Back to keyboard", systemImage: "xmark", action: state.backToKeys)
                            .labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.circle)
                    }
                }
                .padding(.horizontal, 6).frame(height: 36)
                Group {
                    if let reviewedReply, let replies = chat.coaching?.replies {
                        FullReplyReview(state: state, incoming: state.incoming, suggestion: reviewedReply,
                                        index: replyPage, count: replies.count)
                    } else {
                        ReplyPanel(state: state, chat: chat, incoming: state.incoming)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .cardSurface(radius: 18)
            } else if inspectingDraft && outgoing.finished && !state.hasWaitingCapture {
                draftReview
            } else {
                assistStrip.disabled(state.editing)
                if state.showsInlineReplies {
                    InlineReplyStrip(state: state, chat: chat, page: $replyPage) { index in
                        state.openReply()
                        guard state.reviewing else { return }
                        replyPage = index
                        inspectingReply = true
                    }
                    .frame(height: state.isCompact ? KeyboardViewController.Heights.repliesLandscape - 5 : KeyboardViewController.Heights.replies)
                }
                TypingKeys(compact: state.isCompact, type: state.type, delete: state.deleteCharacter,
                           offersCorrections: true, returnAction: state.returnAction) {
                    if state.needsKeyboardSwitch { globe }
                }
                .zIndex(1)
            }
        }
        // At 3x the keyboard uses 10 px margins and 140 + 4 px of chrome.
        .padding(.horizontal, portraitKeys ? 10.0 / 3 : 5)
        .padding(.bottom, portraitKeys ? 4.0 / 3 : 5)
        .background(Style.keyboard)
        .tint(Style.accent)
        .disabled(state.editing && !state.correctingWord)
        .onChange(of: outgoing.source) { _, _ in inspectingDraft = false }
        .onChange(of: chat.coaching) { _, _ in
            replyPage = 0
            inspectingReply = false
        }
        .onChange(of: state.reviewing) { _, open in
            if !open { inspectingReply = false }
        }
        .onChange(of: outgoing.finished) { _, done in
            if done && state.autoApplyDraft && outgoing.error == nil {
                state.useDraftTranslation()
            }
        }
    }

    private var draftReview: some View {
        VStack(spacing: 8) {
            HStack {
                Button("Back", systemImage: "chevron.left") { inspectingDraft = false }
                Spacer()
                if state.needsKeyboardSwitch { globe }
                Button(state.highlight != nil ? String(localized: "Replace selection") : String(localized: "Replace text")) {
                    inspectingDraft = false
                    state.useDraftTranslation()
                }
                .buttonStyle(.borderedProminent).tint(Style.action)
            }
            .font(.subheadline.weight(.semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(state.highlight != nil ? String(localized: "Selection") : String(localized: "Text to replace"))
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(outgoing.source).foregroundStyle(.secondary)
                    Divider()
                    Text(state.polishing ? String(localized: "Rewritten") : outgoing.direction?.to.displayName ?? String(localized: "Translation"))
                        .font(.caption.weight(.semibold)).foregroundStyle(Style.accent)
                    Text(outgoing.translation).fontWeight(.medium)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
            .cardSurface()
        }
        .padding(6)
    }

    @ViewBuilder private func highlightStrip(_ item: KeyboardState.Highlight) -> some View {
        if item.needsReview {
            Label("Selected text",systemImage:"text.quote")
                .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                .lineLimit(1).frame(maxWidth:.infinity,alignment:.leading)
            Button("Review selection") { state.reviewSelection(item) }
                .font(.footnote.weight(.semibold))
                .buttonStyle(.borderedProminent).tint(Style.action).buttonBorderShape(.capsule)
                .accessibilityHint("Check the text before asking for a translation or replies")
        } else if !item.allowed {
            Text("Select just the message, without codes or links.")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth:.infinity, alignment:.leading)
        } else {
            let other = item.mixed || item.detected.map { $0 != state.preferences.primary } == true
            HStack(spacing: 5) {
                Button("Translate · \(item.target.code)") { state.prepareHighlight(item) }
                    .buttonStyle(.borderedProminent).tint(Style.action)
                    .accessibilityLabel("Translate selection to \(item.target.displayName)")
                Menu {
                    ForEach(ChatLanguage.allCases.filter { $0 != item.detected }) { language in
                        Button(language.displayName) { state.prepareHighlight(item, to:language) }
                    }
                } label: {
                    Image(systemName:"chevron.down").frame(width:28, height:34)
                }.accessibilityLabel("Choose translation language")
                Spacer(minLength:0)
                Button(other ? String(localized: "Translate + reply") : String(localized: "Rewrite")) {
                    if other { state.answerHighlight(item) }
                    else { state.prepareHighlight(item, polish:true) }
                }
                .buttonStyle(.bordered).tint(Style.accent)
                .accessibilityLabel(other ? String(localized: "Translate and suggest replies") : String(localized: "Rewrite selection"))
            }
            .font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            .controlSize(.small).buttonBorderShape(.capsule)
        }
    }

    @ViewBuilder private func translateControl(accessibilityLabel: String) -> some View {
        HStack(spacing: 4) {
            if let target = state.autoTranslateTarget {
                Button {
                    state.disableAutoTranslate(persist: true)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill").font(.caption2.weight(.bold))
                        Text("Auto · \(target.code)")
                    }
                }
                .font(.footnote.weight(.semibold)).lineLimit(1)
                .buttonStyle(.borderedProminent).tint(Style.action)
                .controlSize(.small).buttonBorderShape(.capsule)
                .fixedSize()
                .accessibilityLabel("Auto-translate to \(target.displayName), on")
                .accessibilityHint("Tap to turn auto-translate off for this chat")
                Menu {
                    if state.hasEditableDraft {
                        Button("Translate now") { state.prepareDraft(polish:false, to:target, autoApply:true) }
                        Button("Rewrite draft") { state.prepareDraft(polish:true, autoApply:true) }
                        Divider()
                    }
                    Button("Turn auto-translate off") { state.disableAutoTranslate(persist: true) }
                    Menu("Translate to") {
                        ForEach(ChatLanguage.allCases) { language in
                            Button(language.displayName) {
                                if state.hasEditableDraft {
                                    state.prepareDraft(polish:false, to:language, autoApply:true)
                                } else {
                                    state.toggleAutoTranslate(to: language)
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName:"chevron.down").font(.caption.weight(.semibold))
                        .frame(width:24, height:32)
                }.accessibilityLabel("Choose draft language")
            } else {
                Button("Translate") { state.prepareDraft(polish:false, autoApply:true) }
                    .font(.footnote.weight(.semibold)).lineLimit(1)
                    .buttonStyle(.borderedProminent).tint(Style.action)
                    .controlSize(.small).buttonBorderShape(.capsule)
                    .fixedSize()
                    .accessibilityLabel(accessibilityLabel)
                    .accessibilityHint("Translate and replace your draft in one tap")
                Menu {
                    Button("Auto-translate on") { state.toggleAutoTranslate() }
                    Button("Rewrite draft") { state.prepareDraft(polish:true, autoApply:true) }
                    Divider()
                    ForEach(ChatLanguage.allCases) { language in
                        Button(language.displayName) { state.prepareDraft(polish:false, to:language, autoApply:true) }
                    }
                } label: {
                    Image(systemName:"chevron.down").font(.caption.weight(.semibold))
                        .frame(width:24, height:32)
                }.accessibilityLabel("Choose draft language")
            }
        }
    }

    private var draftActions: some View {
        HStack(spacing: 6) {
            Button("Rewrite", systemImage: "pencil.line") { state.prepareDraft(polish:true, autoApply:true) }
                .buttonStyle(.bordered).tint(Style.accent)
                .accessibilityLabel("Rewrite draft")
                .accessibilityHint("Rewrite and replace your draft in one tap")
            Spacer(minLength:0)
            translateControl(accessibilityLabel: String(localized: "Translate draft"))
        }
        .font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
        .controlSize(.small).buttonBorderShape(.capsule)
    }

    private var reviewButton: some View {
        Button { inspectingDraft = true } label: {
            HStack {
                Text(outgoing.translation).font(.footnote.weight(.medium))
                    .lineLimit(2).multilineTextAlignment(.leading).foregroundStyle(Style.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Label("Review", systemImage: "chevron.up").font(.caption.weight(.semibold))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Review draft")
        .accessibilityValue(outgoing.translation)
        .accessibilityHint("Check the original and new wording before replacing")
    }

    @ViewBuilder private var draftStrip: some View {
        if let error = outgoing.error {
            Text(error).font(.caption).lineLimit(2).foregroundStyle(Style.insight)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let id = outgoing.translationRetryID {
                Button("Retry", systemImage: "arrow.clockwise") { state.retryDraft(id) }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small)
                    .fixedSize()
                    .accessibilityLabel(state.polishing ? String(localized: "Retry rewrite") : String(localized: "Retry translation"))
                    .accessibilityHint("Preview the same text again without replacing it")
            }
        } else if outgoing.translating {
            ProgressView().controlSize(.mini)
            Text(outgoing.translation.isEmpty ? (state.polishing && !outgoing.waitingLonger ? String(localized: "Rewriting…") : outgoing.translationStatus) : outgoing.translation)
                .font(.footnote).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            // Short drafts are one tap to use. Long drafts open in full.
            ViewThatFits(in: .vertical) {
                HStack {
                    Text(outgoing.translation).font(.footnote.weight(.medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(state.highlight == nil ? String(localized: "Use") : String(localized: "Replace"), action: state.useDraftTranslation)
                        .accessibilityLabel(state.highlight == nil ? String(localized: "Replace draft with translation") : String(localized: "Replace selection"))
                        .buttonStyle(.borderedProminent).controlSize(.small).tint(Style.action)
                }
                .fixedSize(horizontal: false, vertical: true)
                reviewButton
            }
        }
    }

    private func localWords(_ choices: KeyboardState.WordChoices) -> some View {
        HStack(spacing: 4) {
            let hasEmoji = choices.alternatives.first.map(EmojiSuggestions.isEmoji) == true
            let maxSuggestions = (state.hasEditableDraft && state.owner?.hasFullAccess == true && !hasEmoji) ? 1 : 2
            let visibleAlts = Array(choices.alternatives.prefix(maxSuggestions))
            ForEach([choices.typed] + visibleAlts, id:\.self) { word in
                let original = word == choices.typed
                let isEmoji = !original && EmojiSuggestions.isEmoji(word)
                if !original { Divider().frame(height:20) }
                Button {
                    state.chooseWord(word, from:choices)
                } label: {
                    Text(original ? "“\(word)”" : word)
                        .font(.system(size: isEmoji ? 22 : 15, weight: original ? .regular : .medium))
                        .foregroundStyle(original ? Color.secondary : Style.ink)
                        .lineLimit(1).minimumScaleFactor(0.75).truncationMode(.middle)
                        .frame(maxWidth: isEmoji ? 44 : .infinity, maxHeight:.infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(original ? String(localized: "Keep \(word)") : String(localized: "Use \(word)"))
                .accessibilityHint("Add a space after the word")
            }
            if state.hasEditableDraft && state.owner?.hasFullAccess == true {
                translateControl(accessibilityLabel: String(localized: "Translate draft"))
            } else {
                ForEach(visibleAlts.count..<maxSuggestions, id:\.self) { _ in
                    Color.clear.frame(maxWidth:.infinity).allowsHitTesting(false)
                }
                chromeButton("chevron.down", label:String(localized: "Hide word suggestions"), action:state.hideWords)
            }
        }
    }

    private var reviewScreenButton: some View {
        Button(action: state.openCaptureReview) {
            Label("Review screenshot", systemImage: "text.viewfinder")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 34)
                .foregroundStyle(Style.onPrimary)
                .background(Style.primaryFill, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Check who said what before requesting a reply")
    }

    @ViewBuilder private var screenshotActions: some View {
        if let offer = state.historyOffer, let screen = state.waitingCapture,
           let last = screen.lines.last, !state.isCompact {
            // A truncated name isn't enough to authorize sharing saved history.
            // Fall back to the full review when the controls don't fit.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Button(action: state.openCaptureReview) {
                        VStack(alignment: .leading, spacing: 1) {
                            Label("Check · \(screen.lines.count) messages", systemImage: "text.viewfinder")
                                .font(.caption.weight(.semibold)).foregroundStyle(Style.accent)
                            Text(last.text).font(.footnote).foregroundStyle(Style.ink)
                        }
                        .lineLimit(1)
                        .frame(minWidth: 130, idealWidth: 150, maxWidth: .infinity, minHeight: 40, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Review screenshot")
                    .accessibilityValue("\(screen.lines.count) messages. Reply to \(last.text)")
                    Button { [id = offer.id] in state.useOfferedHistory(id: id) } label: {
                        Text("Use \(offer.name)’s context")
                            .font(.footnote.weight(.semibold)).lineLimit(1)
                            .padding(.horizontal, 12).frame(height: 36)
                            .foregroundStyle(Style.onPrimary)
                            .background(Style.primaryFill, in: Capsule())
                    }
                    .fixedSize()
                    .buttonStyle(.plain)
                    .accessibilityHint("Suggest replies using this saved chat once, without saving new messages")
                }
                reviewScreenButton
            }
        } else {
            reviewScreenButton
        }
    }

    private var assistStrip: some View {
        HStack(spacing: 6) {
            if state.hasUndo {
                chromeButton("arrow.uturn.backward", label: String(localized: "Undo last insertion"), action: state.undo)
            }
            if let issue = state.insertionIssue {
                Text("Check your draft")
                    .font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 6)
                if issue.canRestore {
                    learnButton(String(localized: "Restore draft"), icon: "arrow.uturn.backward") { state.restoreDraft(issue.id) }
                        .accessibilityHint("Put back the original words removed from this field")
                }
                chromeButton("xmark", label: String(localized: "Dismiss draft notice"), action: state.dismissInsertionIssue)
            } else if let words = state.wordChoices, !state.showsInlineReplies, !state.hasWaitingCapture,
               !hasDraft, state.highlight == nil, !state.canRemember, state.remembered == nil {
                localWords(words)
            } else if state.showsInlineReplies && !state.hasWaitingCapture {
                ReplyContextStrip(state: state, incoming: state.incoming, chat: state.chat)
                chromeButton("chevron.up", label: String(localized: "See replies and guidance"), action: state.openReply)
            } else {
                if state.hasWaitingCapture {
                    screenshotActions
                } else if state.owner?.hasFullAccess == true, let item = state.highlight {
                    if hasDraft {
                        draftStrip
                        chromeButton("xmark", label: String(localized: "Cancel preview"), action: state.cancelHighlightPreview)
                    } else { highlightStrip(item) }
                } else if hasDraft && state.wordingError == nil {
                    draftStrip
                    chromeButton("xmark", label: String(localized: "Cancel preview"), action: state.cancelHighlightPreview)
                    if !state.manualDraftPreview && state.remembered != nil {
                        chromeButton("bookmark.slash", label: String(localized: "Undo saved wording"), action: state.forgetRemembered)
                    } else if !state.manualDraftPreview && state.canRemember {
                        chromeButton("bookmark", label: String(localized: "Remember my wording"), action: state.rememberWording)
                    }
                } else if state.remembered != nil || state.canRemember {
                    if state.remembered != nil {
                        learnButton(String(localized: "Undo save"), icon: "arrow.uturn.backward", action: state.forgetRemembered)
                            .accessibilityHint("Forget the wording you just saved")
                    } else {
                        learnButton(String(localized: "Remember"), icon: "bookmark", action: state.rememberWording)
                            .accessibilityHint("Save this wording for the selected conversation")
                    }
                    Text(state.wordingError ?? state.rememberName ?? "")
                        .font(.footnote.weight(.medium)).lineLimit(state.wordingError == nil ? 1 : 2)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(state.wordingError == nil ? Style.accent : Style.insight)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if state.owner?.hasFullAccess == false {
                    Button(action: state.openReply) {
                        HStack(spacing: 6) {
                            Image(systemName: "keyboard")
                            Text("Typing only").foregroundStyle(Style.ink)
                            Spacer()
                            Text("Set up replies").fontWeight(.semibold)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        }
                        .font(.footnote).foregroundStyle(Style.accent)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Set up replies")
                    .accessibilityHint("Show how to allow Full Access. Typing already works.")
                } else if state.hasEditableDraft && state.latestIncoming == nil {
                    draftActions
                } else {
                    ReplyContextStrip(state: state, incoming: state.incoming, chat: state.chat)
                }
                if state.owner?.hasFullAccess != false && state.highlight == nil && !hasDraft && state.historyOffer == nil {
                    chromeButton("ellipsis", label: String(localized: "Conversation context"), action: state.openReply)
                }
            }
        }
        .padding(.horizontal, 3).frame(height: state.isCompact ? 35 : 140.0 / 3)
    }

    private var globe: some View {
        GlobeButton(owner: state.owner)
            .frame(width: 39, height: 36)
            .background(Style.keyAlt, in: RoundedRectangle(cornerRadius: 8))
    }

    private func learnButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.footnote.weight(.semibold)).lineLimit(1)
                .padding(.horizontal, 8).frame(height: 32)
                .background(Style.keyAlt, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func chromeButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .background(Style.keyAlt, in: Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

}

private struct GlobeButton: UIViewRepresentable {
    weak var owner: UIInputViewController?

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "globe"), for: .normal)
        button.accessibilityLabel = String(localized: "Switch keyboard")
        button.tintColor = .secondaryLabel
        button.addTarget(owner, action: #selector(UIInputViewController.handleInputModeList(from:with:)), for: .allTouchEvents)
        return button
    }

    func updateUIView(_ uiView: UIButton, context: Context) {}
}

private extension Conversation {
    var translationStatus: String {
        waitingLonger ? String(localized: "Still waiting…") : String(localized: "Translating…")
    }

    func replyStatus(guidance: Bool) -> String {
        if waitingLonger { return String(localized: "Still waiting…") }
        return guidance ? String(localized: "Thinking it through…") : String(localized: "Thinking of replies…")
    }
}

private struct InlineReplyStrip: View {
    @ObservedObject var state: KeyboardState
    @ObservedObject var chat: Conversation
    @Binding var page: Int
    let review: (Int) -> Void

    var body: some View {
        HStack(spacing: 5) {
            if chat.thinking {
                ProgressView().controlSize(.small)
                Text(chat.replyStatus(guidance: state.guidanceRequested)).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else if let problem = chat.error ?? chat.coachError, chat.coaching == nil {
                Text(problem).font(.caption).lineLimit(2).foregroundStyle(Style.ink)
                Spacer(minLength: 0)
                if problem == KeyboardState.missingQuestion {
                    Button("Add context", action: state.openReply).font(.caption).controlSize(.small)
                } else if !chat.retryBlocked && (chat.canRetry || state.guidanceRequested || state.captureReply == nil) {
                    Button(chat.canRetry ? String(localized: "Retry replies") : String(localized: "Try again"), action: { [id = chat.replyFailureID] in state.retry(id) }).font(.caption).controlSize(.small)
                } else {
                    Button("Details", action: state.openReply).font(.caption).controlSize(.small)
                }
            } else if let coaching = chat.coaching {
                let replies = coaching.replies
                if replies.isEmpty {
                    Button(action: state.openReply) {
                        Label(coaching.nextMove.isEmpty ? coaching.read : coaching.nextMove, systemImage: "pause.circle")
                            .font(.footnote.weight(.medium)).multilineTextAlignment(.leading).lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    Button("Dismiss", action: state.dismissSuggestions).font(.footnote.weight(.semibold))
                } else {
                    let captureID = state.captureReply?.id
                    ReplyPager(replies: replies.map(\.reply), meanings: replies.map(\.meaning),
                               selection: $page, expand: review) { index in
                        state.applyInline(replies[index], captureID: captureID)
                    }
                }
            }
        }
        .padding(.horizontal, chat.coaching == nil ? 10 : 0)
    }
}

private struct FollowUpButton: View {
    let offer: KeyboardState.HistoryOffer
    let use: (UUID) -> Void

    var body: some View {
        Button { [id = offer.id] in use(id) } label: {
            Text("Use \(offer.name)’s context")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Style.accent)
                .padding(.horizontal, 10).frame(minHeight: 34)
                .background(Style.accentWash, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Request new replies with this saved chat. The current suggestions use just the copy.")
    }
}

private struct ReplyContextStrip: View {
    @ObservedObject var state: KeyboardState
    @ObservedObject var incoming: Conversation
    @ObservedObject var chat: Conversation

    private func gloss(for original: String) -> String? {
        if incoming.source == original {
            if incoming.error != nil { return incoming.compactTranslationError ?? String(localized: "Translation unavailable") }
            if !incoming.translation.isEmpty { return incoming.translation }
            if incoming.translating { return incoming.translationStatus }
            return nil
        }
        guard chat.practice == .spanish || chat.replyLanguage != state.preferences.primary, !LanguageDetector.containsArabizi(original),
              let read = chat.coaching?.read, !read.isEmpty else { return nil }
        return read
    }

    var body: some View {
        HStack(spacing: 7) {
            if state.showsInlineReplies, let original = state.replyAnchorText {
                Button(action: state.openReply) {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.turn.down.right").foregroundStyle(Style.accent)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                if let title = chat.practice != nil ? String(localized: "Practice") : (state.capturedReplyTitle ?? state.savedChatName) {
                                    Text(title).font(.caption.weight(.bold)).foregroundStyle(Style.accent)
                                        .truncationMode(.middle)
                                }
                                if state.highlight != nil {
                                    Text("Selected").font(.caption.weight(.bold)).foregroundStyle(Style.accent)
                                }
                                Text(original.split(whereSeparator: \.isNewline).joined(separator: " ")).font(.footnote)
                            }
                            .lineLimit(1)
                            if let gloss = gloss(for: original) {
                                Text(gloss.split(whereSeparator: \.isNewline).joined(separator: " ")).font(.caption.weight(.medium)).foregroundStyle(Style.insight).lineLimit(1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Show the full conversation details")
                if let offer = state.followUp, chat.coaching?.replies.isEmpty == false,
                   !chat.thinking, !state.isCompact, incoming.translationRetryID == nil {
                    // Preserve the question and both controls. Long names
                    // can always be read in full in the expanded panel.
                    ViewThatFits(in: .horizontal) {
                        FollowUpButton(offer:offer, use:state.useFollowUp).fixedSize()
                        Color.clear.frame(width: 0, height: 0)
                    }
                }
                if incoming.source == original, let id = incoming.translationRetryID {
                    Button { state.retryMeaning(id) } label: {
                        Label("Retry translation", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                            .frame(minHeight: 34)
                    }
                    .buttonStyle(.plain).foregroundStyle(Style.accent).fixedSize()
                } else if let coaching = chat.coaching, !coaching.replies.isEmpty, !chat.thinking {
                    Button {
                        if state.guidanceRequested { state.openReply() }
                        else { state.requestGuidance() }
                    } label: {
                        Image(systemName: state.guidanceRequested ? "lightbulb.fill" : "lightbulb")
                            .font(.subheadline.weight(.medium)).foregroundStyle(Style.accent)
                            .frame(width: 34, height: 34)
                            .background(Style.accentWash, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(state.guidanceRequested ? String(localized: "Show guidance") : String(localized: "Help me think it through"))
                }
            } else if let original = state.latestIncoming {
                let meaning = incoming.source == original && incoming.error == nil && !incoming.translation.isEmpty
                    ? incoming.translation : original
                Button(action: state.openReply) {
                    VStack(alignment: .leading, spacing: 1) {
                        if incoming.translating && incoming.translation.isEmpty {
                            Text(incoming.translationStatus).font(.caption2).foregroundStyle(.secondary)
                        } else if let error = incoming.error {
                            Text(incoming.compactTranslationError ?? error).font(.caption2).foregroundStyle(Style.ink).lineLimit(1)
                        }
                        Text(meaning).font(.footnote.weight(.medium)).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain).accessibilityHint("Show the full message and translation")
                if state.hasEditableDraft {
                    HStack(spacing: 4) {
                        if let target = state.autoTranslateTarget {
                            Button {
                                state.disableAutoTranslate(persist: true)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "checkmark.circle.fill").font(.caption2.weight(.bold))
                                    Text("Auto · \(target.code)")
                                }
                            }
                            .font(.footnote.weight(.semibold)).lineLimit(1)
                            .buttonStyle(.borderedProminent).tint(Style.action)
                            .controlSize(.small).buttonBorderShape(.capsule)
                            .fixedSize()
                            .accessibilityLabel("Auto-translate to \(target.displayName), on")
                            .accessibilityHint("Tap to turn auto-translate off for this chat")
                            Menu {
                                Button("Translate now") { state.prepareDraft(polish: false, to: target, autoApply: true) }
                                Button(String(localized: "Rewrite draft")) { state.prepareDraft(polish: true, autoApply: true) }
                                Divider()
                                Button("Turn auto-translate off") { state.disableAutoTranslate(persist: true) }
                                Menu("Translate to") {
                                    ForEach(ChatLanguage.allCases) { language in
                                        Button(language.displayName) { state.prepareDraft(polish:false, to:language, autoApply:true) }
                                    }
                                }
                            } label: {
                                Image(systemName:"chevron.down").font(.caption.weight(.semibold))
                                    .frame(width:24, height:32)
                            }.accessibilityLabel("More draft options")
                        } else {
                            Button("Translate") {
                                state.prepareDraft(polish: false, autoApply: true)
                            }
                            .font(.footnote.weight(.semibold)).lineLimit(1)
                            .buttonStyle(.borderedProminent).tint(Style.action)
                            .controlSize(.small).buttonBorderShape(.capsule)
                            .fixedSize()
                            .accessibilityLabel(String(localized: "Translate my draft"))
                            .accessibilityHint("Translate and replace your draft in one tap")
                            Menu {
                                Button("Auto-translate on") { state.toggleAutoTranslate() }
                                Button(String(localized: "Rewrite draft")) {
                                    state.prepareDraft(polish: true, autoApply: true)
                                }
                                Menu("Translate to") {
                                    ForEach(ChatLanguage.allCases) { language in
                                        Button(language.displayName) { state.prepareDraft(polish:false, to:language, autoApply:true) }
                                    }
                                }
                            } label: {
                                Image(systemName:"chevron.down").font(.caption.weight(.semibold))
                                    .frame(width:24, height:32)
                            }.accessibilityLabel("More draft options")
                        }
                    }
                } else if !state.showsInlineReplies {
                    if let target = state.autoTranslateTarget {
                        Button {
                            state.disableAutoTranslate(persist: true)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark.circle.fill").font(.caption2.weight(.bold))
                                Text("Auto · \(target.code)")
                            }
                        }
                        .font(.caption.weight(.semibold)).lineLimit(1)
                        .buttonStyle(.borderedProminent).controlSize(.small)
                        .tint(Style.action).buttonBorderShape(.capsule)
                        .fixedSize()
                        .accessibilityLabel("Auto-translate to \(target.displayName), on")
                    }
                    Button("Suggest reply", action: state.suggestReply)
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderedProminent).controlSize(.small)
                        .tint(Style.action)
                }
            } else {
                if let recent = state.preferredChat, state.clipboardNotice == nil {
                    Button(action: state.openReply) {
                        Label(recent.name, systemImage: "bubble.left.fill")
                            .font(.caption.weight(.semibold)).lineLimit(1)
                    }.accessibilityLabel("Recent chat, \(recent.name). Review context")
                }
                Text(state.clipboardNotice ?? (state.preferences.suggestsRepliesAutomatically
                     ? String(localized: "Copy a message or share a screenshot") : String(localized: "Paste a message or share a screenshot")))
                    .foregroundStyle(.secondary).font(state.clipboardNotice == nil ? .footnote : .caption)
                    .lineLimit(2).minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 5)
                if let target = state.autoTranslateTarget {
                    Button {
                        state.disableAutoTranslate(persist: true)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill").font(.caption2.weight(.bold))
                            Text("Auto · \(target.code)")
                        }
                    }
                    .font(.caption.weight(.semibold)).lineLimit(1)
                    .buttonStyle(.borderedProminent).controlSize(.small)
                    .tint(Style.action).buttonBorderShape(.capsule)
                    .fixedSize()
                    .accessibilityLabel("Auto-translate to \(target.displayName), on")
                    .accessibilityHint("Tap to turn auto-translate off for this chat")
                } else {
                    PasteButton(payloadType: String.self) { [revision = state.pasteRevision] items in
                        if let text = items.first, state.acceptsPaste(revision) { state.pasteAndSuggest(text) }
                    }
                    .labelStyle(.titleOnly).buttonBorderShape(.capsule).controlSize(.small).tint(Style.action)
                    .accessibilityLabel("Paste message and suggest replies")
                }
            }
        }
    }
}

/// A clipped suggestion opens on the exact option tapped. The action follows
/// the full wording and gloss, even when either takes more than one screen.
private struct FullReplyReview: View {
    @ObservedObject var state: KeyboardState
    @ObservedObject var incoming: Conversation
    let suggestion: Suggestion
    let index: Int
    let count: Int

    var body: some View {
        let captureID = state.captureReply?.id
        let name = state.capturedReplyTitle ?? state.savedChatName
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let original = state.replyAnchorText {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "arrow.turn.down.right").foregroundStyle(Style.accent)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(original).foregroundStyle(.secondary).lineLimit(2)
                            if incoming.source == original, incoming.finished {
                                Text(incoming.translation).foregroundStyle(Style.insight).lineLimit(2)
                            }
                        }
                    }
                    .font(.footnote)
                    Divider()
                }
                HStack {
                    Text("Reply \(index + 1) of \(count)")
                    if let name { Text("· \(name)").lineLimit(1).truncationMode(.middle) }
                }
                .font(.caption.weight(.semibold)).foregroundStyle(Style.accent)
                Text(suggestion.reply).font(.body.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                if !suggestion.meaning.isEmpty {
                    Text(suggestion.meaning).font(.subheadline).foregroundStyle(Style.insight)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    state.chooseReply(suggestion.reply, captureID: captureID)
                } label: {
                    Text(state.highlight == nil ? String(localized: "Use reply") : String(localized: "Replace selection"))
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderedProminent).tint(Style.action).buttonBorderShape(.capsule)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(14)
        }
    }
}

private struct ReplyPlacementPanel: View {
    @ObservedObject var state: KeyboardState
    let choice: KeyboardState.ReplyPlacement

    var body: some View {
        VStack(spacing: 10) {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if choice.canReplace {
                        Text("Your text").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(choice.field.source)
                        Divider().padding(.vertical, 2)
                        Text("Suggested reply").font(.caption.weight(.semibold)).foregroundStyle(Style.accent)
                        Text(choice.reply).fontWeight(.medium)
                    } else {
                        Text("Preview at cursor").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text("\(choice.field.before ?? "")\(Text(choice.insertion).bold().foregroundStyle(Style.accent))\(choice.field.after ?? "")")
                    }
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                Button {
                    state.confirmPlacement(id: choice.id, replace: false)
                } label: {
                    Text(choice.canReplace ? String(localized: "Add to end") : String(localized: "Insert here"))
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent).tint(Style.action)
                if choice.canReplace {
                    Button {
                        state.confirmPlacement(id: choice.id, replace: true)
                    } label: {
                        Text("Replace shown text").frame(minHeight: 32)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .font(.footnote.weight(.semibold))
            .buttonBorderShape(.capsule)
        }
        .padding(12)
    }
}

/// The goal describes my next move. Only the already approved conversation
/// supplies the people, relationship, language and constraints.
enum ReplyGoal: String, CaseIterable {
    case interest = "Show interest"
    case open = "Keep it open"
    case plans = "Make plans"
    case close = "Wrap it up"

    var compactTitle: String {
        switch self {
        case .interest: return String(localized: "Show\ninterest")
        case .open: return String(localized: "Keep it\nopen")
        case .plans: return String(localized: "Make\nplans")
        case .close: return String(localized: "Wrap\nit up")
        }
    }

    var direction: String {
        let move: String
        switch self {
        case .interest:
            move = "Respond warmly to something specific they shared. For practical matters, show engagement with the topic. Never presume romantic interest."
        case .open:
            move = "Keep the conversation going without committing. Acknowledge, ask for a missing detail or leave room to decide later."
        case .plans:
            move = "Move toward a concrete next step. Ask about timing, place or logistics that still need deciding. Use only confirmed commitments."
        case .close:
            move = "End this exchange kindly. Acknowledge, thank or decline as appropriate. Do not ask a follow-up or promise future contact."
        }
        return move + " Give three different ways to do this in the conversation’s language and register. Preserve established decisions, refusals and boundaries. Never invent availability or a relationship."
    }

    static func selected(by intent: String?) -> Self? {
        allCases.first { $0.direction == intent }
    }
}

private struct ReplyPanel: View {
    @ObservedObject var state: KeyboardState
    @ObservedObject var chat: Conversation
    @ObservedObject var incoming: Conversation
    @State private var choosingSavedChat = false
    @State private var draftingDirection = false
    @State private var addingQuestion: String?

    var body: some View {
        if let placement = state.placement {
            ReplyPlacementPanel(state: state, choice: placement)
        } else if let review = state.pasteReview, review.selectionID != nil {
            VStack(alignment: .leading, spacing: 10) {
                ScrollView {
                    VStack(alignment:.leading,spacing:10) {
                        Text(review.text)
                            .font(.body).frame(maxWidth:.infinity,alignment:.leading)
                            .padding(12).background(Style.accentWash,in:RoundedRectangle(cornerRadius:14))
                        Text("Check for private codes before sharing this text with AI. You’ll get a translation in \(state.preferences.primary.displayName). Replies may also use your writing examples.")
                            .foregroundStyle(.secondary)
                    }
                    .font(.footnote)
                    .frame(maxWidth:.infinity,alignment:.leading)
                }
                HStack(spacing:8) {
                    Button { state.confirmSelection(review.id,includeReplies:false) } label: {
                        Text("Translate only").frame(maxWidth:.infinity,minHeight:30)
                    }.buttonStyle(.bordered)
                    Button { state.confirmSelection(review.id,includeReplies:true) } label: {
                        Text("Translate + reply").frame(maxWidth:.infinity,minHeight:30)
                    }.buttonStyle(.borderedProminent).tint(Style.action)
                }
                .font(.footnote.weight(.semibold)).buttonBorderShape(.capsule)
                .frame(maxWidth:.infinity)
            }
            .padding(12)
        } else if let review = state.pasteReview {
            VStack(alignment: .leading, spacing: 8) {
                Label("Check before sharing", systemImage: "lock.shield")
                    .font(.subheadline.weight(.semibold))
                Text("Still on this device. Cancel if this includes a code, password or private link.")
                    .font(.caption).foregroundStyle(.secondary)
                ScrollView {
                    Text(review.text).font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let name = review.recipient?.name {
                    Text("Includes \(name)’s saved context. This paste won’t be saved.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Cancel", action: state.close).buttonStyle(.bordered)
                    Spacer()
                    Button("Share with AI") { state.confirmPaste(id: review.id) }
                        .buttonStyle(.borderedProminent).tint(Style.action)
                }.controlSize(.small)
            }.padding(10)
        } else if let capture = state.captureReview {
            CaptureReviewPanel(state: state, chat: chat, capture: capture, addingQuestion: $addingQuestion)
        } else if let answer = addingQuestion, answer == state.replyInput, chat.coachError == KeyboardState.missingQuestion {
            LocalKeyboardEditor(state: state, title: String(localized: "What did you ask?"), initial: "",
                prompt: String(localized: "Include your question with “\(answer)” for this exchange. It stays out of your draft."),
                action: String(localized: "Suggest"), close: { addingQuestion = nil }) { question in
                    state.supplyQuestion(question, for: answer)
                    return true
            }
        } else if draftingDirection, chat.coaching?.replies.isEmpty == false, chat.practice == nil {
            LocalKeyboardEditor(state: state, title: String(localized: "Your direction"), initial: activeGoal == nil ? (chat.replyIntent ?? "") : "",
                prompt: String(localized: "For example, “interested, but not tonight”. Sent with this exchange only."),
                action: String(localized: "Update"), close: { draftingDirection = false }) { direction in
                    state.refineReply(direction)
                    return true
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    if choosingSavedChat {
                        savedChatPicker
                    } else {
                        replySource
                        if let notice = state.captureNotice {
                            Text(notice).font(.caption).foregroundStyle(.secondary)
                        }
                        replyResults
                        if chat.practice == nil {
                            if chat.coaching != nil { Divider() }
                            if chat.coaching?.replies.isEmpty == false {
                                DisclosureGroup("Change context") { replyActions.padding(.top, 8) }
                                    .font(.subheadline.weight(.semibold))
                            } else {
                                replyActions
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            .id(choosingSavedChat)
        }
    }

    private var replyActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            if state.owner?.hasFullAccess == false {
                Text("Allow Full Access for replies").font(.headline)
                Text("Full Access lets NextBubble reach the AI and read copied messages. You choose whether replies start automatically.")
                    .font(.footnote).foregroundStyle(.secondary)
                Divider()
                sourceLabel(String(localized: "Open Settings → General"), hint: String(localized: "On your iPhone, choose Keyboard, then Keyboards."), icon: "1.circle")
                sourceLabel(String(localized: "Tap NextBubble"), hint: String(localized: "Turn on Allow Full Access, then return to your chat."), icon: "2.circle")
                Button("Keep typing", action: state.backToKeys)
                    .buttonStyle(.bordered).tint(Style.accent)
            } else {
                if state.hasWaitingCapture {
                    Button("Review screenshot", systemImage: "text.viewfinder", action: state.openCaptureReview)
                        .buttonStyle(.borderedProminent).tint(Style.action)
                } else if state.replyInput == nil && state.replyAnchorText == nil && state.preferredChat == nil {
                    Text("What are you replying to?").font(.headline).padding(.top, 4)
                }
                if state.replyInput != nil && !chat.thinking && chat.coaching == nil && chat.coachError == nil && chat.error == nil {
                    pill(String(localized: "Suggest reply")) { state.reply() }
                }
                if !state.hasWaitingCapture {
                    if chat.coachError != KeyboardState.missingQuestion {
                        HStack(spacing: 10) {
                            sourceLabel(String(localized: "One message"), hint: String(localized: "Copy their last bubble."), icon: "text.bubble")
                            PasteButton(payloadType: String.self) { [revision = state.pasteRevision] items in
                                if let text = items.first, state.acceptsPaste(revision) { state.pasteAndSuggest(text) }
                            }.accessibilityLabel("Paste message and suggest replies")
                        }
                        Divider()
                    }
                    HStack(spacing: 10) {
                        sourceLabel(String(localized: "Screenshot"), hint: String(localized: "Use Share → NextBubble, or paste a copied image."), icon: "text.viewfinder")
                        PasteButton(supportedContentTypes: [.image]) { [revision = state.pasteRevision] providers in
                            state.pasteScreenshot(from: providers, revision: revision)
                        }
                        .accessibilityLabel("Paste screenshot")
                    }
                    Divider()
                }
                Button {
                    state.loadSavedChats()
                    choosingSavedChat = true
                } label: {
                    HStack(spacing: 10) {
                        sourceLabel(String(localized: "Saved chats"), hint: String(localized: "Choose whose history to include."), icon: "bubble.left.and.bubble.right")
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                            .foregroundStyle(Style.accent).padding(.trailing, 7)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .labelStyle(.titleOnly).controlSize(.small).buttonBorderShape(.capsule)
    }

    private func sourceLabel(_ title: String, hint: String, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(Style.accent)
                .frame(width: 34, height: 34).background(Style.accentWash, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(hint).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }.frame(minHeight: 44)
    }

    // A gloss translates their words. The existing reply explanation can
    // also use the line they answered. Show it as an interpretation only
    // inside the reviewed messages, never as insertable text.
    private func contextualReading(_ context: AIClient.ReplyContext) -> String? {
        guard let screen = state.captureReply, screen.isFresh(), !state.hasWaitingCapture,
              state.captureHistoryName == nil, !state.guidanceRequested,
              context.screenTurns == nil, context.omitted == 0,
              context.turns.last?.speaker == .them, context.turns.contains(where: { $0.speaker == .me }),
              !context.turns.contains(where: { $0.gapBefore == true }),
              incoming.finished, incoming.source == state.replyAnchorText,
              let result = chat.coaching, !result.replies.isEmpty, !chat.thinking,
              chat.coachError == nil, result.read.hasVisibleText, result.read != incoming.translation
        else { return nil }
        return result.read
    }

    private var replySource: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let id = state.recheckID {
                HStack(spacing: 8) {
                    if let title = state.captureReply?.title {
                        Text(title).lineLimit(1).font(.subheadline.weight(.semibold))
                        Spacer(minLength: 0)
                    }
                    Button {
                        state.recheckScreenshot(id: id)
                    } label: {
                        Label("Check screenshot", systemImage: "text.viewfinder")
                            .font(.footnote.weight(.semibold))
                            .frame(minHeight: 36).contentShape(Rectangle())
                    }
                    .layoutPriority(1)
                    .accessibilityHint(state.captureHistoryName == nil
                        ? String(localized: "Correct the text or speakers before asking for a new reply")
                        : String(localized: "Review the screenshot without saved history. You can add the chat again."))
                }
            }
            if let input = state.replyAnchorText ?? state.replyInput {
                VStack(alignment: .leading, spacing: 3) {
                    Text(input).foregroundStyle(.secondary)
                    if input == incoming.source {
                        if let problem = incoming.error {
                            Text("Translation unavailable").fontWeight(.semibold)
                            Text(problem).foregroundStyle(.secondary)
                            if let id = incoming.translationRetryID {
                                Button("Retry translation", systemImage: "arrow.clockwise") {
                                    state.retryMeaning(id)
                                }.buttonStyle(.bordered).controlSize(.small)
                            }
                        } else if !incoming.translation.isEmpty {
                            Text(incoming.translation).foregroundStyle(Style.insight)
                        } else if incoming.translating {
                            Text(incoming.translationStatus).foregroundStyle(.secondary)
                        }
                    } else if !state.guidanceRequested, let coaching = chat.coaching, !coaching.replies.isEmpty {
                        if LanguageDetector.containsArabizi(input) {
                            DisclosureGroup("What does this mean?") {
                                Text(coaching.read).foregroundStyle(Style.insight)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .id(input)
                        } else if chat.replyLanguage != state.preferences.primary {
                            Text(coaching.read).foregroundStyle(Style.insight)
                        }
                    }
                }
                .font(.caption)
            }
            if state.highlight != nil {
                if incoming.finished {
                    Button("Replace selection with translation", action:state.useHighlightedMeaning)
                        .buttonStyle(.bordered).tint(Style.accent).controlSize(.small)
                }
                Text("Choosing a reply replaces the highlighted text.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let context = chat.replyContext, context.turns.count > 1 || context.omitted > 0 {
                let reading = contextualReading(context)
                let title = reading == nil ? String(localized: "Messages in this reply (\(context.turns.count))")
                    : String(localized: "Meaning in context · \(context.turns.count) messages")
                DisclosureGroup(title) {
                    VStack(alignment: .leading, spacing: 6) {
                        if let reading {
                            Text("One possible reading").fontWeight(.semibold)
                            Text(reading).fixedSize(horizontal: false, vertical: true)
                            Divider()
                        }
                        if context.omitted > 0 {
                            Text("\(context.omitted) earlier messages left out for length.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(context.turns.indices, id: \.self) { i in
                            let turn = context.turns[i]
                            if let count = context.screenTurns, i == context.turns.count - count {
                                Label("Screenshot starts here. There may be a gap.", systemImage: "text.viewfinder")
                                    .foregroundStyle(Style.insight)
                            }
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(turn.speaker == .them ? String(localized: "Them") : String(localized: "Me"))
                                    .fontWeight(.semibold).foregroundStyle(Style.accent).frame(width: 42, alignment: .leading)
                                Text(turn.text).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
                }.font(.caption)
            }
            if chat.practice != nil {
                Label("Offline practice", systemImage: "checkmark.shield").font(.caption.weight(.medium))
            } else if let title = state.capturedReplyTitle, state.recheckID == nil || state.captureHistoryName != nil {
                let context = state.captureHistoryName.map { String(localized: "Using \($0)’s history and screenshot") } ?? String(localized: "From \(title)")
                Label(context, systemImage: "text.viewfinder").lineLimit(1)
                    .font(.caption.weight(.semibold))
                    .accessibilityHint("Check that this chat is still open before inserting")
            } else if let name = state.savedChatName {
                HStack {
                    Label(name, systemImage: "bubble.left.and.bubble.right.fill").lineLimit(1)
                        .accessibilityLabel("Using saved chat: \(name)")
                    Spacer()
                    if state.replyInput != nil {
                        Button("Latest message only") { state.reply() }.fixedSize()
                    }
                }
                .font(.caption.weight(.semibold))
            } else if let offer = state.followUp, chat.coaching?.replies.isEmpty == false, !chat.thinking {
                Text("These replies use only the copied message.")
                    .font(.caption).foregroundStyle(.secondary)
                FollowUpButton(offer:offer, use:state.useFollowUp)
                    .fixedSize(horizontal:false, vertical:true)
            } else if let preferredChat = state.preferredChat {
                savedChatRow(preferredChat, recent: true)
            }
        }
    }

    private func pill(_ title: String, icon: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).imageScale(.small) }
                Text(title)
            }
            .font(.footnote.weight(.semibold)).foregroundStyle(Style.ink).lineLimit(1)
            .padding(.horizontal, 12).frame(height: 32)
            .background(Style.field, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var savedChatPicker: some View {
        HStack {
            Text("Saved chats").font(.subheadline.weight(.semibold))
            Spacer()
            Button("Back") { choosingSavedChat = false }.font(.subheadline)
        }
        if let error = state.savedChatsError {
            Text(error).font(.callout).foregroundStyle(.secondary)
        } else if state.savedChats.isEmpty {
            Text("In NextBubble, review a screenshot and choose Save for next time.")
                .font(.callout).foregroundStyle(.secondary)
        } else {
            Text(state.replyInput == nil
                 ? String(localized: "Tap a chat to use its history. Paste includes a new message for this reply only.")
                 : String(localized: "Choose whose history to use. This paste won’t be saved."))
                .font(.caption).foregroundStyle(.secondary)
            ForEach(state.savedChats) { saved in
                savedChatRow(saved)
                Divider()
            }
        }
    }

    private func savedChatRow(_ saved: SavedChat, recent: Bool = false) -> some View {
        HStack(spacing: 10) {
            Button {
                choosingSavedChat = false
                state.reply(savedChat: saved.id)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    if recent {
                        Text("Recent · \(saved.name)").font(.caption.weight(.semibold)).lineLimit(1)
                    } else {
                        Text(saved.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(savedChatDetail(saved)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        if let snippet = duplicateNameSnippet(for: saved, among: state.savedChats) {
                            Text(snippet).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Reply using this chat’s saved messages")
            PasteButton(payloadType: String.self) { [revision = state.pasteRevision] items in
                if let text = items.first, state.acceptsPaste(revision) {
                    choosingSavedChat = false
                    state.reply(to: text, savedChat: saved.id)
                }
            }
            .labelStyle(.titleOnly).controlSize(.small)
            .accessibilityLabel("Paste latest message for \(saved.name)")
        }
    }

    private var activeGoal: ReplyGoal? { ReplyGoal.selected(by: chat.replyIntent) }

    private var goalButtons: some View {
        HStack(spacing: 6) {
            ForEach(ReplyGoal.allCases, id: \.self) { goal in
                let selected = activeGoal == goal
                Button {
                    state.refineReply(goal.direction)
                } label: {
                    Text(goal.compactTitle)
                        .font(.footnote.weight(.semibold))
                        .multilineTextAlignment(.center).fixedSize()
                        .foregroundStyle(selected ? Style.onPrimary : Style.accent)
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(selected ? Style.primaryFill : Style.accentWash,
                                    in: RoundedRectangle(cornerRadius: 13))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(selected)
                .accessibilityLabel(NSLocalizedString(goal.rawValue, comment: "Reply goal"))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityHint("Ask for three replies using this conversation")
            }
        }
    }

    private var replyGoals: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    goalButtons
                    ScrollView(.horizontal) { goalButtons }
                }
                Button {
                    draftingDirection = true
                } label: {
                    Image(systemName: "pencil.line")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 44, height: 44).background(Style.field, in: Circle())
                }
                .accessibilityLabel("Tell it what you want to say")
                .accessibilityHint("Write a custom direction for this reply")
            }
            if let intent = chat.replyIntent {
                Label(activeGoal.map { NSLocalizedString($0.rawValue, comment: "Reply goal") } ?? intent, systemImage: "checkmark")
                    .font(.caption.weight(.medium)).foregroundStyle(Style.accent)
                    .lineLimit(2).multilineTextAlignment(.leading)
            }
        }
        .disabled(state.hasWaitingCapture || state.editing || chat.coachError != nil)
    }

    @ViewBuilder private var replyResults: some View {
        if chat.thinking {
            HStack { ProgressView(); Text(chat.replyStatus(guidance: state.guidanceRequested)).font(.subheadline) }
        }
        if let problem = chat.error ?? chat.coachError {
            Text(problem).font(.callout)
                .foregroundStyle(problem == KeyboardState.missingQuestion ? Style.ink : Color.red)
            if let id = chat.previousRepliesID {
                Text("Your update didn’t go through.").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Show previous replies") { state.restoreReplies(id) }
                    if !chat.retryBlocked { Button("Retry update", action: { [id = chat.replyFailureID] in state.retry(id) }) }
                }
                .buttonStyle(.bordered).controlSize(.small).font(.footnote.weight(.medium))
            } else if state.guidanceRequested && !chat.isBusy && !chat.retryBlocked {
                Button("Try guidance again", action: { [id = chat.replyFailureID] in state.retry(id) }).font(.subheadline)
            } else if problem == KeyboardState.missingQuestion {
                if let answer = state.replyInput {
                    Button("Add my question", systemImage: "plus.bubble") { addingQuestion = answer }
                        .buttonStyle(.borderedProminent).tint(Style.action).controlSize(.small)
                }
            } else if !chat.retryBlocked && !chat.canRetry && state.captureReply != nil {
                Text("Capture the chat again to request another reply.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if !chat.retryBlocked && !chat.isBusy {
                Button(state.savedChatName.map { String(localized: "Retry for \($0)") } ?? (chat.canRetry ? String(localized: "Retry replies") : String(localized: "Try again")), action: { [id = chat.replyFailureID] in state.retry(id) })
                    .font(.subheadline)
            }
        }
        if let coaching = chat.coaching {
            if coaching.replies.isEmpty {
                CoachRead(coaching: coaching)
                Button("Dismiss", action: state.dismissSuggestions).font(.subheadline.weight(.medium))
            } else if state.guidanceRequested {
                if !chat.thinking && chat.coachError == nil {
                    CoachRead(coaching: coaching)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Style.accentWash, in: RoundedRectangle(cornerRadius: 12))
                }
            } else {
                HStack {
                    Button("Help me think it through", systemImage: "lightbulb", action: state.requestGuidance)
                        .accessibilityHint("Ask for perspective using this same conversation")
                    Spacer()
                    Button("Dismiss", action: state.dismissSuggestions).foregroundStyle(.secondary)
                }
                .font(.footnote.weight(.semibold))
                .frame(minHeight: 34)
            }
            if chat.practice == nil, !coaching.replies.isEmpty, !chat.thinking {
                replyGoals
            }
            let captureID = state.captureReply?.id
            let recipient = state.captureHistoryName ?? state.captureReply?.title ?? state.savedChatName
            ForEach(Array(coaching.replies.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .center, spacing: 8) {
                    Button { state.chooseReply(item.reply, captureID: captureID) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.style.uppercased()).font(.caption2.weight(.bold)).tracking(0.6)
                                .foregroundStyle(Style.accent).lineLimit(1)
                            Text(item.reply).font(.subheadline.weight(.semibold)).foregroundStyle(Style.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            if !item.meaning.isEmpty {
                                Text(item.meaning).font(.caption).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let name = recipient {
                                Text("Insert for \(name)").font(.caption2.weight(.semibold)).foregroundStyle(Style.accent)
                            } else if captureID != nil {
                                Text("Insert for captured chat").font(.caption2.weight(.semibold)).foregroundStyle(Style.accent)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Put this reply in the compose box")
                    if !item.meaning.isEmpty {
                        Button { state.chooseReply(item.meaning, captureID: captureID) } label: {
                            Text(state.preferences.primary.code).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                                .frame(width: 36, height: 30)
                                .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Style.border) }
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(recipient.map { String(localized: "Insert the \(state.preferences.primary.displayName) version for \($0)") }
                                            ?? String(localized: "Insert the \(state.preferences.primary.displayName) version"))
                    }
                }
                .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 6)
                .background(Style.field, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }
}

/// Keeps corrections inside the extension. Using a real first responder here
/// would target the host's compose field or summon a second keyboard.
private struct LocalKeyboardEditor: View {
    @ObservedObject var state: KeyboardState
    let title: String
    let prompt: String
    let action: String
    let close: () -> Void
    let submit: (String) -> Bool
    @State private var text: String
    @State private var caret: Int

    init(state: KeyboardState, title: String, initial: String, prompt: String,
         action: String, close: @escaping () -> Void, submit: @escaping (String) -> Bool) {
        self.state = state
        self.title = title
        self.prompt = prompt
        self.action = action
        self.close = close
        self.submit = submit
        _text = State(initialValue: initial)
        _caret = State(initialValue: initial.count)
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Button("Cancel", action: close)
                Spacer()
                Text(title).foregroundStyle(Style.ink).lineLimit(1)
                Spacer()
                Button(action) {
                    if submit(text) { close() }
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .font(.footnote.weight(.semibold)).padding(.horizontal, 6)
            HStack(spacing: 3) {
                CorrectionText(text: text, caret: $caret)
                    .frame(height: state.isCompact ? 31 : 62)
                    .background(Style.field, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel(title).accessibilityValue(text)
                    .accessibilityAdjustableAction { step in
                        caret = min(text.count, max(0, caret + (step == .increment ? 1 : -1)))
                    }
                Button("Clear message", systemImage: "xmark.circle.fill") { text = ""; caret = 0 }
                    .labelStyle(.iconOnly).foregroundStyle(.secondary).frame(width: 32, height: 32)
            }
            if let error = state.captureNotice {
                Text(error).font(.caption).lineLimit(2).foregroundStyle(Style.insight)
            } else if !state.isCompact {
                Text(text.unicodeScalars.count >= ChatCapture.maxLineLength ? String(localized: "Message limit reached.") : prompt)
                    .font(.caption).foregroundStyle(.secondary)
            }
            TypingKeys(compact: true, type: { key in
                let index = text.index(text.startIndex, offsetBy: caret)
                let updated = String(text[..<index]) + key + String(text[index...])
                guard updated.unicodeScalars.count <= max(ChatCapture.maxLineLength, text.unicodeScalars.count) else { return }
                caret = min(updated.count, (String(text[..<index]) + key).count)
                text = updated
            }, delete: {
                guard caret > 0 else { return }
                text.remove(at: text.index(text.startIndex, offsetBy: caret - 1))
                caret = min(text.count, caret - 1)
            }) { EmptyView() }
        }.padding(6)
    }
}

private struct CorrectionText: UIViewRepresentable {
    let text: String
    @Binding var caret: Int

    final class Editor: UITextView {
        let marker = UIView()
        var place: ((Int) -> Void)?
        override var canBecomeFirstResponder: Bool { false }

        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            guard let position = closestPosition(to: gesture.location(in: self)) else { return }
            let distance = offset(from: beginningOfDocument, to: position)
            // UIKit counts UTF-16 offsets. Never split a grapheme (emoji, accents).
            var units = 0, characters = 0
            for character in text {
                units += character.utf16.count
                if units > distance { break }
                characters += 1
            }
            place?(characters)
        }
    }

    func makeUIView(context: Context) -> Editor {
        let view = Editor()
        view.backgroundColor = .clear
        view.isEditable = false
        view.isSelectable = false
        view.font = .preferredFont(forTextStyle: .subheadline)
        view.adjustsFontForContentSizeCategory = true
        view.textColor = .label
        view.textContainerInset = UIEdgeInsets(top: 5, left: 3, bottom: 5, right: 3)
        view.marker.backgroundColor = .systemTeal
        view.marker.isUserInteractionEnabled = false
        view.addSubview(view.marker)
        view.addGestureRecognizer(UITapGestureRecognizer(target: view, action: #selector(Editor.tapped(_:))))
        return view
    }

    func updateUIView(_ view: Editor, context: Context) {
        view.place = { caret = $0 }
        if view.text != text { view.text = text }
        let offset = text.prefix(caret).utf16.count
        view.layoutIfNeeded()
        guard let position = view.position(from: view.beginningOfDocument, offset: offset) else { return }
        var rect = view.caretRect(for: position)
        rect.size.width = 2
        view.marker.frame = rect
        view.scrollRectToVisible(rect.insetBy(dx: 0, dy: -4), animated: false)
    }
}

private struct CaptureReviewPanel: View {
    @ObservedObject var state: KeyboardState
    @ObservedObject var chat: Conversation
    let capture: ChatCapture
    @Binding var addingQuestion: String?
    @State private var choosingSavedChat = false
    @State private var keep = false
    @State private var setupHint: String?

    private var canKeep: Bool {
        !capture.needsQuestion && capture.title != nil && state.savedChatsError == nil && state.captureAttachment == nil &&
            !state.savedChats.contains { $0.id == capture.id }
    }

    var body: some View {
        Group {
            if let editingLine = capture.lines.first(where: { $0.id == state.editingCaptureLineID }) {
                LocalKeyboardEditor(state: state, title: String(localized: "Edit message"), initial: editingLine.text,
                    prompt: String(localized: "Tap to move the cursor. Your chat draft stays untouched."),
                    action: String(localized: "Done"), close: { state.editingCaptureLineID = nil }) { text in
                        state.editLine(in: capture, lineID: editingLine.id, text: text)
                }
            } else {
                review
            }
        }
        .onAppear {
            // A signed-out share can be checked locally, but changing accounts
            // never brings that transcript along to request a reply.
            if state.preferences.liveRepliesAvailable {
                setupHint = nil
                state.loadSavedChats()
            } else {
                #if NEXTBUBBLE_HOSTED
                setupHint = LiveSession.current() == nil
                    ? String(localized: "For replies, sign in to NextBubble and share this screenshot again.")
                    : String(localized: "Turn on live replies in the NextBubble app, then return to this chat.")
                #else
                setupHint = AIClient.connectionHint
                #endif
            }
        }
        .onChange(of: state.captureAttachment?.chat.id) { _, _ in keep = false }
        .onChange(of: capture.id) { _, _ in keep = false; choosingSavedChat = false }
        .onChange(of: capture.lines) { _, _ in keep = false }
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(capture.title ?? String(localized: "Chat screenshot")).font(.subheadline.weight(.semibold)).lineLimit(1)
                    let count = capture.lines.count == 1 ? String(localized: "1 message") : String(localized: "\(capture.lines.count) messages")
                    Text("\(count) · \(capture.capturedAt.formatted(date: .omitted, time: .shortened))")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                if !choosingSavedChat {
                    Button("Swap speakers", systemImage: "arrow.up.arrow.down") {
                        state.swapCaptureSpeakers(in: capture)
                    }
                    .labelStyle(.iconOnly).frame(minWidth: 32, minHeight: 32)
                    Button("Discard screenshot", systemImage: "trash", role: .destructive) {
                        state.discardCapture(id: capture.id)
                    }
                    .labelStyle(.iconOnly).frame(minWidth: 32, minHeight: 32)
                } else {
                    Button("Back") { choosingSavedChat = false }.font(.subheadline)
                }
            }
            if choosingSavedChat {
                savedChatPicker
            } else {
                if let attached = state.captureAttachment {
                    attachedHistory(attached)
                } else if setupHint == nil, capture.title != nil,
                          let id = CaptureContinuation.suggestedChat(for: capture, among: state.savedChats),
                          let match = state.savedChats.first(where: { $0.id == id }),
                          CaptureContinuation.hasUniqueName(match, among: state.savedChats) {
                    Button("Use \(match.name)’s context") {
                        _ = state.attachCaptureChat(id: id, to: capture.id)
                    }
                    .font(.footnote.weight(.semibold)).lineLimit(1)
                    .accessibilityHint("Review how the saved chat will be used before requesting a reply")
                }
                capturedMessages
                if setupHint == nil, canKeep, let title = capture.title {
                    Toggle("Keep as \(title) on this device", isOn: $keep)
                        .font(.footnote.weight(.medium)).lineLimit(1).controlSize(.small)
                }
            }
            if let problem = state.captureNotice ?? chat.error {
                Text(problem).font(.caption).foregroundStyle(.red)
            }
            if !choosingSavedChat {
                if let prompt = capture.replyPrompt {
                    Text(prompt).font(.caption.weight(.medium)).lineLimit(1)
                        .foregroundStyle(Style.insight)
                } else {
                    Text("Mark at least one message as Them.").font(.caption).foregroundStyle(Style.insight)
                }
                if let setupHint {
                    Text(setupHint).font(.footnote.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                } else {
                    sendActions
                }
            }
        }
        .padding(10)
    }

    private var capturedMessages: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                if let notice = capture.sizeNotice {
                    Text(notice).font(.caption).foregroundStyle(Style.insight)
                }
                Text("Tap the speaker to change or exclude a line. Tap text to edit.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(capture.lines) { line in
                    if line.shortened == true {
                        Text("Cut short").font(.caption.bold()).foregroundStyle(Style.insight)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Button(label(for: line.speaker)) {
                            state.changeCaptureSpeaker(in: capture.id, lineID: line.id)
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                        .tint(line.speaker == .them ? Style.accent : line.speaker == .me ? Style.insight : .secondary)
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityHint("Cycles through Them, Me, and Exclude")
                        Button { state.editingCaptureLineID = line.id } label: {
                            HStack(alignment: .firstTextBaseline) {
                                Text(line.text).font(.subheadline).multilineTextAlignment(.leading)
                                    .foregroundStyle(line.speaker == .unknown ? .secondary : .primary)
                                    .strikethrough(line.speaker == .unknown)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "pencil").font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(minHeight: 36).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Edit message, \(line.text)")
                    }
                }
            }
        }
    }

    private var savedChatPicker: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 7) {
                if let error = state.savedChatsError {
                    Text(error).font(.caption).foregroundStyle(.secondary)
                } else if state.savedChats.isEmpty {
                    Text("In NextBubble, review a screenshot and choose Save for next time.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Choose the saved chat shown in this screenshot.")
                        .font(.caption).foregroundStyle(.secondary)
                    let suggested = CaptureContinuation.suggestedChat(for: capture, among: state.savedChats)
                    ForEach(state.savedChats) { saved in
                        Button {
                            if state.attachCaptureChat(id: saved.id, to: capture.id) {
                                choosingSavedChat = false
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(saved.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    if saved.id == suggested {
                                        Text("Suggested").font(.caption.weight(.medium)).foregroundStyle(Style.accent)
                                    }
                                }
                                Text(savedChatDetail(saved)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                if let snippet = duplicateNameSnippet(for: saved, among: state.savedChats) {
                                    Text(snippet).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func attachedHistory(_ attached: KeyboardState.CaptureAttachment) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Label(attached.chat.name, systemImage: "bubble.left.and.bubble.right.fill")
                    .font(.caption.weight(.semibold)).lineLimit(1)
                    .accessibilityLabel("Selected saved chat: \(attached.chat.name)")
                Spacer()
                Button("Detach", action: state.detachCaptureChat).font(.caption)
            }
            if case .extended(let count) = attached.continuation.outcome {
                Toggle(count == 1 ? String(localized: "Keep 1 new message") : String(localized: "Keep \(count) new messages"), isOn: $keep)
                    .font(.footnote.weight(.medium)).controlSize(.small)
            } else {
                Text(attachmentDetail(attached)).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func useScreen() {
        state.replyToCapture(id: capture.id, keep: canKeep && keep)
        if chat.coachError == KeyboardState.missingQuestion { addingQuestion = state.replyInput }
    }

    private var sendActions: some View {
        HStack(spacing: 8) {
            if let attached = state.captureAttachment {
                Button {
                    state.replyToCapture(id: capture.id, archiveID: attached.chat.id, keep: keep)
                } label: {
                    Text("Reply with \(attached.chat.name)’s history").lineLimit(2).minimumScaleFactor(0.8)
                }
                .buttonStyle(.borderedProminent)
                Button(capture.needsQuestion ? String(localized: "Add my question") : String(localized: "Screen only")) { useScreen() }
                    .buttonStyle(.bordered)
                    .fixedSize()
                    .accessibilityLabel(capture.needsQuestion ? String(localized: "Add my question") : String(localized: "Reply to this screen only"))
            } else {
                Button(capture.needsQuestion ? String(localized: "Add my question") : (canKeep && keep ? String(localized: "Keep and reply") : String(localized: "Suggest reply"))) {
                    useScreen()
                }
                .buttonStyle(.borderedProminent).tint(Style.action)
                if !state.savedChats.isEmpty || state.savedChatsError != nil {
                    Button("Add saved chat") {
                        state.loadSavedChats()
                        choosingSavedChat = true
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .controlSize(.small)
        .disabled(capture.replyPrompt == nil)
    }

    private func attachmentDetail(_ attached: KeyboardState.CaptureAttachment) -> String {
        switch attached.continuation.outcome {
        case .extended:
            return String(localized: "Use once or keep the new messages.")
        case .alreadyIncluded:
            return String(localized: "The saved chat already includes these messages.")
        case .noReliableOverlap:
            return String(localized: "These messages will be combined for this reply only.")
        }
    }

    private func label(for speaker: ChatCapture.Speaker) -> String {
        switch speaker {
        case .them: return String(localized: "Them")
        case .me: return String(localized: "Me")
        case .unknown: return String(localized: "Exclude")
        }
    }
}

private func savedChatDetail(_ saved: SavedChat) -> String {
    let updated = saved.thread.updated
    let date = updated == .distantPast ? nil : updated.formatted(date: .abbreviated, time: .shortened)
    let count = saved.thread.turns.count
    let countLabel = count == 0 ? String(localized: "No saved messages") : count == 1 ? String(localized: "1 message") : String(localized: "\(count) messages")
    return [saved.source, countLabel, date].compactMap { $0 }.joined(separator: " · ")
}

private func duplicateNameSnippet(for saved: SavedChat, among chats: [SavedChat]) -> String? {
    guard !CaptureContinuation.hasUniqueName(saved, among: chats) else { return nil }
    return saved.thread.turns.last?.text
}
