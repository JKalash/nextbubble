#if !targetEnvironment(simulator)
#error("Test host is simulator-only")
#endif
import SwiftUI
import UIKit

@MainActor final class Field: NSObject, UITextDocumentProxy, ObservableObject {
    @Published var text = ""
    var documentIdentifier = UUID()
    var documentContextBeforeInput: String? { highlighted ? "" : text }
    var documentContextAfterInput: String? { "" }
    var documentInputMode: UITextInputMode? { nil }
    @Published var highlighted = false
    var selectedText: String? { highlighted ? text : nil }
    var hasText: Bool { !text.isEmpty }
    func insertText(_ value: String) {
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
        if body["kind"] as? String == "translation" {
            let text = body["text"] as! String
            let result: String
            switch text {
            case "Can we meet tomorrow?":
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
        let messages = body["history"] as! [[String:String]]
        let texts = messages.map { $0["text"]! }
        let when = texts.contains("i finish work at 5") ? "5" : "3"
        let short = texts.last == "yeah"
        if short {
            precondition(texts == ["tea", "yeah"])
            precondition(messages.map { $0["speaker"] } == ["me","them"])
        }
        let content = texts == ["¿Estás libre mañana?"] ?
            Coaching(read:"They’re asking about tomorrow.",nextMove:"Check the time.",replies:[
                Suggestion(style:"Check",reply:"¿A qué hora?",meaning:"What time?"),
                Suggestion(style:"Maybe",reply:"Te confirmo luego",meaning:"I’ll confirm later"),
                Suggestion(style:"Decline",reply:"Mañana no puedo",meaning:"I can’t tomorrow")]) :
            Coaching(read:short ? "Mira agreed to tea." : "Mira is asking about coffee.",
            nextMove:"Check what time works for both of you.",
            replies:[Suggestion(style:"Check", reply:short ? "what kind of tea?" : "coffee after \(when)?", meaning:""),
                     Suggestion(style:"Maybe", reply:"can i confirm later?", meaning:""),
                     Suggestion(style:"Decline", reply:"another day?", meaning:"")])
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
        if let message = ["highlight":"Can we meet tomorrow?", "dictated":"um can we can we meet?",
                          "foreign":"¿Estás libre mañana?"][scenario] {
            prefs.automaticSelections = scenario == "foreign"
            host.field.text = message
            host.field.highlighted = true
        }
        if scenario == "draft" || scenario == "rewrite" {
            prefs.setAutomaticReplies(false,pasteboardVersion:board.changeCount)
            host.field.text = scenario == "draft" ? "Can we meet tomorrow?" : "um can we can we meet?"
        }
        try! Vault.save(prefs)
        if scenario == "screen" {
            let item = ChatCapture(title:"Mira",lines:[
                .init(speaker:.them,text:"still around this afternoon?"),
                .init(speaker:.me,text:"i finish work at 3"),
                .init(speaker:.them,text:"coffee at 3 by the station?")])
            try! ChatCaptureInbox.publish(item)
        }
        keyboard.appear()
        if scenario == "spanish" {
            let sample = KeyboardPracticeSample.spanish
            board.setItems([["public.utf8-plain-text":sample.message, KeyboardPracticeSample.marker:Data([1])]])
            keyboard.pasteAndSuggest(sample.message)
        } else if scenario == "short" {
            keyboard.pasteAndSuggest("yeah")
        }
    }
}

struct LabScene: View {
    @ObservedObject var keyboard: KeyboardState
    @ObservedObject var field: Field
    let scenario: String
    typealias H = KeyboardViewController.Heights
    var body: some View {
        VStack(spacing:0) {
            Text(scenario == "spanish" ? "Lucía" : "Mira").font(.headline).padding(.top)
            Text("SIMULATOR  ·  OFFLINE").font(.caption2.weight(.bold)).tracking(1).foregroundStyle(.secondary)
            Spacer()
            if scenario == "screen" {
                bubble("still around this afternoon?")
                bubble("i finish work at 5",mine:true)
                bubble("coffee at 3 by the station?")
            } else if scenario == "spanish" { bubble(KeyboardPracticeSample.spanish.message) }
            else if scenario == "short" { bubble("yeah") }
            else if scenario == "draft" || scenario == "rewrite" {
                bubble("ready when you are")
                bubble("today’s a bit tight",mine:true)
            }
            Text(field.hasText ? field.text : "Message")
                .accessibilityIdentifier("composer")
                .frame(maxWidth:.infinity,alignment:.leading).foregroundStyle(field.hasText ? .primary : .secondary)
                .padding(12).background(field.highlighted ? Color.blue.opacity(0.18) : Color.secondary.opacity(0.15),in:Capsule()).padding(12)
            KeyboardSurface(state:keyboard)
                .frame(height:keyboard.reviewing ? H.panel : H.typing + (keyboard.showsInlineReplies ? H.replies : 0))
            if scenario == "grid" { Style.keyboard.frame(height:75) }
        }
        .background(Style.paper)
        .ignoresSafeArea(.container, edges: scenario == "grid" ? .bottom : [])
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
            LabScene(keyboard:lab.keyboard,field:lab.host.field,scenario:lab.scenario)
                .preferredColorScheme(["screen","grid"].contains(lab.scenario) ? .dark : .light)
        }
    }
}
