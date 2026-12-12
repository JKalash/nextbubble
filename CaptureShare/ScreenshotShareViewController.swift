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
    @State private var captured = false

    var body: some View {
        VStack(spacing: 16) {
            if let error {
                Label("Couldn’t read this screenshot", systemImage: "exclamationmark.circle").font(.headline)
                Text(error).font(.subheadline).foregroundStyle(.secondary)
                Button("Close", action: finish).buttonStyle(.bordered)
            } else if captured {
                Label("Screenshot ready", systemImage: "checkmark.circle.fill").font(.headline)
                Text("Return to the chat to review it in NextBubble.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Done", action: finish).buttonStyle(.borderedProminent)
            } else {
                ProgressView("Reading screenshot…")
                Button("Cancel", role: .cancel, action: finish)
            }
        }
        .multilineTextAlignment(.center).padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(.regularMaterial)
        .task { await prepare() }
    }

    private func prepare() async {
        do {
            guard let image = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }) else {
                throw TranslateIssue("Share one screenshot that shows the conversation.")
            }
            let capture = try await ChatScreenshotOCR.capture(from: image)
            try Task.checkCancellation()
            try ChatCaptureInbox.publish(capture)
            captured = true
        } catch is CancellationError {
            return
        } catch { self.error = error.localizedDescription }
    }
}
