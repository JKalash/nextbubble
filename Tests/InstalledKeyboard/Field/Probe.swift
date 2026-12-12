import SwiftUI

@main struct Probe: App {
    @State private var text = ""
    @State private var sharing = false

    var body: some Scene {
        WindowGroup {
            VStack {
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
        UIActivityViewController(activityItems: [SampleChat.image()], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
