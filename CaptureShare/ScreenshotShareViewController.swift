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

private struct ScreenshotShareView: View {
    let providers: [NSItemProvider]
    let finish: () -> Void
    @State private var error: String?
    @State private var preview: ChatCapture?
    @State private var context: Vault.CaptureContext?
    @State private var closing = false

    var body: some View {
        VStack(spacing: 16) {
            if let error {
                Label("Couldn’t read this screenshot", systemImage: "exclamationmark.circle").font(.headline)
                Text(error).font(.subheadline).foregroundStyle(.secondary)
                Button("Close", action: close).buttonStyle(.bordered)
            } else if let preview {
                Label(preview.title ?? "Conversation", systemImage: "text.viewfinder")
                    .font(.headline).lineLimit(1)
                Text(preview.lines.count == 1 ? "Read 1 line on this device" : "Read \(preview.lines.count) lines on this device")
                    .font(.subheadline).foregroundStyle(.secondary)
                if preview.canSuggestAutomatically, let target = preview.lines.last {
                    Text("Reply to “\(target.text)”").font(.body).lineLimit(4)
                    Text("If automatic screenshot replies are on, the keyboard can send this text to AI for suggestions.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("Check the text and speakers in the keyboard before asking for a reply.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Button(preview.canSuggestAutomatically ? "Use in keyboard" : "Review in keyboard") {
                    do {
                        guard let context else { throw TranslateIssue("Share this screenshot again.") }
                        try context.withCurrent { try ChatCaptureInbox.publish(preview) }
                        close()
                    } catch { self.error = error.localizedDescription }
                }
                .buttonStyle(.borderedProminent)
                Button("Cancel", role: .cancel, action: close)
            } else {
                ProgressView("Reading screenshot…")
                Button("Cancel", role: .cancel, action: close)
            }
        }
        .disabled(closing)
        .multilineTextAlignment(.center).padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(.regularMaterial)
        .task { await prepare() }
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
                    preview = capture
                }
            }
        } catch is CancellationError {
            return
        } catch { self.error = error.localizedDescription }
    }
}
