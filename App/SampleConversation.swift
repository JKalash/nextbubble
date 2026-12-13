import SwiftUI

enum SampleScenario: String, Identifiable, CaseIterable {
    case lucia, sam, dani
    var id: String { rawValue }
    var name: String {
        switch self { case .lucia: "Lucía"; case .sam: "Sam"; case .dani: "Dani" }
    }
    var hook: String {
        switch self {
        case .lucia: "They write in another language"
        case .sam: "One message isn’t enough"
        case .dani: "I need to say no, kindly"
        }
    }
    var incoming: String {
        switch self {
        case .lucia: "Me encantaría verte, pero todavía no sé si puedo el viernes."
        case .sam: "yeah 😅"
        case .dani: "any chance you could cover my saturday shift? 🙏"
        }
    }
    var followUp: (line: String, meaning: String) {
        switch self {
        case .lucia: ("me apetece verte 🙂", "I’d love to see you 🙂")
        case .sam: ("btw what time are we starting?", "Sam wants to know what time the hike starts.")
        case .dani: ("thanks for getting back to me 🙏", "Dani’s thanking you for answering.")
        }
    }
}

struct QuietPill: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Quiet.action).multilineTextAlignment(.center)
            .foregroundStyle(Quiet.paper).padding(.horizontal, 15).padding(.vertical, 7)
            .frame(minHeight: 44).background(Quiet.teal, in: Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.5)
    }
}

struct SampleBubble: View {
    let line: String
    var mine = false
    var prompt: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: line).font(Quiet.text)
                .foregroundStyle(mine ? Quiet.paper : Quiet.ink)
            if let prompt { Text(prompt).font(Quiet.kicker).foregroundStyle(Quiet.deep) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(mine ? Quiet.teal : Quiet.bubble,
                    in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: mine ? 18 : 5,
                                               bottomTrailingRadius: mine ? 5 : 18, topTrailingRadius: 18))
    }
}

