import AppKit

/// End-to-end recognition probes. Rendering is deterministic, Vision results can change with macOS.
/// All images are generated in memory. There is intentionally no file or photo-library input.
private struct Screen {
    enum Layout: String {
        case chat, practice, partialPractice, scrolledPractice, similarChat, hike, online, group, twoNames, twoTitles, unknownSender
        case namedRow, centeredRow, crop, clipped, outgoing, protectedText, timeAnswer, composerInBubble, typing
    }
    let layout: Layout
    let width: Int
    let height: Int
    let spanish: Bool
    let dark: Bool

    init(_ layout: Layout = .chat, _ width: Int = 1170, _ height: Int = 2532,
         spanish: Bool = false, dark: Bool = false) {
        self.layout = layout
        self.width = width
        self.height = height
        self.spanish = spanish
        self.dark = dark
    }

    var description: String {
        "\(layout.rawValue) \(spanish ? "es" : "en") \(dark ? "dark" : "light") \(width)×\(height)"
    }

    var mine: String { spanish ? "Trabajo hasta las cinco" : "I work until five" }
    var theirs: String { spanish ? "¿Café a las seis?" : "Coffee at six?" }

    func render() throws -> Data {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else { throw Failure.render }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = graphics
        let w = CGFloat(width), h = CGFloat(height)
        (dark ? NSColor.black : NSColor.white).setFill()
        NSRect(x: 0, y: 0, width: w, height: h).fill()
        enum Alignment { case left, right, center, clipped }
        func draw(_ line: String, _ alignment: Alignment, _ y: CGFloat, bubble: Bool = false, size: CGFloat = 0.043) {
            let text = NSAttributedString(string: line, attributes: [
                .font: NSFont.systemFont(ofSize: size * w),
                .foregroundColor: dark ? NSColor.white : NSColor.black
            ])
            let bounds = text.size()
            let x: CGFloat = switch alignment {
            case .left: 0.09 * w
            case .right: 0.91 * w - bounds.width
            case .center: (w - bounds.width) / 2
            case .clipped: -0.07 * w
            }
            let frame = NSRect(origin: NSPoint(x: x, y: h * (1 - y) - bounds.height / 2), size: bounds)
            if bubble {
                NSColor(calibratedWhite: dark ? 0.18 : 0.91, alpha: 1).setFill()
                let rect = frame.insetBy(dx: -0.024 * w, dy: -0.014 * w)
                NSBezierPath(roundedRect: rect, xRadius: 0.03 * w, yRadius: 0.03 * w).fill()
            }
            text.draw(in: frame)
        }

        switch layout {
        case .practice, .partialPractice, .scrolledPractice:
            if layout != .scrolledPractice { draw("A practice chat", .left, 0.16, size: 0.033) }
            for (index, line) in ChatCapture.practiceMessages.enumerated() {
                if layout == .partialPractice && index == 2 { continue }
                if layout == .scrolledPractice && index < 2 { continue }
                draw(line, index == 1 ? .right : .left, 0.22 + 0.07 * CGFloat(index), bubble: true, size: 0.037)
            }
            draw("Take a screenshot now.", .left, 0.53, size: 0.035)
            guard let data = bitmap.representation(using: .png, properties: [:]) else { throw Failure.render }
            return data
        case .online:
            draw("Sam", .center, 0.071)
            draw("Online", .center, 0.111, size: 0.033)
        case .group:
            draw("Weekend", .center, 0.071)
            draw(spanish ? "3 participantes" : "3 members", .center, 0.111, size: 0.033)
        case .twoNames:
            draw("Sam & Alex", .center, 0.08)
        case .twoTitles:
            draw("Sam", .center, 0.071)
            draw("Jamie", .center, 0.111)
        case .unknownSender:
            draw(spanish ? "Desconocido" : "Unknown sender", .center, 0.08)
        default:
            draw("Sam", .center, 0.08)
        }
        if layout == .similarChat {
            draw(ChatCapture.practiceMessages[0], .left, 0.26, bubble: true)
            draw(ChatCapture.practiceMessages[1], .right, 0.49, bubble: true)
        } else if layout == .hike {
            draw("hike saturday or sunday?", .right, 0.20, bubble: true)
            draw("sunday’s better", .left, 0.29, bubble: true)
            draw("should I invite jake?", .right, 0.39, bubble: true)
            draw("yeah 😅", .left, 0.49, bubble: true)
        } else {
            draw(mine, .right, 0.30, bubble: true)
            draw(theirs, .left, 0.49, bubble: true)
        }
        if layout == .namedRow { draw("Jamie:", .left, 0.415, size: 0.036) }
        if layout == .centeredRow { draw("Maybe later", .center, 0.40) }
        if layout == .clipped { draw("Wait until eight", .clipped, 0.40, bubble: true) }
        if layout == .protectedText { draw("Code 312841", .left, 0.40, bubble: true) }
        if layout == .timeAnswer { draw("7:15", .left, 0.59, bubble: true) }
        if layout == .composerInBubble {
            draw("Type a message", .left, 0.60, bubble: true)
            draw("Actually cancel", .left, 0.71, bubble: true)
        }
        if layout == .outgoing { draw("Let me check", .right, 0.62, bubble: true) }
        if layout == .typing {
            draw("Unsent private draft", .left, 0.60)
            draw("later", .center, 0.66)
            draw("q w e r t y u i o p", .center, 0.715, size: 0.06)
            draw("a s d f g h j k l", .center, 0.774, size: 0.06)
            draw("z x c v b n m", .center, 0.833, size: 0.06)
            draw("123", .left, 0.89)
            draw("return", .right, 0.89)
        } else {
            draw(spanish ? "Escribe un mensaje" : "Type a message", .left, 0.92)
        }

        var image = bitmap
        if layout == .crop {
            guard let crop = bitmap.cgImage?.cropping(to: CGRect(x: 0, y: h * 0.16, width: w, height: h * 0.47))
            else { throw Failure.render }
            image = NSBitmapImageRep(cgImage: crop)
        }
        guard let data = image.representation(using: .png, properties: [:]) else { throw Failure.render }
        return data
    }

