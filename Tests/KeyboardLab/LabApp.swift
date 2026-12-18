#if !targetEnvironment(simulator)
#error("Test host is simulator-only")
#endif
import SwiftUI
import UIKit

@MainActor final class Field: NSObject, UITextDocumentProxy, ObservableObject {
    @Published var text = ""
    var documentIdentifier = UUID()
    var returnKeyType: UIReturnKeyType = .default
    var enablesReturnKeyAutomatically = false
    var documentContextBeforeInput: String? { highlighted ? "" : text }
    var documentContextAfterInput: String? { "" }
    var documentInputMode: UITextInputMode? { nil }
    @Published var highlighted = false
    var selectedText: String? { highlighted ? text : nil }
    var hasText: Bool { !text.isEmpty }
    var rejectNextInsertion = false
    func insertText(_ value: String) {
        if rejectNextInsertion { rejectNextInsertion = false; return }
        if highlighted { text = value; highlighted = false }
        else { text += value }
    }
    func deleteBackward() { if hasText { text.removeLast() } }
    func adjustTextPosition(byCharacterOffset offset: Int) { fatalError("Unexpected cursor move") }
    func setMarkedText(_ markedText: String, selectedRange: NSRange) { fatalError("Unexpected marked text") }
    func unmarkText() { fatalError("Unexpected marked text") }
}

@MainActor final class InputHost: UIInputViewController {
    let field = Field()
    override var textDocumentProxy: UITextDocumentProxy { field }
    override var hasFullAccess: Bool { ProcessInfo.processInfo.environment["LAB_SCENARIO"] != "restricted" }
    override var needsInputModeSwitchKey: Bool { false }
}

