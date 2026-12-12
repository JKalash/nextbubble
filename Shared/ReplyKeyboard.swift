import Foundation

/// Deliberately small and offline. Leave names, mixed scripts, texting shorthand,
/// unusual spelling and unknown words alone, even if a dictionary dislikes them.
struct TypingCorrection {
    static let preferenceKey = "correctCommonTypos"
    static let replacements = [
        "teh": "the", "hte": "the", "thier": "their", "taht": "that",
        "thsi": "this", "thsoe": "those", "hwo": "how", "whne": "when", "waht": "what",
        "whta": "what", "coudl": "could", "shoudl": "should", "woudl": "would",
        "becuase": "because", "beacuse": "because", "alwyas": "always",
        "wiht": "with", "yuo": "you", "yuor": "your", "yrou": "your",
        "thansk": "thanks", "tahnks": "thanks", "thnaks": "thanks", "plase": "please",
        "pleaes": "please", "peopel": "people", "htey": "they", "tommorow": "tomorrow",
        "tommorrow": "tomorrow", "tomorow": "tomorrow", "tonihgt": "tonight",
        "rigth": "right", "soem": "some", "tiem": "time", "beleive": "believe",
        "recieve": "receive", "mesage": "message", "meesage": "message",
        "qeu": "que", "poruqe": "porque", "puedp": "puedo",
        "pueds": "puedes", "graicas": "gracias",
        "gracais": "gracias", "muhcas": "muchas",
        "tmbien": "también", "ahroa": "ahora",
        "simepre": "siempre"
    ]

    struct Change {
        let remove: String
        let insert: String
    }

    private struct Receipt {
        let document: UUID
        let expectedHash: Int
        let undo: Change
    }

    private var receipt: Receipt?
    private var candidate = ""
    private var field: UUID?
    private static let prefixes = Set(replacements.keys.flatMap { word in
        (1...word.count).map { String(word.prefix($0)) }
    })

    /// Only consider a complete word just typed on these keys at the end of
    /// the field. Never fix existing text, pasted words or an AI suggestion.
    mutating func key(_ key: String, at draft: DraftExcerpt?) -> Change? {
        receipt = nil
        guard let draft, !draft.hasSelection, (draft.after ?? "").isEmpty else {
            candidate = ""
            return nil
        }
        let before = draft.before ?? ""
        if field != draft.document || !before.hasSuffix(candidate) { candidate = "" }
        field = draft.document
        let prefix = before.dropLast(candidate.count)
        guard prefix.last?.isWhitespace ?? true else { candidate = ""; return nil }
        guard key == " " else {
            guard key.count == 1 else { candidate = ""; return nil }
            let next = candidate + key
            candidate = Self.prefixes.contains(next) ? next : ""
            return nil
        }
        defer { candidate = "" }
        guard let corrected = Self.replacements[candidate] else { return nil }
        let common = candidate.commonPrefix(with: corrected).count
        let tail = String(candidate.dropFirst(common))
        let replacement = String(corrected.dropFirst(common)) + " "
        let expected = String(prefix) + corrected + " "
        receipt = Receipt(document: draft.document, expectedHash: expected.hashValue,
                          undo: Change(remove: replacement, insert: tail))
        return Change(remove: tail, insert: replacement)
    }

    /// Immediate Backspace restores the original spelling, without the space.
    /// Hitting Space again accepts that original spelling.
    mutating func backspace(at draft: DraftExcerpt?) -> Change? {
        defer { self = Self() }
        guard let receipt, let draft, receipt.document == draft.document,
              !draft.hasSelection, (draft.after ?? "").isEmpty,
              let before = draft.before, before.hashValue == receipt.expectedHash,
              before.hasSuffix(receipt.undo.remove) else { return nil }
        return receipt.undo
    }
}

struct ShiftState {
    enum Mode { case off, once, locked }
    private(set) var mode: Mode = .off
    private var lastTap: ContinuousClock.Instant?

    mutating func tap(at now: ContinuousClock.Instant = .now) {
        if mode == .once, let lastTap, now - lastTap < .milliseconds(350) {
            mode = .locked
        } else {
            mode = mode == .off ? .once : .off
        }
        lastTap = mode == .once ? now : nil
    }

    mutating func toggleCapsLock() {
        mode = mode == .locked ? .off : .locked
        lastTap = nil
    }