    enum Failure: Error { case render, transcript, unexpectedEligibility, attribution, ambiguousName }

    func check() throws {
        let data = try render()
        if layout == .partialPractice || layout == .scrolledPractice {
            do {
                _ = try ChatScreenshotOCR.capture(data: data, shared: true)
                throw Failure.unexpectedEligibility
            } catch let error as TranslateIssue where error.message.contains("four practice messages") {
                return
            }
        }
        let result = try ChatScreenshotOCR.capture(data: data, shared: true)
        if layout == .practice {
            guard result.isPracticeShare, result.lines.map(\.speaker) == [.them, .me, .them, .them],
                  !result.canSuggestAutomatically else { throw Failure.unexpectedEligibility }
            return
        }
        if layout == .hike {
            // Vision can drop the face and straighten the apostrophe. Require
            // the actual question, answer and speaker order in either case.
            guard result.lines.map(\.speaker) == [.me, .them, .me, .them] else { throw Failure.attribution }
            let texts = result.lines.map { $0.text.lowercased().replacingOccurrences(of:"’",with:"'") }
            guard texts[0] == "hike saturday or sunday?", texts[1] == "sunday's better",
                  texts[2] == "should i invite jake?", ["yeah", "yeah 😅", "yeah😅"].contains(texts[3]),
                  !result.needsQuestion else { throw Failure.transcript }
            let answer = ChatCapture(title:result.title,lines:[result.lines[3]],clearSharedScreen:true)
            guard answer.needsQuestion, !answer.canSuggestAutomatically else { throw Failure.unexpectedEligibility }
            return
        }
        guard !result.isPracticeShare else { throw Failure.unexpectedEligibility }
        if layout == .similarChat {
            guard result.lines.count == 2, result.title == "Sam" else { throw Failure.transcript }
            return
        }
        guard result.lines.contains(where: { $0.text == mine && $0.speaker == .me }),
              result.lines.contains(where: { $0.text == theirs && $0.speaker == .them }) else { throw Failure.transcript }
        // Unclear senders, cut-off lines and codes are left out without asking.
        let clear = [.chat, .online, .namedRow, .clipped, .protectedText].contains(layout)
        guard result.canSuggestAutomatically == clear else { throw Failure.unexpectedEligibility }
        switch layout {
        case .practice, .partialPractice, .scrolledPractice, .similarChat, .hike: break
        case .chat, .online, .crop:
            guard result.lines.map(\.text) == [mine, theirs], result.title == (clear ? "Sam" : nil)
            else { throw Failure.transcript }
        case .unknownSender, .twoTitles, .group, .twoNames:
            guard result.title == nil else { throw Failure.ambiguousName }
        case .namedRow, .clipped:
            guard !result.lines.contains(where: { $0.speaker == .unknown }),
                  result.thread.turns.map(\.text) == [mine, theirs] else { throw Failure.attribution }
        case .centeredRow:
            guard result.lines.contains(where: { $0.speaker == .unknown }),
                  result.thread.turns.map(\.text) == [mine, theirs] else { throw Failure.attribution }
        case .outgoing:
            guard result.lines.last?.speaker == .me else { throw Failure.attribution }
        case .typing:
            guard result.lines.map(\.text) == [mine, theirs] else { throw Failure.transcript }
        case .timeAnswer:
            guard result.lines.last?.text == "7:15", result.lines.last?.speaker == .them else { throw Failure.transcript }
        case .composerInBubble:
            guard result.lines.suffix(2).map(\.text) == ["Type a message", "Actually cancel"] else { throw Failure.transcript }
        case .protectedText:
            guard !result.lines.contains(where: { $0.text.contains("312841") }) else { throw Failure.transcript }
        }
    }
}

@main
struct ScreenshotChecks {
    static func main() {
        let fixtures: [Screen] = [
            .init(.practice, 750, 1334), .init(.practice, 1320, 2868),
            .init(.partialPractice), .init(.scrolledPractice, dark: true), .init(.similarChat),
            .init(.hike, 750, 1334), .init(.hike, 1320, 2868, dark: true),
            .init(.chat, 750, 1334), .init(.chat, dark: true),
            .init(.chat, 1125, 2436, spanish: true), .init(.chat, 1290, 2796, spanish: true, dark: true),
            .init(.online), .init(.group), .init(.group, spanish: true, dark: true),
            .init(.twoNames), .init(.twoTitles, dark: true), .init(.unknownSender),
            .init(.unknownSender, spanish: true), .init(.namedRow), .init(.centeredRow, dark: true),
            .init(.crop, spanish: true), .init(.clipped), .init(.outgoing, dark: true), .init(.protectedText),
            .init(.timeAnswer), .init(.composerInBubble, dark: true), .init(.typing, 1320, 2868)
        ]
        var failures = 0
        for screen in fixtures {
            do {
                try autoreleasepool { try screen.check() }
                print("PASS  \(screen.description)")
            } catch {
                failures += 1
                print("FAIL  \(screen.description) — \(error)")
            }
        }
        print("Vision screenshots passed \(fixtures.count - failures)/\(fixtures.count)")
        if failures > 0 { exit(1) }
    }
}
