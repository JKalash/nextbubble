import PhotosUI
import SwiftUI

struct CaptureConversationView: View {
    let beginSetup: () -> Void
    @State private var setupAfterReview = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var screenshot: PhotosPickerItem?
    @State private var pending: ChatCapture?
    @State private var review: CaptureDraft?
    @State private var preparing = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Capture a conversation")
                .font(Quiet.title).tracking(-1).accessibilityAddTraits(.isHeader)
            if let pending {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Screenshot ready", systemImage: "text.viewfinder")
                        .foregroundStyle(Quiet.teal).font(Quiet.action)
                    Text(pending.title ?? "Conversation").font(.title2.bold()).lineLimit(1)
                    Text("Check the messages and who sent them. Available until \(pending.capturedAt.addingTimeInterval(ChatCapture.lifetime).formatted(date: .omitted, time: .shortened)).")
                        .font(Quiet.text).foregroundStyle(.secondary)
                    Button("Review screenshot") { openReview(pending) }
                        .buttonStyle(CompanionPrimaryButtonStyle())
                    Button("Discard capture", systemImage: "trash", role: .destructive) {
                        do {
                            let consumed = try ChatCaptureInbox.consume(pending)
                            refresh()
                            if !consumed { error = "That capture changed or expired. Check the latest one." }
                        } catch { self.error = error.localizedDescription }
                    }
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
                .padding(16).background(Quiet.card, in: RoundedRectangle(cornerRadius: 18))
                .task(id: pending.id) {
                    let delay = pending.capturedAt.addingTimeInterval(ChatCapture.lifetime).timeIntervalSinceNow
                    try? await Task.sleep(for: .seconds(max(0, delay) + 0.1))
                    if !Task.isCancelled { refresh() }
                }
            } else {
                Text("Copy one message, or share a screenshot to include the messages you can see.")
                    .font(Quiet.text).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 11) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.title2.weight(.medium)).foregroundStyle(Quiet.teal)
                        .frame(width: 44, height: 44).background(Quiet.mint, in: RoundedRectangle(cornerRadius: 13))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Share → NextBubble").font(Quiet.headline)
                        Text("Tap the screenshot preview in your chat, then share it to NextBubble.")
                            .font(Quiet.text).foregroundStyle(.secondary)
                    }
                }
                Label("Confirm in the share sheet. Return to the keyboard and check the messages if asked.", systemImage: "keyboard")
                    .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                PhotosPicker(selection: $screenshot, matching: .images, preferredItemEncoding: .current) {
                    Label(preparing ? "Reading screenshot…" : "Choose a screenshot", systemImage: "photo")
                }
                .buttonStyle(CompanionPrimaryButtonStyle(prominent: pending == nil)).disabled(preparing)
                Button("Try a sample", action: openSample)
                    .font(Quiet.action).disabled(preparing).frame(minHeight: 44)
            }
            .padding(16).background(Quiet.card, in: RoundedRectangle(cornerRadius: 22))
            if let error { Label(error, systemImage: "exclamationmark.circle").font(Quiet.caption).foregroundStyle(.red) }
        }
        .onAppear(perform: refresh)
        .onChange(of: scenePhase) { _, phase in if phase == .active { refresh() } }
        .task(id: screenshot) {
            guard let screenshot else { return }
            await prepare(screenshot)
        }
        .sheet(item: $review, onDismiss: {
            refresh()
            if setupAfterReview {
                setupAfterReview = false
                beginSetup()
            }
        }) { draft in
            NavigationStack {
                CaptureReviewView(draft: draft) { setupAfterReview = true }
            }
            .tint(Quiet.teal)
            .modifier(ConversationPrivacyCover())
        }
    }

    private func refresh() {
        do {
            pending = try ChatCaptureInbox.latest()
            error = nil
        }
        catch {
            pending = nil
            self.error = error.localizedDescription
        }
    }

    private func openReview(_ original: ChatCapture) {
        do {
            let checked = original.requiringReview()
            let context = try Vault.captureContext()
            try context.withCurrent { try ChatCaptureInbox.updateReview(checked, replacing: original) }
            pending = checked
            review = CaptureDraft(capture: checked, source: .shared, owner: context)
        } catch {
            refresh()
            self.error = error.localizedDescription
        }
    }

    private func openSample() {
        let lesson = LessonContent.tour[3]
        let sample = ChatCapture(title: lesson.name, lines: lesson.messages.map {
            .init(speaker: $0.mine ? .me : .them, text: $0.text)
        })
        review = CaptureDraft(capture: sample, source: .sample, owner: nil)
    }

    private func prepare(_ item: PhotosPickerItem) async {
        preparing = true
        error = nil
        defer {
            if screenshot == item {
                preparing = false
                screenshot = nil
            }
        }
        do {
            let context = try Vault.captureContext()
            let capturedAt = Date()
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw TranslateIssue("Couldn’t open that screenshot. Choose another image.")
            }
            try Task.checkCancellation()
            let capture = try await Task.detached(priority: .userInitiated) {
                try ChatScreenshotOCR.capture(data: data, capturedAt: capturedAt)
            }.value
            try Task.checkCancellation()
            // The correction field can reopen this keyboard before the new image is confirmed.
            try context.withCurrent {
                if let previous = try ChatCaptureInbox.latest(), previous.canSuggestAutomatically {
                    let paused = previous.requiringReview()
                    try ChatCaptureInbox.updateReview(paused, replacing: previous)
                    pending = paused
                }
            }
            review = CaptureDraft(capture: capture, source: .photo, owner: context)
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}

