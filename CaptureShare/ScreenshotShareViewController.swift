import SwiftUI
import UniformTypeIdentifiers

final class ScreenshotShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? [])
            .flatMap { $0.attachments ?? [] }
        let root = ScreenshotShareView(providers: providers) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
        let child = UIHostingController(rootView: root)
        addChild(child)
        child.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(child.view)
        NSLayoutConstraint.activate([
            child.view.topAnchor.constraint(equalTo: view.topAnchor),
            child.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            child.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            child.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        child.didMove(toParent: self)
    }
}

struct ScreenshotShareView: View {
    let providers: [NSItemProvider]
    let finish: () -> Void
    @State private var error: String?
    @State private var preview: ChatCapture?
    @State private var context: Vault.CaptureContext?
    @State private var omit: Set<UUID> = []
    @State private var maySuggest = false
    @State private var readiness: CaptureReadiness = .needsKeyboard
    @State private var closing = false
    @State private var includeTitle = true
    @State private var inactive = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var accent: Color {
        scheme == .dark ? Color(red: 0.43, green: 0.91, blue: 0.77) : Color(red: 0, green: 0.36, blue: 0.33)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("NextBubble", systemImage: "bubble.left.fill").font(.headline).foregroundStyle(accent)
                Spacer()
                Button(error == nil ? String(localized: "Cancel") : String(localized: "Close"), action: close)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 20).padding(.top, 8)
            Divider()
            if let error {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.circle").font(.largeTitle)
                    Text(error).multilineTextAlignment(.center)
                }
                .padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let preview {
                Group {
                    if preview.isPracticeShare {
                        VStack(spacing: 18) {
                            Image(systemName: "text.viewfinder").font(.largeTitle).foregroundStyle(accent)
                            Text("A practice chat").font(.title2.bold())
                            Text("4 messages read on your iPhone. Nothing is sent to AI or saved in your chats.")
                                .multilineTextAlignment(.center)
                            Button("Finish practice") {
                                do {
                                    guard let context, !inactive, !closing, preview.isFresh() else {
                                        throw TranslateIssue("Share the practice screenshot again.")
                                    }
                                    try context.withCurrent { try KeyboardSetupCheck.recordPracticeShare() }
                                    close()
                                } catch { expire(error.localizedDescription) }
                            }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                        }.padding(24).frame(maxHeight:.infinity)
                    } else { transcript(preview) }
                }
                    .task(id: preview.id) {
                        let expiry = preview.capturedAt.addingTimeInterval(ChatCapture.lifetime)
                        do { try await Task.sleep(for: .seconds(max(0, expiry.timeIntervalSinceNow))) }
                        catch { return }
                        expire("This preview expired. Share the screenshot again.")
                    }
            } else {
                ProgressView("Reading on this device…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .disabled(closing)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
        .tint(accent)
        .accessibilityHidden(inactive)
        .overlay {
            if inactive { Color(uiColor: .systemGroupedBackground).ignoresSafeArea() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSExtensionHostWillResignActive)) { _ in
            inactive = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSExtensionHostDidBecomeActive)) { _ in
            if let context, context != (try? Vault.captureContext()) {
                expire("Your account changed. Share the screenshot again.")
            } else if let preview, !preview.isFresh() {
                expire("This preview expired. Share the screenshot again.")
            }
            if let context {
                readiness = CaptureReadiness.check(context)
                if readiness != .ready { maySuggest = false }
            }
            inactive = false
        }
        .task { await prepare() }
    }

