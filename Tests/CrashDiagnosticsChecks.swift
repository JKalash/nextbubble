import Foundation
import Sentry

@main struct CrashDiagnosticsChecks {
    static func main() {
        let event = Event(level: .error)
        event.message = SentryMessage(formatted: "fictional private message")
        event.extra = ["draft": "fictional private draft"]
        event.tags = ["chat": "fictional name"]
        event.context = ["private": ["text": "fictional text"]]
        event.user = User(userId: "fictional-account")
        event.request = SentryRequest()
        let exception = Exception(value: "fictional message in exception", type: "NativeException")
        let frame = Frame()
        frame.vars = ["draft": "fictional"]
        frame.contextLine = "fictional private line"
        let stack = SentryStacktrace(frames: [frame], registers: ["register": "value"])
        exception.stacktrace = stack
        event.exceptions = [exception]
        let result = CrashDiagnostics.scrub(event)
        assert(result.message == nil && result.extra == nil && result.tags == nil && result.context == nil)
        assert(result.user == nil && result.request == nil)
        assert(result.exceptions?.first?.value == "Crash details omitted")
        assert(frame.vars == nil && frame.contextLine == nil && stack.registers.isEmpty)
        assert(result.exceptions?.first?.stacktrace?.frames.count == 1, "Keep symbolication frames")
        print("Sentry payload scrubbing checks passed")
    }
}