private struct CaptureDraft: Identifiable {
    enum Source { case sample, shared, photo }

    let capture: ChatCapture
    let source: Source
    let owner: Vault.CaptureContext?
    var id: UUID { capture.id }

    func withOwner<Result>(_ action: () throws -> Result) throws -> Result {
        guard let owner else {
            guard source == .sample else { throw TranslateIssue("Open this screenshot again.") }
            return try action()
        }
        return try owner.withCurrent(action)
    }
}

private struct CaptureReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    let draft: CaptureDraft
    @State private var capture: ChatCapture
    @State private var ready = false
    @State private var readiness: CaptureReadiness
    @State private var naming = false
    @State private var forGroup = false
    @State private var name: String
    @State private var saved = false
    @State private var error: String?

    let requestSetup: () -> Void
    private let canDraftForGroup: Bool

    init(draft: CaptureDraft, requestSetup: @escaping () -> Void) {
        self.draft = draft
        self.requestSetup = requestSetup
        canDraftForGroup = draft.source != .sample && (try? draft.withOwner { try Vault.load().liveRepliesAvailable }) == true
        _readiness = State(initialValue: draft.owner.map(CaptureReadiness.check) ?? .ready)
        _capture = State(initialValue: draft.capture)
        _name = State(initialValue: draft.capture.title ?? "")
    }

    var body: some View {
        CompanionPage {
            if forGroup {
                GroupDraftView(capture: capture, source: draft) { forGroup = false }
            } else if ready { readyView }
            else { reviewView }
            if let error { Text(error).font(Quiet.caption).foregroundStyle(.red) }
        }
        .navigationTitle(draft.source == .sample ? "Sample capture" : "Capture")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: phase) { _, phase in
            if phase == .active, draft.source != .sample,
               !capture.isFresh() || (try? draft.withOwner { true }) != true { dismiss() }
        }
        .task(id: draft.id) {
            guard draft.source != .sample else { return }
            let delay = draft.capture.capturedAt.addingTimeInterval(ChatCapture.lifetime).timeIntervalSinceNow
            try? await Task.sleep(for: .seconds(max(0, delay) + 0.1))
            if !Task.isCancelled { dismiss() }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
        }
        .alert("Save this conversation", isPresented: $naming) {
            TextField("Person or conversation name", text: $name)
            Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Save the reviewed messages on this device so you can use them again.")
        }
    }

    private var reviewView: some View {
        VStack(alignment: .leading, spacing: 14) {
            CompanionHeading("Check who said what",
                             detail: draft.source == .sample
                             ? "Switch a speaker or exclude a message to see what the keyboard would receive."
                             : "Tap a message to fix its text. Change the speaker or exclude any private lines.")
            HStack {
                if draft.source == .sample {
                    Text(capture.title ?? "Conversation").lineLimit(1).font(Quiet.headline)
                } else {
                    TextField("Name (optional)", text: $name)
                        .font(Quiet.headline).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Conversation name")
                }
                Spacer()
                Button("Swap sides", systemImage: "arrow.left.arrow.right") { capture.swapSpeakers() }
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    .accessibilityHint("Swaps Me and Them for all included messages")
            }
            if let notice = capture.sizeNotice {
                Label(notice, systemImage: "exclamationmark.triangle").font(Quiet.caption)
            }
            VStack(spacing: 0) {
                ForEach($capture.lines) { $line in
                    if line.shortened == true {
                        Text("Cut short").font(.caption.bold()).padding(.top, 8)
                    }
                    HStack(alignment: .top, spacing: 8) {
                        Group {
                            if draft.source == .sample {
                                Text(line.text)
                            } else {
                                TextField("Message", text: $line.text, axis: .vertical)
                                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                                    .accessibilityLabel("Edit \(line.speaker == .unknown ? "excluded" : "included") message")
                            }
                        }
                        .font(Quiet.text)
                        .foregroundStyle(line.speaker == .unknown ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Picker("Speaker for \(line.text)", selection: $line.speaker) {
                            Text("Them").tag(ChatCapture.Speaker.them)
                            Text("Me").tag(ChatCapture.Speaker.me)
                            Text("Exclude").tag(ChatCapture.Speaker.unknown)
                        }
                        .labelsHidden().pickerStyle(.menu).controlSize(.regular)
                        .frame(minHeight: 44)
                    }
                    .padding(11)
                    if line.id != capture.lines.last?.id { Divider().padding(.horizontal, 11) }
                }
            }
            .background(Quiet.card, in: RoundedRectangle(cornerRadius: 18))
            if draft.source != .sample, let prompt = capture.replyPrompt {
                Label(prompt, systemImage: "arrowshape.turn.up.left")
                    .font(.subheadline.weight(.medium))
                Text(capture.needsQuestion
                     ? "Include your earlier question here or add it in the keyboard before asking for suggestions."
                     : readiness != .ready ? "Review stays on this device. Live replies need setup."
                     : "Only the included messages go to the keyboard. With automatic screenshot replies on, it can send them to AI for suggestions.")
                    .foregroundStyle(.secondary).font(Quiet.caption)
            }
            Button(draft.source == .sample ? "Use this context" :
                   readiness == .ready ? "Use in the keyboard" : "Finish review", action: prepareForKeyboard)
                .buttonStyle(CompanionPrimaryButtonStyle()).disabled(!hasIncoming)
            if canDraftForGroup, capture.lines.contains(where: { $0.speaker != .unknown }) {
                Button("Draft a request for a group", systemImage: "person.2") {
                    error = nil
                    forGroup = true
                }
                .font(Quiet.action).frame(minHeight: 44)
            }
            if !hasIncoming {
                Text("Choose at least one message from them to reply to.")
                    .foregroundStyle(.secondary).font(Quiet.caption)
            }
        }
    }

    private var readyView: some View {
        VStack(alignment: .leading, spacing: 14) {
            CompanionHeading(readiness == .ready ? "Context ready" : "Review complete",
                             detail: readyDetail, icon: "checkmark.circle")
            if draft.source == .sample {
                ForEach(Array(capture.thread.turns.enumerated()), id: \.offset) { _, turn in
                    VStack(alignment: .leading) {
                        Text(turn.speaker == .me ? "You" : "Sam").font(.caption.bold()).foregroundStyle(Quiet.teal)
                        Text(turn.text)
                    }
                }
                Button("Done") { dismiss() }.buttonStyle(CompanionPrimaryButtonStyle())
            } else {
                if readiness == .ready {
                    Button("Done") { dismiss() }.buttonStyle(CompanionPrimaryButtonStyle())
                } else {
                    Button("Continue setup") {
                        requestSetup()
                        dismiss()
                    }
                    .buttonStyle(CompanionPrimaryButtonStyle())
                }
                Button(saved ? "Saved for next time" : "Save for next time", systemImage: saved ? "checkmark" : "bookmark") {
                    naming = true
                }
                .buttonStyle(.bordered).disabled(saved)
            }
        }
    }

    private var hasIncoming: Bool { capture.thread.turns.contains { $0.speaker == .them } }

    private var readyDetail: String {
        if draft.source == .sample {
            let count = capture.thread.turns.count
            return count == 1 ? "One reviewed message is ready to use." : "\(count) reviewed messages are ready to use."
        }
        switch readiness {
        case .signedOut:
            return "For live replies, sign in and share the screenshot again. Messages reviewed offline stay separate from your account."
        case .needsKeyboard:
            return "Open keyboard setup in NextBubble. Once you’ve added the keyboard and allowed Full Access, return to your chat and tap Review screenshot."
        case .needsConnection:
            return "Finish connecting live replies in NextBubble, then return to your chat and tap Review screenshot."
        case .ready:
            return "Return to your chat and open the NextBubble keyboard. If you see Review screenshot, tap it and choose Suggest reply."
        }
    }

    private func prepareForKeyboard() {
        guard hasIncoming else { return }
        do {
            if let owner = draft.owner { readiness = CaptureReadiness.check(owner) }
            var checked = try capture.reviewedForKeyboard(titled: name)
            if readiness != .ready { checked = checked.requiringReview() }
            try draft.withOwner {
                switch draft.source {
                case .sample: break
                case .photo: try ChatCaptureInbox.publish(checked)
                case .shared: try ChatCaptureInbox.updateReview(checked, replacing: draft.capture)
                }
            }
            capture = checked
            error = nil
            ready = true
        } catch { self.error = error.localizedDescription }
    }

    private func save() {
        guard ready, draft.source != .sample, let conversation = capture.conversationToKeep(named: name) else { return }
        do {
            guard try draft.withOwner({ try SavedChatStore.keychain.save(conversation) }) else {
                throw TranslateIssue("This screenshot was already saved. You can find it in Saved conversations.")
            }
            error = nil
            saved = true
        } catch { self.error = error.localizedDescription }
    }
}

