import Accessibility
import SwiftUI

/// The review, share sheet and saved chats are all fictional. No pasteboard,
/// capture inbox, saved history or model is involved in this lesson.
struct SamPreview: View {
    let insert: (String) -> Void

    private enum Step: String {
        case preview = "Share what came before."
        case share = "Share the screenshot"
        case review = "Check who said what"
        case match = "Which Sam is this?"
    }
    private enum Context: String {
        case copy = "Last copy only"
        case hiking = "Sam (hiking) · saved chat"
        case work = "Sam (work) · saved chat"
        case screenshot = "Screenshot · 3 lines"
    }
    private static let lines = ["hike sunday then", "should I invite jake?", "yeah 😅", "ps the door code is still 4471"]
    @State private var step: Step = .preview
    @State private var presented = false
    @State private var speakerSet = false
    @State private var leftOut = false
    @State private var context: Context?
    @State private var index = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @AccessibilityFocusState private var headingFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text((context ?? .copy).rawValue).font(.caption2.bold())
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Quiet.card, in: Capsule())
                .accessibilityIdentifier("sam.context")
            if let context {
                ideas(context)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    Text("**“yeah” to what?** Alone it could mean anything. A screenshot shows what came before.")
                        .font(.subheadline)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { choices }.fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 4) { choices }
                    }
                    Text("Take a screenshot → tap its preview → Share → NextBubble. No Photos access.")
                        .font(.caption).foregroundStyle(Quiet.muted)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Quiet.card, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Quiet.ink)
        .fixedSize(horizontal: false, vertical: true)
        .sheet(isPresented: $presented) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(step.rawValue).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($headingFocused)
                    switch step {
                    case .preview: preview
                    case .share: share
                    case .review: review
                    case .match: match
                    }
                }
                .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                .id(step)
                .onAppear { headingFocused = true }
            }
            .foregroundStyle(Quiet.ink)
            .presentationBackground(Quiet.paper)
            .presentationDragIndicator(.visible)
            .presentationDetents(textSize.isAccessibilitySize ? [.large] : [.height(sheetHeight), .large])
        }
    }

    private var sheetHeight: CGFloat {
        switch step {
        case .preview: 480
        case .share: 310
        case .review: 625
        case .match: 410
        }
    }

    @ViewBuilder private var choices: some View {
        Button(step == .review || step == .match ? "Review screenshot" : "Share a screenshot") {
            if step == .share { step = .preview }
            presented = true
        }
        .buttonStyle(SamplePill(primary: true)).accessibilityIdentifier("sam.screenshot")
        Button("Reply anyway") { choose(.copy) }
            .buttonStyle(SamplePill()).accessibilityIdentifier("sam.anyway")
    }

    private func advance(_ next: Step) {
        headingFocused = false
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { step = next }
    }

    @ViewBuilder private var preview: some View {
        Text("In the chat, take a screenshot, tap the preview and choose Share. No Photos access needed.")
            .font(.subheadline).foregroundStyle(Quiet.muted)
        VStack(alignment: .leading, spacing: 7) {
            Text("Sam · screenshot preview").font(.caption.bold()).foregroundStyle(Quiet.muted)
            ForEach(Self.lines.indices, id: \.self) { i in
                Text(Self.lines[i]).font(.subheadline)
                    .padding(.vertical, 8).padding(.horizontal, 12)
                    .foregroundStyle(i < 2 ? Quiet.paper : Quiet.ink)
                    .background(i < 2 ? Quiet.teal : Quiet.stone, in: RoundedRectangle(cornerRadius: 16))
                    .frame(maxWidth: .infinity, alignment: i < 2 ? .trailing : .leading)
                    .accessibilityLabel((i < 2 ? "You. " : "Sam. ") + Self.lines[i])
            }
        }
        .padding(14).background(Quiet.card, in: RoundedRectangle(cornerRadius: 18))
        Button("Share", systemImage: "square.and.arrow.up") { advance(.share) }
            .buttonStyle(QuietPill()).accessibilityIdentifier("sam.share")
        cancel
    }

    @ViewBuilder private var share: some View {
        Text("Pick NextBubble in the share sheet. Try it here with Sam’s fictional chat.")
            .font(.subheadline).foregroundStyle(Quiet.muted)
        Button {
            advance(.review)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "bubble.left.fill").foregroundStyle(Quiet.mint)
                    .frame(width: 44, height: 44).background(Quiet.deep, in: RoundedRectangle(cornerRadius: 11))
                    .accessibilityHidden(true)
                Text("NextBubble").font(.headline)
                Spacer()
                Image(systemName: "chevron.right").accessibilityHidden(true)
            }
            .padding(14).background(Quiet.card, in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain).accessibilityIdentifier("sam.nextbubble")
        cancel
    }

    private var cancel: some View {
        Button("Cancel") { presented = false }
            .buttonStyle(SamplePill()).accessibilityIdentifier("sam.cancel")
    }

    @ViewBuilder private var review: some View {
        Text("Read on this iPhone. You asked about Jake. Check the speaker and leave out the door code.")
            .font(.subheadline).foregroundStyle(Quiet.muted)
        VStack(spacing: 0) {
            line(0)
            Divider()
            Button { speakerSet.toggle() } label: { line(1) }
                .buttonStyle(.plain).accessibilityIdentifier("sam.speaker")
                .accessibilityHint(speakerSet ? "Mark the speaker as unsure" : "Mark yourself as the speaker")
            Divider()
            line(2)
            Divider()
            HStack {
                line(3)
                Button(leftOut ? "Include" : "Leave out") { leftOut.toggle() }
                    .buttonStyle(SamplePill()).padding(.trailing, 10)
                    .accessibilityIdentifier("sam.private")
                    .accessibilityHint("Door code")
            }
        }
        .background(Quiet.card, in: RoundedRectangle(cornerRadius: 16))
        if !speakerSet {
            Text("One line is unsure. Tap it to set the speaker.")
                .font(.footnote).padding(10).background(Quiet.amber, in: RoundedRectangle(cornerRadius: 12))
        }
        Button(!speakerSet ? "Set the speaker first" : !leftOut ? "Leave out the door code" : "Use 3 lines in keyboard") {
            guard speakerSet && leftOut else { return }
            advance(.match)
        }
        .buttonStyle(QuietPill()).disabled(!speakerSet || !leftOut).accessibilityIdentifier("sam.use")
        HStack {
            Button("Later") { presented = false }.accessibilityIdentifier("sam.later")
            Spacer()
            Button("Discard", role: .destructive) {
                speakerSet = false
                leftOut = false
                step = .preview
                presented = false
            }.accessibilityIdentifier("sam.discard")
        }.buttonStyle(SamplePill())
    }

    private func line(_ i: Int) -> some View {
        let unsure = i == 1 && !speakerSet
        let excluded = i == 3 && leftOut
        let mine = i < 2 && !unsure
        return VStack(alignment: .leading, spacing: 4) {
            Text(unsure ? "Unsure · tap to set" : excluded ? "Left out" : mine ? "You" : "Sam")
                .font(.caption2.bold()).padding(.horizontal, 7).padding(.vertical, 2)
                .foregroundStyle(mine ? Quiet.paper : Quiet.ink)
                .background(unsure ? Quiet.amber : mine ? Quiet.teal : Quiet.stone, in: RoundedRectangle(cornerRadius: 6))
            Text(Self.lines[i]).font(.subheadline).strikethrough(excluded)
                .foregroundStyle(excluded ? Quiet.muted : Quiet.ink)
        }
        .padding(.vertical, 9).padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var match: some View {
        Text("Imagine two saved chats with the same name. Only use earlier messages if you’re sure.")
            .font(.subheadline).foregroundStyle(Quiet.muted)
        forSam(.hiking, "Hiking · 6 lines", "2 matching lines")
        forSam(.work, "Work · 4 lines", "No matching lines")
        Button { choose(.screenshot) } label: {
            Text("Use just this screenshot").font(.subheadline.bold()).padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(Quiet.paper).background(Quiet.ink, in: Capsule())
        }
        .buttonStyle(.plain).accessibilityIdentifier("sam.neither")
    }

    private func forSam(_ selected: Context, _ detail: String, _ overlap: String) -> some View {
        Button { choose(selected) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Sam").font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(Quiet.muted)
                Text(overlap).font(.footnote.bold()).foregroundStyle(Quiet.deep)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14).background(Quiet.card, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain).accessibilityIdentifier(selected == .hiking ? "sam.hiking" : "sam.work")
    }

    private func choose(_ selected: Context) {
        presented = false
        index = 0
        context = selected
    }

    private func ideas(_ selected: Context) -> some View {
        let copy = selected == .copy
        let choices = copy
            ? [("Clarify", "yeah to which part?"), ("Check", "wait what do you mean?"), ("Keep it light", "haha is that a yes?")]
            : [("Go ahead", "ok i’ll ask jake"), ("Check first", "you sure you’re good with him coming?"),
               ("Leave it open", "we can keep it just us if you prefer")]
        let count = "\(index + 1) of \(choices.count)"
        let row = textSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 5)) : AnyLayout(HStackLayout(spacing: 5))
        func move(_ offset: Int) {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.14)) {
                index = (index + offset + choices.count) % choices.count
            }
        }
        return VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text(copy ? "Last copy only" : "Your question about Jake")
                    .textCase(.uppercase).font(.caption2.bold()).foregroundStyle(Quiet.muted)
                Text(copy ? "It sounds like a yes, but to what?" : "Sam seems to be saying yes to inviting Jake. The emoji could mean a few things.")
                    .font(.custom("Fraunces-MediumItalic", size: 16, relativeTo: .body)).foregroundStyle(Quiet.clay)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10).background(Quiet.card, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 3) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(choices[index].0)
                        Spacer()
                        Text(count)
                    }
                    .textCase(.uppercase).font(.caption2.bold()).foregroundStyle(Quiet.deep)
                    Text(choices[index].1).font(.callout)
                }
                .contentShape(Rectangle())
                .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { value in
                    let t = value.translation
                    if abs(t.width) > 40 && abs(t.width) > abs(t.height) * 1.5 { move(t.width < 0 ? 1 : -1) }
                })
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("sam.idea")
                .accessibilityLabel("\(choices[index].0), \(count). \(choices[index].1)")
                .accessibilityAdjustableAction { direction in move(direction == .increment ? 1 : -1) }
                .onChange(of: index) { _, _ in
                    AccessibilityNotification.Announcement("\(count). \(choices[index].1)").post()
                }
                row {
                    Button("‹ Prev") { move(-1) }.frame(minWidth: 56, minHeight: 44)
                        .accessibilityLabel("Previous idea").accessibilityIdentifier("sam.previous")
                    if textSize < .xxLarge { Spacer(minLength: 0) }
                    Button("Next ›") { move(1) }.frame(minWidth: 56, minHeight: 44)
                        .accessibilityLabel("Next idea").accessibilityIdentifier("sam.next")
                    if textSize < .xxLarge { Spacer(minLength: 0) }
                    Button("Insert") { insert(choices[index].1) }.buttonStyle(SamplePill(primary: true))
                        .accessibilityIdentifier("sam.insert")
                }
                .font(.subheadline.bold()).foregroundStyle(Quiet.deep)
            }
            .padding(9).background(Quiet.mint, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Quiet.teal))
        }
    }

    private struct SamplePill: ButtonStyle {
        var primary = false
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.font(.footnote.bold())
                .padding(.horizontal, 12).frame(minHeight: 44)
                .foregroundStyle(configuration.role == .destructive ? Color.red : primary ? Quiet.paper : Quiet.ink)
                .background(primary ? Quiet.teal : Quiet.stone, in: Capsule())
                .opacity(configuration.isPressed ? 0.72 : 1)
        }
    }
}