    private func transcript(_ capture: ChatCapture) -> some View {
        // Preview the same filtered transcript that publish will hand off.
        let selection = try? capture.forShare(excluding: omit, allowAutomatic: false, includeTitle: includeTitle)
        let automatic = maySuggest && omit.isEmpty && includeTitle
        let scrollActions = verticalSizeClass == .compact || dynamicTypeSize.isAccessibilitySize
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(includeTitle ? capture.title ?? String(localized: "Conversation") : String(localized: "Conversation"))
                        .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 4)
                    if capture.title != nil {
                        Button(includeTitle ? String(localized: "Hide name") : String(localized: "Include name")) { includeTitle.toggle() }
                            .font(.subheadline).frame(minHeight: 44)
                    }
                }
                if let notice = capture.shareSizeNotice {
                    Label(notice, systemImage: "exclamationmark.triangle").font(.footnote)
                }
                Text("Uncheck messages to leave them out.")
                    .font(.subheadline).foregroundStyle(.secondary)
                VStack(spacing: 0) {
                    ForEach(capture.lines) { line in
                        if line.id != capture.lines.first?.id { Divider().padding(.leading, 50) }
                        message(line)
                    }
                }
                .background(Color(uiColor: .secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 18))
                Label(includeTitle && capture.title != nil
                      ? String(localized: "The name and checked messages are available in NextBubble for up to 10 minutes. The image stays on this device.")
                      : String(localized: "The checked messages are available in NextBubble for up to 10 minutes. The image stays on this device."),
                      systemImage: "lock")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            if scrollActions { actions(capture, selection: selection, automatic: automatic) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !scrollActions { actions(capture, selection: selection, automatic: automatic) }
        }
    }

    private var nextStep: String {
        switch readiness {
        case .signedOut:
            return String(localized: "Open the NextBubble app to review offline. For live replies, sign in and share the screenshot again.")
        case .needsKeyboard:
            return String(localized: "Open the NextBubble app to review the messages and finish keyboard setup.")
        case .needsConnection:
            return String(localized: "Review on the keyboard. For suggestions, connect live replies in the NextBubble app.")
        case .ready:
            return String(localized: "In your chat, switch to the NextBubble keyboard and tap Review screenshot.")
        }
    }

    private func actions(_ capture: ChatCapture, selection: ChatCapture?, automatic: Bool) -> some View {
        let manualTitle = readiness == .signedOut || readiness == .needsKeyboard ? String(localized: "Keep for review") : String(localized: "Review in keyboard")
        return VStack(spacing: 10) {
            Divider()
            if let selection {
                if selection.lines.contains(where: { $0.speaker == .unknown }) {
                    Text("Check who sent each message during review.").font(.subheadline.weight(.medium))
                } else {
                    Text(selection.shareReplyPrompt ?? String(localized: "Only your messages are selected."))
                        .font(.subheadline.weight(.medium)).lineLimit(2)
                }
                Text(automatic
                     ? String(localized: "Automatic replies are on. The keyboard may send these messages to OpenAI when you return.")
                     : nextStep)
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("Choose at least one message.").font(.footnote).foregroundStyle(.secondary)
            }
            Button { publish(capture, automatic: automatic) } label: {
                Label(automatic ? String(localized: "Use in keyboard") : manualTitle,
                      systemImage: readiness == .ready ? "keyboard" : "text.viewfinder")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(scheme == .dark ? .black : .white)
                    .background(accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(selection == nil)
            .opacity(selection == nil ? 0.4 : 1)
            if automatic {
                Button("Review first") { publish(capture, automatic: false) }
                    .frame(minHeight: 44)
            }
        }
        .multilineTextAlignment(.center).padding(.horizontal, 20).padding(.bottom, 12)
        .frame(maxWidth: .infinity).background(.regularMaterial)
    }

    private func message(_ line: ChatCapture.Line) -> some View {
        let included = !omit.contains(line.id)
        let speaker = line.shortened == true ? String(localized: "Cut short · Check in keyboard") :
            line.speaker == .them ? String(localized: "Them") : line.speaker == .me ? String(localized: "Me") : String(localized: "Check speaker")
        return Button {
            // Change the checkbox, speaker label and reply target together.
            // A crossfade can leave a check and two labels over an excluded line.
            var change = Transaction(animation: nil)
            change.disablesAnimations = true
            withTransaction(change) {
                if included { omit.insert(line.id) } else { omit.remove(line.id) }
            }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: included ? "checkmark.circle.fill" : "circle")
                    .contentTransition(.identity)
                    .font(.title3).foregroundStyle(included ? accent : Color.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(included ? speaker : String(localized: "Left out")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(verbatim: line.text).font(.body).strikethrough(!included)
                        .foregroundStyle(included ? .primary : .secondary)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(14).contentShape(Rectangle())
            .transaction { $0.animation = nil }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(speaker), \(line.text)"))
        .accessibilityValue(included ? String(localized: "Included") : String(localized: "Left out"))
        .accessibilityHint(included ? String(localized: "Double tap to leave out") : String(localized: "Double tap to include"))
    }

    private func publish(_ capture: ChatCapture, automatic: Bool) {
        do {
            guard let context, !inactive, !closing, preview == capture else { return }
            try context.withCurrent {
                let approved = automatic && maySuggest && CaptureReadiness.check(context) == .ready && Self.canSuggest(capture)
                let handoff = try capture.forShare(excluding: omit, allowAutomatic: approved, includeTitle: includeTitle)
                try ChatCaptureInbox.publish(handoff)
            }
            close()
        } catch { expire(error.localizedDescription) }
    }

    private static func canSuggest(_ capture: ChatCapture) -> Bool {
        #if NEXTBUBBLE_HOSTED
        guard (try? Vault.captureContext().consent) == true else { return false }
        #endif
        guard capture.canSuggestAutomatically, let prefs = try? Vault.load(),
              prefs.suggestsRepliesAutomatically, let since = prefs.automaticScreenshotsSince,
              capture.capturedAt >= since else { return false }
        return true
    }

    private func expire(_ message: String) {
        context = nil
        preview = nil
        omit.removeAll()
        error = Bundle.main.localizedString(forKey: message, value: message, table: nil)
    }

    private func close() {
        guard !closing else { return }
        closing = true
        finish()
    }

    private func prepare() async {
        do {
            let images = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }
            guard images.count == 1, let image = images.first else {
                throw TranslateIssue("Share one screenshot that shows the conversation.")
            }
            let owner = try Vault.captureContext()
            let capture = try await ChatScreenshotOCR.capture(from: image, shared: true)
            try Task.checkCancellation()
            try owner.withCurrent {
                if !closing {
                    context = owner
                    readiness = CaptureReadiness.check(owner)
                    maySuggest = readiness == .ready && Self.canSuggest(capture)
                    // Sharing to NextBubble is the action. Never fast-forward a
                    // practice receipt, interrupted share or uncertain transcript.
                    if maySuggest, !inactive, !capture.isPracticeShare, capture.isFresh() {
                        try ChatCaptureInbox.publish(capture.forShare(excluding: [], allowAutomatic: true))
                    } else {
                        preview = capture
                    }
                }
            }
            if preview == nil && !closing { close() }
        } catch is CancellationError {
            return
        } catch { expire(error.localizedDescription) }
    }
}

// Only localize the interface around the screenshot. Keep the captured text verbatim.
private extension ChatCapture {
    var shareSizeNotice: String? {
        var notices: [String] = []
        if let n = omittedEarlier, n > 0 {
            notices.append(n == 1
                ? String(localized: "One earlier message was left out.")
                : String(localized: "\(n) earlier messages were left out."))
        }
        if lines.contains(where: { $0.shortened == true }) {
            notices.append(String(localized: "Only the first \(Self.maxLineLength) characters of each long message are available. Check the original before replying."))
        }
        return notices.isEmpty ? nil : notices.joined(separator: " ")
    }

    var shareReplyPrompt: String? {
        guard replyPrompt != nil, let run = thread.incomingText else { return nil }
        let preview = run.split(whereSeparator: \.isNewline).joined(separator: " ")
        if needsQuestion {
            return String(localized: "What were they answering when they said “\(preview)”?")
        }
        if lines.last(where: { $0.speaker != .unknown })?.speaker == .me {
            return String(localized: "You wrote last. They said “\(preview)”")
        }
        return String(localized: "Reply to “\(preview)”")
    }
}