    mutating func consumed() {
        if mode == .once { self = .init() }
    }
}

struct KeyVariants {
    private static let alternatives: [String: String] = [
        "a": "áàâäãåæ", "c": "çćč", "e": "éèêë", "i": "íìîï", "n": "ñń",
        "o": "óòôöõøœ", "u": "úùûü", "s": "ßśš", "y": "ýÿ", "z": "žźż",
        "?": "¿", "!": "¡", ".": "…", "0": "°", "-": "–—", "'": "’‘",
        "\"": "“”«»", "$": "€£¥", "&": "§"
    ]

    let choices: [String]
    let opensLeft: Bool

    init(base: String, uppercase: Bool, opensLeft: Bool) {
        self.opensLeft = opensLeft
        let letters = Self.alternatives[base] ?? ""
        choices = letters.map { uppercase ? ($0 == "ß" ? "ẞ" : $0.uppercased()) : String($0) }
    }

    /// Keep the common choice directly above the key on either side of the keyboard.
    func index(drag: CGFloat, step: CGFloat) -> Int {
        let distance = opensLeft ? -drag : drag
        return min(choices.count - 1, max(0, Int((distance / step).rounded())))
    }
}

#if canImport(UIKit)
import SwiftUI

/// The demo and the extension share the same keys, gestures and reply picker.
/// Only the host knows how to edit its draft or switch to another keyboard.
struct TypingKeys<SwitchKey: View>: View {
    let compact: Bool
    let type: (String) -> Void
    let delete: () -> Void
    var offersCorrections = false
    @ViewBuilder let switchKey: SwitchKey
    @State private var page = KeyPage.letters
    @State private var shift = ShiftState()
    @AppStorage(TypingCorrection.preferenceKey) private var correctTypos = true

    var body: some View {
        GeometryReader { area in
            let side = area.size.width * 0.15
            VStack(spacing: 0) {
                ForEach(Array(page.rows.enumerated()), id: \.offset) { index, row in
                    HStack(spacing: 0) {
                        if index == 2 { modifierKey.frame(width: side) }
                        ForEach(Array(row.enumerated()), id: \.element) { column, base in
                            let uppercase = shift.mode != .off && page == .letters
                            CharacterKey(
                                title: uppercase ? base.uppercased() : base,
                                variants: KeyVariants(base: base, uppercase: uppercase,
                                                      opensLeft: column * 2 >= row.count - 1),
                                compact: compact
                            ) { value in
                                type(value)
                                shift.consumed()
                            }
                        }
                        if index == 2 {
                            DeleteKey(action: delete)
                                .frame(width: side)
                                .frame(maxHeight: .infinity)
                                .background { KeyCap(fill: Style.keyAlt, compact: compact) }
                                .accessibilityHint("Hold to keep deleting")
                        }
                    }
                    .padding(.horizontal, index == 1 && page == .letters ? area.size.width / 20 : 0)
                    .frame(height: area.size.height / 4)
                }
                HStack(spacing: 0) {
                    actionKey(page == .letters ? "123" : "ABC",
                              label: page == .letters ? "Numbers" : "Letters") {
                        page = page == .letters ? .numbers : .letters
                        shift = .init()
                    }
                    .frame(width: min(96, side * 1.15))
                    switchKey
                    if offersCorrections {
                        space.contextMenu {
                            Toggle("Correct common typos", isOn: $correctTypos)
                        }
                        .accessibilityHint("Hold for typing settings")
                    } else { space }
                    actionKey("return") { type("\n") }
                        .frame(width: min(130, side * 1.5))
                }
                .frame(height: area.size.height / 4)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private var space: some View {
        actionKey("space", fill: Style.key) {
            type(" ")
            if page != .letters { page = .letters }
        }
    }

    @ViewBuilder private var modifierKey: some View {
        if page == .letters {
            let symbol = shift.mode == .locked ? "capslock.fill" : (shift.mode == .once ? "shift.fill" : "shift")
            actionKey("Shift", symbol: symbol, fill: shift.mode == .off ? Style.keyAlt : Style.accentWash) {
                shift.tap()
            }
            .accessibilityValue(shift.mode == .locked ? "Caps lock" : (shift.mode == .once ? "On" : "Off"))
            .accessibilityAction(named: "Toggle caps lock") {
                shift.toggleCapsLock()
            }
        } else {
            actionKey(page == .numbers ? "#+=" : "123", label: page == .numbers ? "Symbols" : "Numbers") {
                page = page == .numbers ? .symbols : .numbers
            }
        }
    }

    private func actionKey(_ title: String, label: String? = nil, symbol: String? = nil,
                           fill: Color = Style.keyAlt, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let symbol { Image(systemName: symbol).font(.system(size: 19)) }
                else { Text(title).font(.system(size: 15)) }
            }
            .foregroundStyle(Style.ink)
            .lineLimit(1).minimumScaleFactor(0.65)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { KeyCap(fill: fill, compact: compact) }
            .contentShape(Rectangle())
        }
        .buttonStyle(TypingKeyStyle())
        .accessibilityLabel(label ?? title)
    }
}

/// Inset the key *face* only. The spaces between keys are still tap targets.
private struct KeyCap: View {
    let fill: Color
    let compact: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 7).fill(fill)
            .shadow(color: Style.keyShadow.opacity(0.35), radius: 0, y: 1)
            .padding(.horizontal, 2.5).padding(.vertical, compact ? 2.5 : 4)
            .allowsHitTesting(false)
    }
}