/// A separate draft for a different audience. Start with no facts selected.
private struct GroupDraftView: View {
    let capture: ChatCapture
    let source: CaptureDraft
    let back: () -> Void
    @StateObject private var conversation = Conversation()
    @State private var included: Set<UUID> = []
    @State private var copied = false
    @State private var issue: String?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if copied {
                CompanionHeading("Draft copied", detail: "Paste it in the group within two minutes. Nothing has been sent.", icon: "checkmark.circle")
            } else if let result = conversation.coaching {
                CompanionHeading("For the group", detail: "Check names, times and places before copying. You choose where to paste.")
                if source.source == .shared {
                    Text("Copying a draft also clears this screenshot from the keyboard.")
                        .font(Quiet.caption).foregroundStyle(.secondary)
                }
                if result.replies.isEmpty {
                    Text(result.nextMove)
                } else {
                    ForEach(Array(result.replies.enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(item.reply).font(.body)
                            if !item.meaning.isEmpty {
                                Text(item.meaning).font(Quiet.text).foregroundStyle(.secondary)
                            }
                            Button("Copy draft", systemImage: "doc.on.doc") { copy(item.reply) }
                                .buttonStyle(.bordered).disabled(copied)
                        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Quiet.card, in: RoundedRectangle(cornerRadius: 18))
                    }
                }
                Button("Change details") { issue = nil; conversation.reset() }
            } else {
                CompanionHeading("What can the group know?",
                                 detail: "Choose only the details you want to share. Leave out names and private reasons.")
                ForEach(capture.lines.filter { $0.speaker != .unknown }) { line in
                    let selected = included.contains(line.id)
                    Button {
                        if selected { included.remove(line.id) } else { included.insert(line.id) }
                        issue = nil
                        conversation.reset()
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected ? Quiet.teal : .secondary)
                            Text(line.text).font(.body).foregroundStyle(Quiet.ink)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }.padding(14).background(Quiet.card, in: RoundedRectangle(cornerRadius: 18))
                    }.buttonStyle(.plain)
                    .accessibilityLabel(line.text)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .disabled(conversation.thinking)
                }
                Text("Only the selected messages go to AI. The chat title, saved conversations and writing examples stay out. Go back to edit a line.")
                    .foregroundStyle(.secondary).font(Quiet.caption)
                if conversation.thinking {
                    ProgressView("Drafting a group request…")
                } else {
                    Button("Create group drafts", action: generate)
                        .buttonStyle(CompanionPrimaryButtonStyle()).disabled(included.isEmpty)
                }
            }
            if let problem = issue ?? conversation.coachError {
                Text(problem).foregroundStyle(.red).font(Quiet.caption)
            }
            if !copied {
                Button("Back to messages", systemImage: "chevron.left", action: back).frame(minHeight: 44)
            }
        }
        .onDisappear { conversation.reset() }
        .onChange(of: phase) { _, phase in
            if phase == .background { conversation.reset() }
        }
    }

    private func generate() {
        do {
            guard capture.isFresh(), source.source != .sample else {
                throw TranslateIssue("Capture the conversation again.")
            }
            let prefs = try source.withOwner {
                if source.source == .shared, try ChatCaptureInbox.latest() != source.capture {
                    throw TranslateIssue("The screenshot changed. Close this review and open the latest one.")
                }
                return try Vault.load()
            }
            guard prefs.liveRepliesAvailable else { throw TranslateIssue(AIClient.connectionHint) }
            let excluded = capture.lines.filter { $0.speaker == .unknown || !included.contains($0.id) }
            let brief = try capture.forShare(excluding: Set(excluded.map(\.id)), allowAutomatic: false, includeTitle: false)
            guard !brief.lines.isEmpty, brief.lines.allSatisfy({
                !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.text.count <= ChatCapture.maxLineLength
            }) else { throw TranslateIssue("Use nonempty messages up to 600 characters each.") }
            issue = nil
            try source.withOwner { conversation.draftGroupRequest(from: brief.thread, with: prefs) }
        } catch { issue = error.localizedDescription }
    }

    private func copy(_ text: String) {
        guard !copied, capture.isFresh(), conversation.coaching?.replies.contains(where: { $0.reply == text }) == true else { return }
        do {
            try source.withOwner {
                if source.source == .shared, try !ChatCaptureInbox.consume(source.capture) {
                    throw TranslateIssue("The screenshot changed. Close this review and check the latest one.")
                }
            }
        } catch {
            conversation.reset()
            issue = error.localizedDescription
            return
        }
        let board = UIPasteboard.general
        board.setItems([["public.utf8-plain-text":text, KeyboardPracticeSample.draftMarker:Data([1])]],
                       options:[.localOnly:true, .expirationDate:Date().addingTimeInterval(120)])
        issue = nil
        copied = true
        conversation.reset()
    }
}

