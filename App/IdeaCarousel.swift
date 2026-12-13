import Accessibility
import SwiftUI

/// The offline walkthrough and the practice chat teach the same gesture.
/// Browsing never inserts a draft or asks for another generation.
struct IdeaCarousel: View {
    let title: String
    let prefix: String
    @Binding var index: Int
    let options: [Rehearsal.Option]
    let insert: (String) -> Void
    @Environment(\.dynamicTypeSize) private var size

    private var row: AnyLayout {
        size >= .xxLarge ? AnyLayout(VStackLayout(spacing: 5)) : AnyLayout(HStackLayout(spacing: 5))
    }

    var body: some View {
        let option = options[index]
        let count = "\(index + 1) of \(options.count)"
        let spoken = ([count, option.text] + [option.meaning].compactMap { $0 }).joined(separator: ". ")
        func move(_ step: Int) { index = (index + step + options.count) % options.count }

        return VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(title)
                    Spacer()
                    Text(count)
                }.font(Quiet.kicker).textCase(.uppercase).foregroundStyle(Quiet.deep)
                Text(verbatim: option.text).font(Quiet.text)
                if let meaning = option.meaning {
                    Text(verbatim: meaning).font(Tour.meaning(16)).foregroundStyle(Quiet.clay)
                }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { event in
                let delta = event.translation
                if abs(delta.width) > 40, abs(delta.width) > 1.5 * abs(delta.height) {
                    move(delta.width < 0 ? 1 : -1)
                }
            })
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier(prefix + ".idea")
            .accessibilityLabel(title + ", " + spoken)
            .accessibilityAdjustableAction { direction in move(direction == .increment ? 1 : -1) }
            .onChange(of: index) { _, _ in
                AccessibilityNotification.Announcement(spoken).post()
            }

            row {
                Button("‹ Prev") { move(-1) }.frame(minWidth: 56, minHeight: 44)
                    .accessibilityLabel("Previous idea").accessibilityIdentifier(prefix + ".previous")
                if size < .xxLarge { Spacer(minLength: 0) }
                Button("Next ›") { move(1) }.frame(minWidth: 56, minHeight: 44)
                    .accessibilityLabel("Next idea").accessibilityIdentifier(prefix + ".next")
                if size < .xxLarge { Spacer(minLength: 0) }
                Button("Insert") { insert(option.text) }.buttonStyle(QuietPill())
                    .accessibilityHint("Adds this idea to your draft without sending")
                    .accessibilityIdentifier(prefix + ".insert")
            }.font(Quiet.action).foregroundStyle(Quiet.deep)
        }
        .buttonStyle(.plain).foregroundStyle(Quiet.ink)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Quiet.mint, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(Quiet.teal) }
    }
}