private struct TypingKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .sensoryFeedback(.selection, trigger: configuration.isPressed) { _, down in down }
            .onChange(of: configuration.isPressed) { _, down in
                if down { UIDevice.current.playInputClick() }
            }
    }
}

private struct CharacterKey: View {
    let title: String
    let variants: KeyVariants
    let compact: Bool
    let type: (String) -> Void
    @GestureState private var press: CGSize?
    @State private var showingVariants = false

    var body: some View {
        GeometryReader { box in
            let step = max(1, min(42, box.size.width))
            let open = showingVariants && !variants.choices.isEmpty
            let selected = open ? variants.index(drag: press?.width ?? 0, step: step) : 0
            let active = press.map { accepts($0, size: box.size, open: open) } ?? false
            Text(title)
                .font(.system(size: compact ? 19 : 23))
                .foregroundStyle(Style.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { KeyCap(fill: active ? Style.keyAlt : Style.key, compact: compact) }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($press) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        let open = showingVariants && !variants.choices.isEmpty
                        guard accepts(value.translation, size: box.size, open: open) else { return }
                        if open {
                            type(variants.choices[variants.index(drag: value.translation.width, step: step)])
                        } else { type(title) }
                    })
                .overlay(alignment: .top) {
                    if active {
                        preview(open: open, selected: selected, step: step)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .sensoryFeedback(.selection, trigger: press != nil) { _, down in down }
                .sensoryFeedback(.selection, trigger: selected) { _, _ in active && open }
                .task(id: press != nil) {
                    showingVariants = false
                    guard press != nil else { return }
                    UIDevice.current.playInputClick()
                    guard !variants.choices.isEmpty else { return }
                    do { try await Task.sleep(for: .milliseconds(320)) } catch { return }
                    if !Task.isCancelled { showingVariants = true }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isKeyboardKey)
                .accessibilityAction { type(title) }
                .accessibilityActions {
                    ForEach(variants.choices, id: \.self) { variant in
                        Button(variant) { type(variant) }
                    }
                }
        }
    }

    private func accepts(_ drag: CGSize, size: CGSize, open: Bool) -> Bool {
        guard drag.height < size.height, drag.height > -(size.height + 48) else { return false }
        let limit = open ? CGFloat(variants.choices.count) * min(42, size.width) : size.width
        let dx = variants.opensLeft ? -drag.width : drag.width
        return dx > -size.width && dx < limit
    }

    private func preview(open: Bool, selected: Int, step: CGFloat) -> some View {
        let count = open ? variants.choices.count : 1
        let offset = CGFloat(count - 1) * step / 2
        let height: CGFloat = compact ? 34 : 43
        return HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { position in
                let index = variants.opensLeft ? count - 1 - position : position
                let chosen = open && index == selected
                Text(open ? variants.choices[index] : title)
                    .font(.system(size: open ? 22 : 27))
                    .foregroundStyle(chosen ? Style.onPrimary : Style.ink)
                    .frame(width: step, height: height)
                    .background(chosen ? Style.primaryFill : Style.key, in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .fixedSize()
        .background(Style.key, in: RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
        .offset(x: variants.opensLeft ? -offset : offset, y: -height)
    }
}


private enum KeyPage {
    case letters, numbers, symbols

    var rows: [[String]] {
        let lines: [String]
        switch self {
        case .letters: lines = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        case .numbers: lines = ["1234567890", "-/:;()$&@\"", ".,?!'"]
        case .symbols: lines = ["[]{}#%^*+=", "_\\|~<>€£¥•", ".,?!'"]
        }
        return lines.map { $0.map(String.init) }
    }
}

private struct DeleteKey: UIViewRepresentable {
    var action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "delete.left"), for: .normal)
        button.tintColor = .label
        button.accessibilityLabel = "Delete"
        button.addTarget(context.coordinator, action: #selector(Coordinator.startRepeating), for: .touchDown)
        button.addTarget(context.coordinator, action: #selector(Coordinator.finishPress), for: .touchUpInside)
        button.addTarget(context.coordinator, action: #selector(Coordinator.cancel), for: [.touchCancel, .touchUpOutside, .touchDragExit])
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) { context.coordinator.action = action }

    static func dismantleUIView(_ button: UIButton, coordinator: Coordinator) { coordinator.cancel() }

    @MainActor final class Coordinator: NSObject {
        var action: () -> Void
        private var repeating: Task<Void, Never>?
        private var repeated = false

        init(action: @escaping () -> Void) { self.action = action }

        @objc func startRepeating() {
            cancel()
            UIDevice.current.playInputClick()
            UISelectionFeedbackGenerator().selectionChanged()
            repeated = false
            repeating = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                while !Task.isCancelled, let self {
                    UIDevice.current.playInputClick()
                    repeated = true
                    action()
                    try? await Task.sleep(for: .milliseconds(75))
                }
            }
        }

        @objc func finishPress() {
            cancel()
            if !repeated { action() }
        }

        @objc func cancel() {
            repeating?.cancel()
            repeating = nil
        }
    }
}

/// All three alternatives come from one response. Swipes never request more text.
struct ReplyPager: View {
    let replies: [String]
    var meanings: [String] = []
    var expand: (() -> Void)? = nil
    let insert: (Int) -> Void
    @State private var selected = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            TabView(selection: $selected) {
                ForEach(Array(replies.enumerated()), id: \.offset) { index, text in
                    let meaning = meanings.indices.contains(index) ? meanings[index] : ""
                    // If the wording or its meaning would be clipped, show the full
                    // options on tap. Never insert an unseen ending from the strip.
                    ViewThatFits(in: .vertical) {
                        replyButton(text, meaning: meaning, index: index, preview: false)
                            .fixedSize(horizontal: false, vertical: true)
                        replyButton(text, meaning: meaning, index: index, preview: true)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            if replies.count > 1 {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                        selected = (selected + 1) % replies.count
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text("\(selected + 1)/\(replies.count)").monospacedDigit()
                        Image(systemName: "chevron.right")
                    }
                    .font(.caption.weight(.bold)).foregroundStyle(Style.accent)
                    .padding(.horizontal, 12).frame(minWidth: 48, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Next suggestion")
                .accessibilityValue("\(selected + 1) of \(replies.count)")
            }
        }
        .background(Style.accentWash, in: RoundedRectangle(cornerRadius: 13))
        .overlay {
            RoundedRectangle(cornerRadius: 13).strokeBorder(Style.accentEdge).allowsHitTesting(false)
        }
        .onChange(of: replies) { _, _ in selected = 0 }
    }

    private func replyButton(_ text: String, meaning: String, index: Int, preview: Bool) -> some View {
        let opensPanel = preview && expand != nil
        return Button {
            if opensPanel { expand?() }
            else { insert(index) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: opensPanel ? "chevron.up" : "arrow.up.left")
                    .imageScale(.small).foregroundStyle(Style.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(text).font(.subheadline.weight(.semibold))
                        .lineLimit(preview ? (meaning.isEmpty ? 2 : 1) : nil)
                    if !meaning.isEmpty {
                        Text(meaning).font(.caption).foregroundStyle(Style.accent)
                            .lineLimit(preview ? 1 : nil)
                    }
                }
                .multilineTextAlignment(.leading)
            }
            .padding(.leading, 10)
            .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(opensPanel ? "Review the full reply before inserting"
                                      : "Insert reply \(index + 1) of \(replies.count) in the draft")
    }
}
#endif
