import AppIntents
import Foundation
import UniformTypeIdentifiers

@available(iOS 18.0, *)
struct CaptureGrindrChatIntent: AppIntent {
    static let title: LocalizedStringResource = "Capture Chat Screenshot"
    static let description: IntentDescription? = IntentDescription(
        "Read the visible messages on a chat screenshot for the NextBubble keyboard."
    )
    static let openAppWhenRun = false

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    @Parameter(title: "Screenshot", supportedContentTypes: [.image])
    var screenshot: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("Capture a chat from \(\.$screenshot)")
    }

    func perform() async throws -> some IntentResult {
        try Task.checkCancellation()
        if let url = screenshot.fileURL,
           let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           size > ChatScreenshotOCR.maximumImageBytes {
            throw TranslateIssue("Choose a chat screenshot under 15 MB.")
        }
        let capturedAt = Date()
        let capture = try ChatScreenshotOCR.capture(data: screenshot.data, capturedAt: capturedAt)
        try Task.checkCancellation()
        try ChatCaptureInbox.publish(capture)
        return .result()
    }
}
