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
    private var candidate = "" {
        didSet { if candidate.isEmpty { prefixHash = nil } }
    }
    private var field: UUID?
    private var prefixHash: Int?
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
        // A host can replace a draft in the same field with one ending in
        // the same typo. Only finish the word whose prefix we actually saw.
        if !candidate.isEmpty, field != draft.document || !before.hasSuffix(candidate)
            || before.dropLast(candidate.count).hashValue != prefixHash {
            candidate = ""
        }
        field = draft.document
        let prefix = before.dropLast(candidate.count)
        guard prefix.last?.isWhitespace ?? true else { candidate = ""; return nil }
        guard key == " " else {
            guard key.count == 1 else { candidate = ""; return nil }
            let next = candidate + key
            guard Self.prefixes.contains(next) else { candidate = ""; return nil }
            if candidate.isEmpty { prefixHash = prefix.hashValue }
            candidate = next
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

enum KeyPage {
    case letters, numbers, symbols

    /// Resume letters after starting a contraction or a Spanish question.
    /// Keep digits available for decimals, clock times and multi-digit input.
    func afterTyping(_ value: String) -> Self {
        switch value {
        case " ", "\n", "'", "’", "¿", "¡": return .letters
        default: return self
        }
    }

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

/// Press 123 and slide to a single digit or punctuation mark, then resume
/// typing letters. A drag must never activate Delete, Return or the globe.
enum NumberSlide: Equatable {
    case showNumbers, insert(String), cancel

    private static let rows = KeyPage.numbers.rows

    static func sideWidth(_ width: CGFloat) -> CGFloat { width * 0.15 }
    static func toggleWidth(_ width: CGFloat) -> CGFloat { min(96, sideWidth(width) * 1.15) }

    static func destination(from start: CGPoint, to point: CGPoint, in size: CGSize) -> Self {
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite,
              point.x >= 0, point.x < size.width, point.y >= 0, point.y < size.height else { return .cancel }
        let row = Int(point.y / size.height * 4)
        if row >= rows.count { return point.x < toggleWidth(size.width) ? .showNumbers : .cancel }
        // Keep a small amount of tap drift from selecting the nearby period.
        if abs(point.x - start.x) < 10, abs(point.y - start.y) < 10 { return .showNumbers }
        let inset = row == 2 ? sideWidth(size.width) : 0
        guard point.x >= inset, point.x < size.width - inset else { return .cancel }
        let keys = rows[row]
        let fraction = (point.x - inset) / (size.width - 2 * inset)
        return .insert(keys[min(keys.count - 1, Int(fraction * CGFloat(keys.count)))])
    }
}

/// A fixed, local selection. Each key inserts a whole grapheme, including
/// emoji with variation selectors and zero-width joiners. No usage history.
enum EmojiGroup: String, CaseIterable {
    case faces = "Faces", hearts = "Hearts", hands = "Hands"
    case nature = "Nature", food = "Food", celebrations = "Celebrations"

    var icon: String {
        switch self {
        case .faces: "face.smiling"
        case .hearts: "heart"
        case .hands: "hand.wave"
        case .nature: "leaf"
        case .food: "fork.knife"
        case .celebrations: "gift"
        }
    }

    var items: [String] {
        let line: String
        switch self {
        case .faces: line = "😂🤣😭🥰😍😘😊🥹🥺😅😇😌😉😏😜🙃🫠🤭😆😎🤩🥳😋🙂😁😀😚🤗🫣🫡😳🤔🤨🙄😬😶😮‍💨🥲😢😤😡🤯😴🤒💀🤡"
        case .hearts: line = "❤️💕🥹💗💖💞💘💓💝🩷🧡💛💚💙🩵💜🖤🩶🤍🤎💔❤️‍🩹❤️‍🔥💋💌🫂💐🌹🫶💍"
        case .hands: line = "👍👎👌🙏👏🙌🫶🤝🤞✌️🤟🤘🤙👋🫡💪👀🫰🤌🤏👊✊🤛🤜🫵👇👆👉👈🤷🤦💅"
        case .nature: line = "🐶🐱🐾🐻🐼🦋🐰🦊🐸🐒🐥🦄🐝🐢🐬🌷🌸🌻🌹🪻🍀🌿🌱🌴🍂☀️🌙⭐🌈🌊❄️🌧️⛈️🌍🌅🌌"
        case .food: line = "☕️🍵🧋🍷🍻🍹🥂🍕🍔🍟🌮🍣🍜🍝🥗🥙🥑🍳🍞🥐🍓🍒🍉🍋🍎🍇🍑🍆🍦🍩🍫🍪🧁🍰"
        case .celebrations: line = "🎉🥳🎊✨🔥💯🎂🎁🎈🪩💃🕺🎵🎶🎤🎧🎬📸🏆⚽️🎮🎯🎓✈️🏝️🚗🏠📍⏰✅❌⚠️❓❗️"
        }
        return line.map(String.init)
    }

    static func keyWidth(_ width: CGFloat) -> CGFloat { min(62, max(44, width * 0.125)) }

    static func rowCount(_ height: CGFloat) -> Int { height >= 108 ? 3 : 2 }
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
    @State private var emojiGroup: EmojiGroup?
    @State private var shift = ShiftState()
    @Namespace private var keyboardSpace
    @GestureState private var slide: NumberSlide?
    @AppStorage(TypingCorrection.preferenceKey) private var correctTypos = true

    private var visiblePage: KeyPage { slide == nil ? page : .numbers }

    var body: some View {
        GeometryReader { area in
            let side = NumberSlide.sideWidth(area.size.width)
            VStack(spacing: 0) {
                if let group = emojiGroup {
                    EmojiPalette(group: group, choose: { emojiGroup = $0 }, type: type)
                        .frame(height: area.size.height * 0.75)
                } else {
                    ForEach(Array(visiblePage.rows.enumerated()), id: \.offset) { index, row in
                        HStack(spacing: 0) {
                            if index == 2 { modifierKey.frame(width: side) }
                            ForEach(Array(row.enumerated()), id: \.element) { column, base in
                                let uppercase = shift.mode != .off && visiblePage == .letters
                                CharacterKey(
                                    title: uppercase ? base.uppercased() : base,
                                    variants: KeyVariants(base: base, uppercase: uppercase,
                                                          opensLeft: column * 2 >= row.count - 1),
                                    compact: compact, sliding: slide == .insert(base)
                                ) { value in
                                    type(value)
                                    if page != .letters { page = page.afterTyping(value) }
                                    shift.consumed()
                                }
                            }
                            if index == 2 {
                                deleteKey.frame(width: side)
                            }
                        }
                        .padding(.horizontal, index == 1 && visiblePage == .letters ? area.size.width / 20 : 0)
                        .frame(height: area.size.height / 4)
                    }
                }
                HStack(spacing: 0) {
                    pageToggle(in: area.size)
                        .frame(width: NumberSlide.toggleWidth(area.size.width))
                    switchKey
                    if emojiGroup == nil {
                        actionKey("Emoji", symbol: "face.smiling") {
                            page = .letters
                            shift.consumed()
                            emojiGroup = .faces
                        }
                        .frame(width: EmojiGroup.keyWidth(area.size.width))
                    }
                    if offersCorrections {
                        space.contextMenu {
                            Toggle("Correct common typos", isOn: $correctTypos)
                        }
                        .accessibilityHint("Hold for typing settings")
                    } else { space }
                    if emojiGroup != nil {
                        deleteKey.frame(width: EmojiGroup.keyWidth(area.size.width))
                    }
                    actionKey("return") {
                        type("\n")
                        page = page.afterTyping("\n")
                    }
                    .frame(width: min(130, side * 1.5))
                }
                .frame(height: area.size.height / 4)
            }
        }
        .coordinateSpace(name: keyboardSpace)
        .environment(\.layoutDirection, .leftToRight)
    }

    @ViewBuilder private func pageToggle(in size: CGSize) -> some View {
        if page == .letters && emojiGroup == nil {
            Text(slide == nil ? "123" : "ABC")
                .font(.system(size: 15))
                .foregroundStyle(Style.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { KeyCap(fill: slide == nil ? Style.keyAlt : Style.accentWash, compact: compact) }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(keyboardSpace))
                    .updating($slide) { value, state, _ in
                        state = .destination(from: value.startLocation, to: value.location, in: size)
                    }
                    .onEnded { value in
                        switch NumberSlide.destination(from: value.startLocation, to: value.location, in: size) {
                        case .showNumbers: showNumbers()
                        case .insert(let text):
                            type(text)
                            shift.consumed()
                        case .cancel: break
                        }
                    })
                .sensoryFeedback(.selection, trigger: slide) { _, destination in
                    destination != nil && destination != .cancel
                }
                .onChange(of: slide != nil) { _, down in
                    if down { UIDevice.current.playInputClick() }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Numbers")
                .accessibilityHint("Show numbers, or slide to a single digit or symbol.")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { showNumbers() }
        } else {
            actionKey("ABC", label: "Letters") {
                page = .letters
                emojiGroup = nil
            }
        }
    }

    private var deleteKey: some View {
        DeleteKey(action: delete)
            .frame(maxHeight: .infinity)
            .background { KeyCap(fill: Style.keyAlt, compact: compact) }
            .accessibilityHint("Hold to keep deleting")
    }

    private func showNumbers() {
        page = .numbers
        shift = .init()
    }

    private var space: some View {
        actionKey("space", fill: Style.key) {
            type(" ")
            page = page.afterTyping(" ")
        }
    }

    @ViewBuilder private var modifierKey: some View {
        if visiblePage == .letters {
            let symbol = shift.mode == .locked ? "capslock.fill" : (shift.mode == .once ? "shift.fill" : "shift")
            actionKey("Shift", symbol: symbol, fill: shift.mode == .off ? Style.keyAlt : Style.accentWash) {
                shift.tap()
            }
            .accessibilityValue(shift.mode == .locked ? "Caps lock" : (shift.mode == .once ? "On" : "Off"))
            .accessibilityAction(named: "Toggle caps lock") {
                shift.toggleCapsLock()
            }
        } else {
            actionKey(visiblePage == .numbers ? "#+=" : "123", label: visiblePage == .numbers ? "Symbols" : "Numbers") {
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

private struct EmojiPalette: View {
    let group: EmojiGroup
    let choose: (EmojiGroup) -> Void
    let type: (String) -> Void

    var body: some View {
        GeometryReader { area in
            let header = min(40, max(30, area.size.height * 0.24))
            let height = max(0, area.size.height - header)
            let count = EmojiGroup.rowCount(height)
            let row = height / CGFloat(count)
            let width = min(52, max(42, row))
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(EmojiGroup.allCases, id: \.self) { category in
                        let selected = category == group
                        Button { choose(category) } label: {
                            Image(systemName: category.icon)
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(selected ? Style.accent : Style.ink)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background {
                                    if selected {
                                        Capsule().fill(Style.accentWash).padding(2)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(TypingKeyStyle())
                        .accessibilityLabel(category.rawValue)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .frame(height: header)
                ScrollView(.horizontal) {
                    LazyHGrid(rows: Array(repeating: GridItem(.fixed(row), spacing: 0), count: count), spacing: 0) {
                        ForEach(Array(group.items.enumerated()), id: \.offset) { index, item in
                            Button { type(item) } label: {
                                Text(item)
                                    .font(.system(size: min(31, row * 0.7)))
                                    .frame(width: width, height: row)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(TypingKeyStyle())
                            .accessibilityAddTraits(.isKeyboardKey)
                            .accessibilityIdentifier("emoji-\(group.rawValue)-\(index)")
                        }
                    }
                    .frame(minWidth: area.size.width)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .id(group)
            }
        }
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
    let sliding: Bool
    let type: (String) -> Void
    @GestureState private var press: CGSize?
    @State private var showingVariants = false

    var body: some View {
        GeometryReader { box in
            let step = max(1, min(42, box.size.width))
            let open = showingVariants && !variants.choices.isEmpty
            let selected = open ? variants.index(drag: press?.width ?? 0, step: step) : 0
            let active = sliding || (press.map { accepts($0, size: box.size, open: open) } ?? false)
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