private final class Fixture: URLProtocol {
    // Each UI case launches a new process. Fail if recovering one result
    // resubmits the other, or if the retry includes different text.
    private static let lock = NSLock()
    private static var calls = [String:Int]()
    private func simulateFailure(_ scenario: String, _ body: [String:Any]) -> Bool {
        let preview = scenario.hasPrefix("retryPreview")
        guard preview || scenario.hasPrefix("partial") else { return false }
        let kind = body["kind"] as! String
        let counter = preview && body["language"] as? String == "en" ? "english" : kind
        let attempt = Self.lock.withLock {
            Self.calls[counter,default:0] += 1
            return Self.calls[counter]!
        }
        let translation = kind == "translation"
        if scenario == "partialDraft" { precondition(translation) }
        let pending = scenario == "partialPending"
        let target = pending ? kind : scenario.hasPrefix("partialReply") ? "reply" : "translation"
        precondition(attempt <= (kind == target && !scenario.hasSuffix("Limit") ? 2 : 1))
        if scenario == "retryPreviewAutomatic" && body["text"] as? String == "¿Estás libre mañana?" {
            precondition(translation && attempt == 1)
            return false
        }
        if preview {
            let polish = scenario == "retryPreviewPolish"
            precondition(translation && (body["polish"] as? Bool ?? false) == polish)
            precondition(body["language"] as? String == (polish ? "en" : "es"))
            let text = polish ? "um can we can we meet?" :
                (scenario == "retryPreviewAutomatic" ? "Can we meet tomorrow" : "Can we meet tomorrow?")
            precondition(body["text"] as? String == text)
        } else if translation {
            precondition(body["text"] as? String == "¿Estás libre mañana?" && body["language"] as? String == "en")
        } else {
            let history = body["history"] as! [[String:String]]
            precondition(kind == "reply" && history.map { $0["text"] } == ["¿Estás libre mañana?"])
        }
        guard kind == target, attempt == 1 else { return false }
        let status = pending || scenario.hasSuffix("Limit") ? 429 : ["partialStream","retryPreviewPolish"].contains(scenario) ? 200 : 503
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        let reset = formatter.string(from: Date().addingTimeInterval(3600))
        let payload = status == 200 ? "data: {\"choices\":[{\"delta\":{\"content\":\"unfinished words\"}}]}\n\n"
            : pending ? #"{"error":"allowance_pending"}"#
            : preview && status == 503 ? #"{"error":"allowance_unverified"}"#
            : status == 429 ? #"{"error":"daily_limit","reset":"\#(reset)"}"# : #"{"error":"capacity"}"#
        client?.urlProtocol(self,didReceive:HTTPURLResponse(url:request.url!,statusCode:status,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:Data(payload.utf8))
        client?.urlProtocolDidFinishLoading(self)
        return true
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        precondition(request.url?.host == "synthetic.invalid")
        var data = request.httpBody
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            data = try! JSONSerialization.data(withJSONObject: JSONSerialization.jsonObject(with:stream))
        }
        let body = try! JSONSerialization.jsonObject(with:data!) as! [String:Any]
        let scenario = ProcessInfo.processInfo.environment["LAB_SCENARIO"] ?? ""
        if simulateFailure(scenario, body) { return }
        if scenario.hasPrefix("arabizi") {
            let kind = body["kind"] as! String
            let count = Self.lock.withLock {
                Self.calls[kind,default:0] += 1
                return Self.calls[kind]!
            }
            precondition(count == 1 && (kind == "translation" || (kind == "reply" && scenario == "arabizi")))
        }
        if scenario.hasPrefix("dateContext") {
            let kind = body["kind"] as! String
            let count = Self.lock.withLock {
                Self.calls[kind,default:0] += 1
                return Self.calls[kind]!
            }
            precondition(count == 1 && (kind == "translation" || kind == "reply"))
        }
        if scenario.hasPrefix("longReply") {
            let kind = body["kind"] as! String
            let count = Self.lock.withLock {
                Self.calls[kind, default: 0] += 1
                return Self.calls[kind]!
            }
            precondition(count == 1 && (kind == "translation" || kind == "reply"))
        }
        if body["kind"] as? String == "translation" {
            let text = body["text"] as! String
            let result: String
            switch text {
            case "tengo una cita":
                precondition(scenario.hasPrefix("dateContext") && body["language"] as? String == "en")
                precondition(Set(body.keys) == ["kind", "language", "primary", "text"])
                result = "I have an appointment."
            case "ma ra7 2e2dar abel l 8, dont wait 3layye":
                precondition(body["language"] as? String == "en" && body["examples"] == nil)
                result = "I can’t make it before 8, don’t wait for me"
            case "ma ra7 2e2dar abel l 8, commencez sans moi":
                precondition(body["language"] as? String == "fr" && body["examples"] == nil)
                result = "Pas avant 8 h, commencez sans moi"
            case "Can we meet tomorrow?", "Can we meet tomorrow":
                precondition(body["language"] as? String == "es")
                result = "¿Quedamos mañana?"
            case "¿Estás libre mañana?":
                precondition(body["language"] as? String == "en")
                result = "Are you free tomorrow?"
            case "um can we can we meet?":
                precondition(body["polish"] as? Bool == true)
                result = "can we meet?"
            default: preconditionFailure("Unexpected text")
            }
            let bytes = Data("data: {\"choices\":[{\"delta\":{\"content\":\"\(result)\"}}]}\n\ndata: {\"choices\":[{\"delta\":{},\"finish_reason\":\"stop\"}]}\n\n".utf8)
            client?.urlProtocol(self,didReceive:HTTPURLResponse(url:request.url!,statusCode:200,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
            client?.urlProtocol(self,didLoad:bytes)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        let messages = body["history"] as! [[String:Any]]
        let texts = messages.map { $0["text"] as! String }
        if scenario.hasPrefix("matched") {
            let count = Self.lock.withLock {
                Self.calls["reply",default:0] += 1
                return Self.calls["reply"]!
            }
            let visible = ["still around this afternoon?", "i finish work at 5", "coffee at 3 by the station?"]
            let useHistory = scenario == "matched" || (scenario == "matchedFollow" && [1,3].contains(count))
                || (scenario == "matchedRecheck" && count == 1)
            if scenario == "matchedRecheck", count > 1 {
                precondition(count == 2 && texts == [visible[0], "i finish work at 7", visible[2]])
            } else if scenario == "matchedFollow", count > 1 {
                let latest = ["Which entrance?"]
                precondition(count <= 4)
                let saved = ["only the west entrance is open"] + visible.dropLast()
                precondition(texts == (useHistory ? saved + latest : latest))
            } else {
                precondition(count == 1)
                precondition(texts == (useHistory ? ["only the west entrance is open"] + visible : visible))
            }
            precondition(body["personal"] as? [String] == (useHistory ? ["after five works for me"] : []))
        }
        if scenario == "remember" || scenario == "rememberSwitch" {
            let count = Self.lock.withLock {
                Self.calls["reply",default:0] += 1
                return Self.calls["reply"]!
            }
            precondition(count <= 2 && texts == ["still around this afternoon?", "i finish work at 5", "coffee at 3 by the station?"])
            precondition(body["personal"] as? [String] == (count == 1 ? [] : ["coffee after 5? hbb"]))
        }
        if scenario == "failedUpdate" {
            precondition(texts == ["Coffee at three?"])
            let count = Self.lock.withLock {
                Self.calls["reply",default:0] += 1
                return Self.calls["reply"]!
            }
            precondition(count <= 2 && (count == 1 || body["intent"] as? String == "later"))
            if count == 2 {
                let response = HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(#"{"error":"capacity"}"#.utf8))
                client?.urlProtocolDidFinishLoading(self)
                return
            }
        }
        if scenario == "screenDraft" {
            precondition(texts == ["still around this afternoon?", "i finish work at 5", "coffee at 3 by the station?"])
            precondition(!String(decoding:data!, as:UTF8.self).contains("running a little late"))
        }
        let share = scenario.hasPrefix("share")
        if share {
            let all = scenario == "shareAutomatic"
            precondition(texts == (all ? ["Private appointment", "I finish at five", "Coffee at six?"]
                                         : ["I finish at five", "Coffee at six?"]))
            precondition(messages.map { $0["speaker"] as? String } == (all ? ["them","me","them"] : ["me","them"]))
        }
        let when = texts.contains("i finish work at 7") ? "7" :
            (share || texts.contains("i finish work at 5") ? "5" : "3")
        let short = scenario == "short" || scenario.hasPrefix("shortScreen")
        if short {
            precondition(texts == ["tea", scenario == "short" ? "yeah 😅" : "yeah"])
            precondition(messages.map { $0["speaker"] as? String } == ["me","them"])
        }
        let content: Coaching
        if scenario.hasPrefix("dateContext") {
            precondition(messages.map { $0["speaker"] as? String } == ["me","them"])
            precondition(texts == ["alguna novedad con la persona que te gusta?", "tengo una cita"])
            precondition(body["language"] as? String == "es" && body["screenTurns"] == nil)
            precondition((messages.last?["gapBefore"] as? Bool == true) == (scenario == "dateContextGap"))
            precondition(body["examples"] as? [String] == [] && body["personal"] as? [String] == [])
            content = Coaching(read:"They answered that they have a date.", nextMove:"Ask about it.", replies:[
                Suggestion(style:"Ask",reply:"cuéntame más",meaning:"tell me more"),
                Suggestion(style:"Cheer",reply:"qué bien!",meaning:"that’s great!"),
                Suggestion(style:"Tease",reply:"ya era hora 😂",meaning:"about time 😂")])
        } else if scenario == "arabizi" {
            precondition(body["mixed"] as? Bool == true && body["language"] as? String == "en")
            precondition(texts == ["ma ra7 2e2dar abel l 8, dont wait 3layye"])
            content = Coaching(read:"They can’t make it before 8 and don’t want you to wait.",nextMove:"Acknowledge the change.",replies:[
                Suggestion(style:"Confirm",reply:"ok khalas mnebda",meaning:"OK, we’ll start."),
                Suggestion(style:"Check",reply:"text me when you’re close?",meaning:"Text me when you’re close?"),
                Suggestion(style:"Offer",reply:"want me to save you a seat?",meaning:"Want me to save you a seat?")])
        } else if texts.last == "Which entrance?" {
            let saved = texts.contains("only the west entrance is open")
            content = Coaching(read:"They’re asking where to meet.",nextMove:"Confirm the entrance.",replies:[
                Suggestion(style:"Check",reply:saved ? "west, the others are closed" : "let me check",meaning:""),
                Suggestion(style:"Maybe",reply:"want me to meet you outside?",meaning:""),
                Suggestion(style:"Decline",reply:"not sure yet",meaning:"")])
        } else if scenario.hasPrefix("longReply") {
            precondition(texts == ["¿Estás libre mañana?"])
            content = Coaching(read:"They’re asking about tomorrow.",nextMove:"Check the time.",replies:[
                Suggestion(style:"Check",reply:"¿A qué hora?",meaning:"What time?"),
                Suggestion(style:"Maybe",reply:"Según cómo vaya el día",meaning:"It depends on how the day goes. I can’t give you a definite answer yet, so please don’t take this as a promise that I can make it tomorrow."),
                Suggestion(style:"Decline",reply:"Mañana no puedo, pero si quieres lo dejamos para otro día y te escribo cuando sepa cómo tengo la semana.",
                           meaning:"I can’t tomorrow, but we can try another day if you like. I’ll text you when I know my schedule.")])
        } else if texts == ["¿Estás libre mañana?"] {
            content = Coaching(read:"They’re asking about tomorrow.",nextMove:"Check the time.",replies:[
                Suggestion(style:"Check",reply:"¿A qué hora?",meaning:"What time?"),
                Suggestion(style:"Maybe",reply:"Te confirmo luego",meaning:"I’ll confirm later"),
                Suggestion(style:"Decline",reply:"Mañana no puedo",meaning:"I can’t tomorrow")])
        } else {
            content = Coaching(read:short ? "Mira agreed to tea." : "Mira is asking about coffee.",
                               nextMove:"Check what time works for both of you.",
            replies:[Suggestion(style:"Check", reply:short ? "what kind of tea?" : "coffee after \(when)?", meaning:""),
                     Suggestion(style:"Maybe", reply:"can i confirm later?", meaning:""),
                     Suggestion(style:"Decline", reply:"another day?", meaning:"")])
        }
        let json = String(decoding:try! JSONEncoder().encode(content),as:UTF8.self)
        let result = try! JSONSerialization.data(withJSONObject:["choices":[["message":["content":json]]]])
        let response = HTTPURLResponse(url:request.url!,statusCode:200,httpVersion:nil,headerFields:nil)!
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:result)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor final class Lab: ObservableObject {
    let host = InputHost()
    let board = UIPasteboard.withUniqueName()
    let keyboard: KeyboardState
    let scenario = ProcessInfo.processInfo.environment["LAB_SCENARIO"] ?? "empty"
    init() {
        // Each run creates a different private pasteboard. Its change count can
        // equal the last processed version on a previous lab board.
        UserDefaults.standard.removeObject(forKey:"lastAutomaticPasteboardVersion")
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Fixture.self]
        let session = URLSession(configuration:config)
        keyboard = KeyboardState(pasteboard:board) { AIClient(settings:$0,session:session,voice:nil) }
        keyboard.owner = host
        let limits = Allowance(reply:10,guidance:2,translation:40)
        let account = LiveAccount(accountID:UUID(),paid:false,productID:nil,remaining:limits,cap:limits,
                                  plus:limits,expires:Date().addingTimeInterval(3600),reset:Date())
        try! LiveSession(token:UUID().uuidString,account:account,host:LiveService.host,consent:true).save()
        var prefs = Preferences()
        prefs.primary = .en
        prefs.setAutomaticReplies(true,pasteboardVersion:board.changeCount)
        if scenario == "arabiziOnly" { prefs.primary = .fr }
        if let message = ["arabizi":"ma ra7 2e2dar abel l 8, dont wait 3layye",
                          "arabiziOnly":"ma ra7 2e2dar abel l 8, commencez sans moi",
                          "highlight":"Can we meet tomorrow?", "dictated":"um can we can we meet?",
                          "foreign":"¿Estás libre mañana?", "partialStream":"¿Estás libre mañana?",
                          "longReplySelection":"¿Estás libre mañana?"][scenario] {
            prefs.automaticSelections = ["foreign", "partialStream", "longReplySelection","arabizi","arabiziOnly"].contains(scenario)
            host.field.text = message
            host.field.highlighted = true
        }
        if scenario.hasPrefix("retryPreview") {
            host.field.text = scenario == "retryPreviewPolish" ? "um can we can we meet?" : "Can we meet tomorrow?"
            host.field.highlighted = scenario == "retryPreviewSelection"
            prefs.setAutomaticReplies(scenario == "retryPreviewAutomatic",pasteboardVersion:board.changeCount)
        }
        if scenario == "draft" || scenario == "rewrite" {
            prefs.setAutomaticReplies(false,pasteboardVersion:board.changeCount)
            host.field.text = scenario == "draft" ? "Can we meet tomorrow?" : "um can we can we meet?"
        }
        if ["screenDraft", "longReplyDraft", "longReplyRejected"].contains(scenario) {
            host.field.text = "running a little late"
            host.field.rejectNextInsertion = scenario == "longReplyRejected"
        }
        if scenario == "draftIncoming" || scenario == "partialDraft" { host.field.text = "Can we meet tomorrow?" }
        if scenario == "search" {
            host.field.returnKeyType = .search
            host.field.enablesReturnKeyAutomatically = true
        }
        if scenario == "shareAutomatic" || scenario.hasPrefix("matched") || scenario.hasPrefix("shortScreen") {
            prefs.automaticScreenshotsSince = Date()
        }
        try! Vault.save(prefs)
        if scenario.hasPrefix("dateContext") {
            var lines: [ChatCapture.Line] = [.init(speaker:.me,text:"alguna novedad con la persona que te gusta?")]
            if scenario == "dateContextGap" { lines.append(.init(speaker:.unknown,text:"omitted topic change")) }
            lines.append(.init(speaker:.them,text:"tengo una cita"))
            try! ChatCaptureInbox.publish(ChatCapture(title:"Luz", lines:lines))
        }
        if ["screen","screenDraft","remember","rememberSwitch"].contains(scenario) {
            let item = ChatCapture(title:"Mira",lines:[
                .init(speaker:.them,text:"still around this afternoon?"),
                .init(speaker:.me,text:scenario == "screen" ? "i finish work at 3" : "i finish work at 5"),
                .init(speaker:.them,text:"coffee at 3 by the station?")])
            try! ChatCaptureInbox.publish(item)
        }
        if scenario.hasPrefix("matched") {
            var chat = SavedChat(name:scenario == "matchedLong" ? String(repeating:"Long name ",count:7) : "Mira")
            chat.add(.me,"only the west entrance is open",language:.en)
            chat.add(.them,"still around this afternoon?",language:.en)
            chat.add(.me,"i finish work at 5",language:.en)
            chat.remember(.init(id:UUID(),text:"after five works for me"))
            try! SavedChatStore.keychain.save(chat)
            if scenario == "matchedDuplicate" {
                var other = SavedChat(name:"Mira")
                other.add(.them,"Meet by the library",language:.en)
                try! SavedChatStore.keychain.save(other)
            }
            let shot = ChatCapture(title:chat.name,lines:[
                .init(speaker:.them,text:"still around this afternoon?"),
                .init(speaker:.me,text:"i finish work at 5"),
                .init(speaker:.them,text:"coffee at 3 by the station?")],clearSharedScreen:true)
            try! ChatCaptureInbox.publish(shot)
        }
        if scenario.hasPrefix("shortScreen") {
            var lines: [ChatCapture.Line] = [.init(speaker:.unknown,text:"excluded"), .init(speaker:.them,text:"yeah")]
            if scenario == "shortScreenGap" { lines.insert(.init(speaker:.me,text:"cancel the trip?"),at:0) }
            let item = try! ChatCapture(title:"Mira",lines:lines).reviewedForKeyboard()
            try! ChatCaptureInbox.publish(item)
        }
        if scenario == "shareSignedOut" {
            try! LiveSession.current()!.remove()
            if let pending = try! ChatCaptureInbox.latest() { _ = try! ChatCaptureInbox.consume(pending) }
        }
        keyboard.appear()
        if scenario == "draftIncoming" || scenario == "retryPreviewAutomatic" || (scenario.hasPrefix("partial") && scenario != "partialStream") {
            board.string = "¿Estás libre mañana?"
            keyboard.openClipboardIfEnabled()
        } else if ["longReply", "longReplyDraft", "longReplyRejected", "longReplyChange", "longReplyNewCopy"].contains(scenario) {
            keyboard.pasteAndSuggest("¿Estás libre mañana?")
        } else if scenario == "spanish" {
            let sample = KeyboardPracticeSample.spanish
            board.setItems([["public.utf8-plain-text":sample.message, KeyboardPracticeSample.marker:Data([1])]])
            keyboard.pasteAndSuggest(sample.message)
        } else if scenario == "failedUpdate" {
            keyboard.pasteAndSuggest("Coffee at three?")
        } else if scenario == "short" {
            keyboard.pasteAndSuggest("yeah 😅")
        }
    }
}

/// Exercise the production Share view with an actual image provider. Only
/// the iOS share-sheet container and return to the conversation are simulated.
@MainActor private struct ShareLab: View {
    @ObservedObject var lab: Lab
    @State private var visible = true
    @State private var image = example()

    var body: some View {
        if visible {
            ScreenshotShareView(providers: [image]) {
                visible = false
                lab.keyboard.appear()
            }
        } else {
            LabScene(keyboard: lab.keyboard, field: lab.host.field, scenario: lab.scenario)
        }
    }

    private static func example() -> NSItemProvider {
        let bytes = SampleChat.image().pngData()
        let item = NSItemProvider()
        item.registerDataRepresentation(forTypeIdentifier: "public.png", visibility: .all) { completion in
            completion(bytes, nil)
            return nil
        }
        return item
    }
}

struct LabScene: View {
    @ObservedObject var keyboard: KeyboardState
    @ObservedObject var field: Field
    let scenario: String
    var copyNext: ((String) -> Void)?
    @State private var followUpCopied = false
    @State private var switchedChat = false
    typealias H = KeyboardViewController.Heights
    var reservesSystemBar: Bool { ["grid","search","draftIncoming"].contains(scenario) || scenario.hasPrefix("matched") }
    var body: some View {
        VStack(spacing:0) {
            // Keep the host title distinct from the hidden OCR title in privacy checks.
            Text(switchedChat ? "Ari" : scenario == "shareSignedOut" || scenario == "share" ? "Test chat" : scenario == "spanish" ? "Lucía" : "Mira")
                .font(.headline).padding(.top)
            Text("SIMULATOR  ·  OFFLINE").font(.caption2.weight(.bold)).tracking(1).foregroundStyle(.secondary)
            Spacer()
            if switchedChat {
                bubble("Do you still have my book?")
            } else if ["screen","screenDraft","remember","rememberSwitch"].contains(scenario) || scenario.hasPrefix("matched") {
                if scenario == "rememberSwitch", field.hasText {
                    Button("Next conversation") {
                        // Same document, different person and restored draft.
                        switchedChat = true
                        field.text = "I can bring the boo"
                        keyboard.sync()
                    }
                }
                bubble("still around this afternoon?")
                bubble(scenario == "matchedRecheck" ? "i finish work at 7" : "i finish work at 5",mine:true)
                bubble("coffee at 3 by the station?")
                if scenario == "matchedFollow" {
                    if followUpCopied {
                        bubble("coffee after 5?",mine:true)
                        bubble("Which entrance?")
                    } else if field.hasText {
                        Button("Copy next message") {
                            field.text = ""
                            keyboard.sync()
                            followUpCopied = true
                            copyNext?("Which entrance?")
                        }
                    }
                }
            } else if scenario == "spanish" { bubble(KeyboardPracticeSample.spanish.message) }
            else if scenario == "draftIncoming" || scenario.hasPrefix("partial") || scenario.hasPrefix("longReply") { bubble("¿Estás libre mañana?") }
            else if scenario == "failedUpdate" { bubble("Coffee at three?") }
            else if scenario == "short" { bubble("yeah 😅") }
            else if scenario.hasPrefix("shortScreen") { bubble("yeah") }
            else if scenario == "draft" || scenario == "rewrite" {
                bubble("ready when you are")
                bubble("today’s a bit tight",mine:true)
            }
            if scenario == "longReplyNewCopy" {
                if followUpCopied {
                    bubble("Please stop messaging me.")
                    Button("Check clipboard") { keyboard.openClipboardIfEnabled() }
                } else {
                    Button("Copy next message") {
                        followUpCopied = true
                        copyNext?("Please stop messaging me.")
                    }
                }
            }
            if scenario == "longReplyChange" {
                // Some hosts reuse the same UITextDocumentProxy between chats.
                Button(field.hasText ? "Clear host draft" : "Load host draft") {
                    field.text = field.hasText ? "" : "Different conversation"
                    keyboard.sync()
                }
            }
            Text(field.hasText ? field.text : "Message")
                .accessibilityIdentifier("composer")
                .frame(maxWidth:.infinity,alignment:.leading).foregroundStyle(field.hasText ? .primary : .secondary)
                .padding(12).background(field.highlighted ? Color.blue.opacity(0.18) : Color.secondary.opacity(0.15),in:Capsule()).padding(12)
            KeyboardSurface(state:keyboard)
                .frame(height:H.height(for:keyboard, compact:false))
            if reservesSystemBar { Style.keyboard.frame(height:75) }
        }
        .background(Style.paper)
        .ignoresSafeArea(.container, edges: reservesSystemBar ? .bottom : [])
        .safeAreaInset(edge:.bottom, spacing:0) { Color.clear.frame(height:0).background(Style.keyboard) }
    }
    func bubble(_ text:String, mine:Bool = false) -> some View {
        Text(text).padding(.horizontal,14).padding(.vertical,9)
            .background(mine ? Style.accentWash : Style.field,in:RoundedRectangle(cornerRadius:19))
            .frame(maxWidth:.infinity,alignment:mine ? .trailing : .leading).padding(.horizontal,14).padding(.vertical,3)
    }
}

@main struct LabApp: App {
    @StateObject private var lab = Lab()
    var body: some Scene {
        WindowGroup {
            if lab.scenario.hasPrefix("share") {
                ShareLab(lab: lab)
                    .preferredColorScheme(lab.scenario == "shareAutomatic" ? .light : .dark)
            } else {
                LabScene(keyboard:lab.keyboard,field:lab.host.field,scenario:lab.scenario) { message in
                    lab.board.string = message
                    // Allow a tap on the previous answer before the next timer tick.
                    if lab.scenario != "longReplyNewCopy" { lab.keyboard.openClipboardIfEnabled() }
                }
                    .preferredColorScheme(["screen","screenDraft","grid","search","draftIncoming","matched","matchedFollow","matchedRecheck"].contains(lab.scenario) ? .dark : .light)
            }
        }
    }
}
