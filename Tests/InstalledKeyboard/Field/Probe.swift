import SwiftUI

@main struct Probe: App {
    @State private var text = ""
    @State private var copied = false
    @State private var sharing = false

    var body: some Scene {
        WindowGroup {
            VStack {
                if ProcessInfo.processInfo.arguments.contains("-copyPractice") {
                    Button(copied ? "Test word copied" : "Copy test word") {
                        UIPasteboard.general.string = "popcorn"
                        copied = UIPasteboard.general.string == "popcorn"
                    }
                }
                if ProcessInfo.processInfo.arguments.contains("-share") {
                    Button("Share sample") { sharing = true }
                        .sheet(isPresented: $sharing) { SampleShare() }
                }
                TextField("Type here", text: $text)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .padding().background(.secondary.opacity(0.2)).padding()
            }
        }
    }
}

private struct SampleShare: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let image: UIImage
        if let encoded = ProcessInfo.processInfo.environment["PRACTICE_IMAGE"] {
            guard let bytes = Data(base64Encoded: encoded), let screenshot = UIImage(data: bytes) else {
                preconditionFailure("Missing simulator practice screenshot")
            }
            image = screenshot
        } else {
            image = SampleChat.image()
        }
        return UIActivityViewController(activityItems: [image], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
