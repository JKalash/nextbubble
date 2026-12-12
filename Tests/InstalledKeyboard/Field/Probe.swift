import SwiftUI

@main struct Probe: App {
    @State private var text = ""

    var body: some Scene {
        WindowGroup {
            TextField("Type here", text: $text)
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .padding().background(.secondary.opacity(0.2)).padding()
        }
    }
}