/// A closed, fictional chat. All wording is held in this view until dismissal.
/// There is no pasteboard write, account, model request or learning in this path.
struct SampleConversation: View {
    let scene: SampleScenario
    let leave: () -> Void
    let setup: () -> Void
    let practise: () -> Void
    @State private var copied = false
    @State private var draft = ""
    @State private var applied: Insertion?
    @State private var first: String?
    @State private var finished = false
    @State private var previewReady = false
    @State private var kept = false
    @State private var numbers = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.dynamicTypeSize) private var size

    private struct Insertion {
        let previous: String
        let suggestion: String
    }

    private struct Example {
        let original: String
        let spanish: String
        let meaning: String
        init(_ original: String, _ spanish: String, _ meaning: String) {
            self.original = original
            self.spanish = spanish
            self.meaning = meaning
        }
    }
    private static let examples = [
        Example("maybe saturday instead?", "quizá el sábado mejor?", "Maybe Saturday instead?"),
        Example("no rush, let me know", "sin prisa, avísame", "No rush, let me know."),
        Example("what about sunday?", "y el domingo?", "What about Sunday?"),
        Example("maybe saturday?", "quizá el sábado?", "Maybe Saturday?"),
        Example("i can wait", "puedo esperar", "I can wait."),
        Example("no worries", "no pasa nada", "No worries.")
    ]
    private var message: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var empty: Bool { message.isEmpty }
    private var example: Example? { Self.examples.first { $0.original == message.lowercased() } }
    private var animation: Animation? { reduce ? nil : .easeInOut(duration: 0.24) }
    private var canSend: Bool { copied && !empty && (scene != .lucia || first != nil || kept || applied != nil || example == nil) }

    var body: some View {
        VStack(spacing: 0) {
            top
            Divider()
            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Spacer(minLength: 0)
                        transcript
                        composer
                        keyboard
                    }.frame(minHeight: geo.size.height)
                }
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(.bottom)
            }
        }
        .font(Quiet.text).foregroundStyle(Quiet.ink)
        .background(Quiet.chat.ignoresSafeArea())
        .tint(Quiet.teal).buttonStyle(.plain)
        .task(id: draft) {
            guard scene == .lucia, !empty, applied == nil, !kept, first == nil else { return }
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            withAnimation(animation) { previewReady = true }
        }
        .sheet(isPresented: $finished) {
            result
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .interactiveDismissDisabled()
                .modifier(ConversationPrivacyCover())
        }
    }

    private var top: some View {
        HStack(spacing: 8) {
            Button(action: leave) { Label("Back", systemImage: "chevron.left").frame(minHeight: 44) }
            Spacer(minLength: 0)
            VStack(spacing: 2) {
                Text(scene.name).font(Quiet.headline)
                Text("Offline practice · fictional chat").font(Quiet.caption).foregroundStyle(Quiet.muted)
            }.multilineTextAlignment(.center)
            Spacer(minLength: 0)
            Button("Setup", action: setup).frame(minHeight: 44)
        }
        .font(Quiet.action).padding(.horizontal, 14).padding(.vertical, 4)
        .background(Quiet.card)
    }

    private var transcript: some View {
        VStack(alignment: .leading, spacing: 7) {
            switch scene {
            case .lucia: outgoing("are you free this weekend? 🙂")
            case .sam:
                outgoing("hike sunday then")
                outgoing("should I invite jake?")
            case .dani: SampleBubble(line: "hey! quick one")
            }
            Button {
                withAnimation(animation) { copied = true }
            } label: {
                SampleBubble(line: scene.incoming, prompt: copied ? "Copied" : "Tap to copy")
                    .tourHalo(!copied, color: Quiet.teal)
            }
            .buttonStyle(TourReadableButton()).disabled(copied).accessibilityIdentifier("preview.copy")
            if let first {
                outgoing(first)
                SampleBubble(line: scene.followUp.line)
            }
        }.padding(.horizontal, 14).padding(.vertical, 10)
    }

    private func outgoing(_ line: String) -> some View {
        SampleBubble(line: line, mine: true)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Message", text: Binding(get: { draft }, set: write), axis: .vertical)
                .accessibilityIdentifier("preview.draft").lineLimit(1...4)
                .textInputAutocapitalization(.never).autocorrectionDisabled().focused($focused)
                .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 44)
                .background(Quiet.card, in: RoundedRectangle(cornerRadius: 22))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(Quiet.line))
                .disabled(!copied)
            Button {
                focused = false
                finished = true
            } label: {
                Image(systemName: "arrow.up").font(.body.bold()).frame(width: 44, height: 44)
                    .foregroundStyle(Quiet.paper).background(canSend ? Quiet.teal : Quiet.line, in: Circle())
            }
            .accessibilityLabel("Send in practice").accessibilityIdentifier("preview.send")
            .disabled(!canSend)
        }.padding(.horizontal, 12).padding(.bottom, 9)
    }

    private var keyboard: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !copied {
                Text("Tap their message to copy it.").font(Quiet.text)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Quiet.card, in: RoundedRectangle(cornerRadius: 12))
            } else if first != nil {
                meaning(scene.followUp.meaning)
                Text("Reply in your own words. This is the last turn.").foregroundStyle(Quiet.muted)
            } else if let applied {
                HStack {
                    Text("Edit the text or tap ↑ to send in practice.")
                    Spacer()
                    Button("Undo") {
                        self.applied = nil
                        draft = applied.previous
                        focused = false
                        previewReady = true
                    }.font(Quiet.action).frame(minHeight: 44).accessibilityIdentifier("preview.undo")
                }
            } else if !empty && scene != .lucia {
                Text("Your own draft. Tap ↑ to send in practice.").padding(8)
            } else {
                switch scene {
                case .lucia: lucia
                case .sam: SamPreview(insert: insert)
                case .dani: DaniPreview(insert: insert)
                }
            }
            if focused {
                Button("Hide keyboard") { focused = false }.font(Quiet.action).frame(minHeight: 44)
            } else if !size.isAccessibilitySize {
                keys
            }
        }
        .padding(7).background(Quiet.keys)
    }

    private func meaning(_ text: String) -> some View {
        Text(text).font(Tour.meaning(16)).foregroundStyle(Quiet.clay)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var lucia: some View {
        if kept {
            Text("Your original is in the box. Edit it or tap ↑ to send in practice.").padding(8)
        } else if let example, previewReady {
            VStack(alignment: .leading, spacing: 6) {
                Text("Spanish preview").font(Quiet.kicker).foregroundStyle(Quiet.deep)
                Text(example.spanish).font(Quiet.headline)
                meaning(example.meaning)
                Text("Only the Spanish goes into your message.").font(Quiet.caption).foregroundStyle(Quiet.muted)
                HStack {
                    Button("Use Spanish") { insert(example.spanish) }.buttonStyle(QuietPill())
                        .accessibilityIdentifier("preview.apply")
                    Button("Keep mine") { kept = true; focused = false }
                        .font(Quiet.action).padding(.horizontal, 10).frame(minHeight: 44)
                        .accessibilityIdentifier("preview.keep")
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Quiet.mint, in: RoundedRectangle(cornerRadius: 16))
        } else if !empty && !previewReady {
            ProgressView("Checking the sample…").padding(10)
        } else {
            VStack(alignment: .leading, spacing: 5) {
                if empty {
                    meaning("I’d love to see you, but I don’t know yet if I can on Friday.")
                    Text("Friday is still open").font(Quiet.label).foregroundStyle(Quiet.muted)
                    Text("Write in English or try a sample draft.").padding(.top, 5)
                } else {
                    Text("This preview only translates sample lines. Keep your wording or try one of these.")
                }
                ForEach(Self.examples.prefix(2), id: \.original) { option in
                    Button { write(option.original); focused = false } label: {
                        Text(option.original).fontWeight(.semibold).foregroundStyle(Quiet.deep)
                            .padding(.horizontal, 14).frame(minHeight: 44).background(Quiet.mint, in: Capsule())
                    }
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Quiet.card, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func write(_ value: String) {
        previewReady = false
        draft = String(value.prefix(500))
        if draft.isEmpty { applied = nil; kept = false }
    }

    private func insert(_ suggestion: String) {
        focused = false
        applied = Insertion(previous: draft, suggestion: suggestion)
        draft = suggestion
    }

    private var keys: some View {
        VStack(spacing: 7) {
            keyRow(numbers ? "1234567890" : "qwertyuiop")
            keyRow(numbers ? "-/:;()$&@" : "asdfghjkl").padding(.horizontal, 16)
            HStack(spacing: 5) {
                keyRow(numbers ? ".,?!'’#" : "zxcvbnm")
                Button {
                    if !draft.isEmpty { write(String(draft.dropLast())) }
                } label: {
                    Image(systemName: "delete.left").frame(width: 46, height: 41)
                        .background(Quiet.stone, in: RoundedRectangle(cornerRadius: 8))
                }.accessibilityLabel("Delete")
            }.padding(.leading, 32)
            HStack(spacing: 5) {
                Button(numbers ? "ABC" : "123") { numbers.toggle() }.frame(width: 66, height: 42)
                    .background(Quiet.stone, in: RoundedRectangle(cornerRadius: 8))
                Button { write(draft + " ") } label: {
                    Text("space").frame(maxWidth: .infinity, minHeight: 42)
                        .background(Quiet.key, in: RoundedRectangle(cornerRadius: 8))
                }
                Button("return") { write(draft + "\n") }.frame(width: 86, height: 42)
                    .background(Quiet.stone, in: RoundedRectangle(cornerRadius: 8))
            }.font(Quiet.caption)
        }
        .allowsHitTesting(copied).accessibilityHidden(true)
    }

    private func keyRow(_ letters: String) -> some View {
        HStack(spacing: 5) {
            ForEach(Array(letters), id: \.self) { letter in
                Button { write(draft + String(letter)) } label: {
                    Text(String(letter)).font(.title3).frame(maxWidth: .infinity, minHeight: 41)
                        .background(Quiet.key, in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private var result: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                let changed = applied.map { $0.suggestion != message } ?? false
                Text(changed ? "You made it your own." : "That’s your conversation.")
                    .font(Quiet.sans(25, .semibold, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
                outgoing(message)
                Text(changed
                     ? "You changed the wording. With learning on, the keyboard can pick up repeated edits. This exercise stays here."
                     : "That was practice. Nothing went to another person.")
                    .font(Quiet.text).foregroundStyle(Quiet.muted)
                if first == nil {
                    Button {
                        first = message
                        write("")
                        finished = false
                    } label: { Text("Try one more turn").frame(maxWidth: .infinity) }
                        .buttonStyle(QuietPill()).accessibilityIdentifier("preview.more")
                }
                Button(action: setup) {
                    Text("Put it in my keyboard").font(Quiet.headline).frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(Quiet.paper).background(Quiet.ink, in: Capsule())
                }
                Button("Try another situation", action: leave).frame(maxWidth: .infinity, minHeight: 44)
                Button("Start my own chat", action: practise).frame(maxWidth: .infinity, minHeight: 44)
            }.padding(20)
        }.background(Quiet.paper.ignoresSafeArea()).tint(Quiet.deep)
    }
}
