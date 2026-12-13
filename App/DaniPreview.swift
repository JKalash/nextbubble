import Accessibility
import SwiftUI

/// The shift and relationship are fictional. Nothing in this strip touches
/// the clipboard, saved chats, a live service or the user's learning profile.
struct DaniPreview: View {
    let insert: (String) -> Void
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var intent: Intent?
    @State private var relationship = Relationship.unspecified
    @State private var index = 0
    @State private var thinking = false

    private enum Relationship: String, CaseIterable {
        case unspecified = "Not saying", friend = "Friend", colleague = "Colleague", manager = "Manager"
    }

    private enum Intent: String, CaseIterable {
        case yes = "Say yes", open = "Keep it open", no = "Say no kindly"

        func replies(for relationship: Relationship) -> [String] {
            switch self {
            case .yes:
                ["yeah i can cover saturday", "i can take it, what time?", "yep, put me down for saturday"]
            case .open:
                ["what time’s the shift?", "i’m not sure yet, when do you need to know?", "maybe, please don’t count on me just yet"]
            case .no:
                switch relationship {
                case .unspecified:
                    ["sorry, i can’t this saturday", "i can’t cover it, hope you find someone", "thanks for asking but i’ll have to pass"]
                case .friend:
                    ["ahh sorry i can’t saturday", "can’t this time, hope you get it covered 🤞", "sorry love, gonna have to pass"]
                case .colleague, .manager:
                    ["Sorry, I can’t cover Saturday.", "I can’t take that shift. I hope you find cover.", "Thanks for checking with me. I’ll have to pass."]
                }
            }
        }
    }

    private var row: AnyLayout {
        size >= .xxLarge ? AnyLayout(VStackLayout(spacing: 5)) : AnyLayout(HStackLayout(spacing: 5))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            row {
                Text(relationship == .unspecified ? "Last copy only" : "Dani · \(relationship.rawValue.lowercased())")
                    .padding(.horizontal, 10).padding(.vertical, 5).background(Quiet.card, in: Capsule())
                if size < .xxLarge { Spacer(minLength: 0) }
                Button { thinking = true } label: {
                    Label("Think it through", systemImage: "lightbulb")
                        .padding(.horizontal, 10).frame(minHeight: 44).background(Quiet.card, in: Capsule())
                }.accessibilityIdentifier("dani.think")
            }.font(.caption.bold())

            VStack(alignment: .leading, spacing: 3) {
                Text("What they’re asking").textCase(.uppercase).font(.caption2.bold()).foregroundStyle(Quiet.muted)
                Text(intent == nil ? "Dani needs cover on Saturday. What do you want to do?" : "A request for cover this Saturday.")
                    .font(.custom("Fraunces-MediumItalic", size: 16, relativeTo: .body)).foregroundStyle(Quiet.clay)
            }
            .padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
            .background(Quiet.card, in: RoundedRectangle(cornerRadius: 12))

            row {
                ForEach(Intent.allCases, id: \.self) { choice in
                    chip(choice.rawValue, selected: choice == intent) {
                        intent = choice
                        index = 0
                    }.accessibilityIdentifier("dani.\(choice)")
                }
            }
            if let intent { carousel(intent) }
        }
        .buttonStyle(.plain).foregroundStyle(Quiet.ink)
        .fixedSize(horizontal: false, vertical: true)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: intent)
        .sheet(isPresented: $thinking) { secondOpinion }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.footnote.weight(.semibold)).multilineTextAlignment(.center)
                .padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(selected ? Quiet.paper : Quiet.ink)
                .background(selected ? Quiet.ink : Quiet.card, in: Capsule())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func carousel(_ choice: Intent) -> some View {
        let options = choice.replies(for: relationship)
        let count = "\(index + 1) of \(options.count)"
        func move(_ step: Int) { index = (index + step + options.count) % options.count }

        return VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(choice.rawValue)
                    Spacer()
                    Text(count)
                }.font(.caption2.bold()).textCase(.uppercase).foregroundStyle(Quiet.deep)
                Text(options[index]).font(.callout)
            }
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { event in
                let delta = event.translation
                if abs(delta.width) > 40, abs(delta.width) > 1.5 * abs(delta.height) {
                    move(delta.width < 0 ? 1 : -1)
                }
            })
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("dani.idea")
            .accessibilityLabel("\(choice.rawValue), \(count). \(options[index])")
            .accessibilityAdjustableAction { direction in move(direction == .increment ? 1 : -1) }
            .onChange(of: index) { _, _ in
                AccessibilityNotification.Announcement("\(count). \(options[index])").post()
            }

            row {
                Button("‹ Prev") { move(-1) }.frame(minWidth: 56, minHeight: 44)
                    .accessibilityLabel("Previous idea").accessibilityIdentifier("dani.previous")
                if size < .xxLarge { Spacer(minLength: 0) }
                Button("Next ›") { move(1) }.frame(minWidth: 56, minHeight: 44)
                    .accessibilityLabel("Next idea").accessibilityIdentifier("dani.next")
                if size < .xxLarge { Spacer(minLength: 0) }
                Button("Insert") { insert(options[index]) }.buttonStyle(QuietPill())
                    .accessibilityHint("Adds this idea to your draft without sending")
                    .accessibilityIdentifier("dani.insert")
            }.font(.subheadline.weight(.semibold)).foregroundStyle(Quiet.deep)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Quiet.mint, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(Quiet.teal) }
    }

    private var advice: String {
        switch intent {
        case .yes: "If you’re available, confirm the day and ask for the hours."
        case .open: "Ask for the shift times before you commit."
        case .no: "A short, kind no is enough. You don’t owe a reason or another shift."
        case nil: "Decide whether you can cover it. If you’re unsure, ask for the hours first."
        }
    }

    private var secondOpinion: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Think it through").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Back") { thinking = false }.padding(.horizontal, 16).frame(minHeight: 44)
                        .background(Quiet.card, in: Capsule()).accessibilityIdentifier("dani.back")
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("What they said").font(.caption.bold()).foregroundStyle(Quiet.deep)
                    Text("A favour for this Saturday. No reason, no deadline, a 🙏.")
                    Text("What you can’t know from this").font(.caption.bold()).foregroundStyle(Quiet.clay)
                    Text("Whether anyone else can cover, or how much it matters to them.")
                    Text("A next step").font(.caption.bold()).foregroundStyle(Quiet.muted)
                    Text(advice)
                }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Quiet.card, in: RoundedRectangle(cornerRadius: 16))
                Text("Who is Dani to you?").font(.headline)
                Text("It never guesses. This applies to this chat only.").foregroundStyle(Quiet.muted)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: size.isAccessibilitySize ? 210 : 120))]) {
                    ForEach(Relationship.allCases, id: \.self) { value in
                        chip(value.rawValue, selected: relationship == value) {
                            relationship = value
                            index = 0
                        }
                    }
                }
                Text("Simulated · no allowance used.").font(.footnote).foregroundStyle(Quiet.muted)
            }.font(.subheadline).padding(18)
        }
        .background(Quiet.paper.ignoresSafeArea()).buttonStyle(.plain).foregroundStyle(Quiet.ink)
        .presentationDetents([.fraction(0.75), .large])
    }
}