struct CaptureShortcutView: View {
    @Environment(\.openURL) private var openURL
    @State private var error: String?
    @State private var showSteps = false

    var body: some View {
        CompanionPage {
            CompanionHeading("Capture with Back Tap",
                             detail: "Tap the back of your iPhone to capture the chat you’re looking at.",
                             icon: "bolt")
            if #available(iOS 18.0, *) {
                VStack(alignment: .leading, spacing: 9) {
                    Text("Add Capture Conversation").font(Quiet.headline)
                    if let shortcutURL {
                        Button("Get the capture shortcut", systemImage: "arrow.up.right") { open(shortcutURL) }
                            .buttonStyle(CompanionPrimaryButtonStyle())
                    } else {
                        Button("Open Shortcuts", systemImage: "arrow.up.right") {
                            open(URL(string: "shortcuts://create-shortcut")!)
                        }
                        .buttonStyle(CompanionPrimaryButtonStyle())
                    }
                    DisclosureGroup("Shortcut actions", isExpanded: $showSteps) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Add Take Screenshot to a new shortcut.")
                            Text("Add NextBubble’s Capture Chat Screenshot action. Choose the Take Screenshot result as its Screenshot input.")
                            Text("Name the shortcut Capture Conversation.")
                        }
                        .padding(.top, 6).font(Quiet.text).foregroundStyle(.secondary)
                    }.font(.subheadline.weight(.medium))
                }
                .padding(15).background(Quiet.card, in: RoundedRectangle(cornerRadius: 18))
                VStack(alignment: .leading, spacing: 9) {
                    Text("Assign it to Back Tap").font(Quiet.headline)
                    Text("In iOS Settings, open Accessibility → Touch → Back Tap. Choose Double Tap or Triple Tap and select Capture Conversation.")
                        .font(Quiet.text).foregroundStyle(.secondary)
                    Button("Open iOS Settings", systemImage: "arrow.up.right") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { open(url) }
                    }.buttonStyle(.bordered)
                }
                .padding(15).background(Quiet.card, in: RoundedRectangle(cornerRadius: 18))
                NavigationLink("Check for a recent capture", value: CompanionRoute.capture)
                    .buttonStyle(.bordered)
            } else {
                Text("The capture shortcut is available on iOS 18 or later. You can share a screenshot to NextBubble on your current version.")
                    .foregroundStyle(.secondary)
            }
            if let error { Text(error).font(Quiet.caption).foregroundStyle(.red) }
        }
        .navigationTitle("Back Tap").navigationBarTitleDisplayMode(.inline)
        .onAppear { showSteps = shortcutURL == nil }
    }

    private var shortcutURL: URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "CaptureShortcutURL") as? String,
              let url = URL(string: value), url.scheme == "https",
              let host = url.host, ["icloud.com", "www.icloud.com"].contains(host),
              url.path.hasPrefix("/shortcuts/"), url.pathComponents.count == 3 else { return nil }
        return url
    }

    private func open(_ url: URL) {
        error = nil
        openURL(url) { accepted in
            if !accepted { error = "Couldn’t open that link. Try opening the app from your Home Screen." }
        }
    }
}
