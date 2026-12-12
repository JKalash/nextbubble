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
            let next = candidate + key
            candidate = key.count == 1 && Self.prefixes.contains(next) ? next : ""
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

#if canImport(UIKit)

import SwiftUI

/// The demo and the extension share the same keys, gestures and reply picker.
/// Only the host knows how to edit its draft or switch to another keyboard.
struct TypingKeys<SwitchKey: View>: View {
    let compact: Bool
    let type: (String) -> Void
    let delete: () -> Void
    @ViewBuilder let switchKey: SwitchKey
    @State private var page = KeyPage.letters
    @State private var shifted = false

    var body: some View {
        VStack(spacing: compact ? 5 : 8) {
            ForEach(Array(page.rows.enumerated()), id: \.offset) { index, row in
                HStack(spacing: 5) {
                    if index == 2 {
                        if page == .letters {
                            key("⇧", alternative: true, label: "Shift", active: shifted) { shifted.toggle() }
                                .frame(maxWidth: 42)
                        } else {
                            key(page == .numbers ? "#+=" : "123", alternative: true) {
                                page = page == .numbers ? .symbols : .numbers
                            }.frame(maxWidth: 45)
                        }
                    }
                    ForEach(row, id: \.self) { base in
                        let letter = shifted && page == .letters ? base.uppercased() : base
                        letterKey(letter, base: base)
                    }
                    if index == 2 {
                        DeleteKey(action: delete)
                            .frame(maxWidth: 42, maxHeight: .infinity)
                            .background(Style.keyAlt, in: RoundedRectangle(cornerRadius: 7))
                    }
                }
                .padding(.horizontal, index == 1 && page == .letters ? 14 : 0)
            }
            HStack(spacing: 5) {
                key(page == .letters ? "123" : "ABC", alternative: true) {
                    page = page == .letters ? .numbers : .letters
                    shifted = false
                }.frame(maxWidth: 62)
                switchKey
                key("space") { type(" ") }
                key("return", alternative: true) { type("\n") }.frame(maxWidth: 83)
            }
        }
    }

    @ViewBuilder private func letterKey(_ letter: String, base: String) -> some View {
        let button = key(letter) { type(letter); shifted = false }
        if page == .letters, let variants = accents[base] {
            button.contextMenu {
                ForEach(Array(variants), id: \.self) { variant in
                    let accented = shifted ? String(variant).uppercased() : String(variant)
                    Button(accented) { type(accented); shifted = false }
                }
            }
        } else {
            button
        }
    }

    private var accents: [String: String] { ["a": "áàâäãå", "c": "ç", "e": "éèêë", "i": "íìîï", "n": "ñ",
                                  "o": "óòôöõ", "u": "úùûü", "s": "ß", "y": "ýÿ"] }

    private func key(_ title: String, alternative: Bool = false, label: String? = nil,
                     active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: title.count > 1 ? 15 : (compact ? 19 : 23)))
                .foregroundStyle(active ? Style.accent : Style.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(active ? Style.accentWash : (alternative ? Style.keyAlt : Style.key),
                            in: RoundedRectangle(cornerRadius: 7))
                .shadow(color: Style.keyShadow.opacity(0.35), radius: 0, y: 1)
        }
        .buttonStyle(TypingKeyStyle(preview: !alternative && title.count == 1 ? title : nil)).accessibilityLabel(label ?? title)
    }
}

private struct TypingKeyStyle: ButtonStyle {
    let preview: String?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .overlay(alignment: .top) {
                if configuration.isPressed, let preview {
                    Text(preview).font(.system(size: 28))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Style.key, in: RoundedRectangle(cornerRadius: 9))
                        .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
                        .offset(y: -44).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .sensoryFeedback(.selection, trigger: configuration.isPressed) { _, down in down }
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
            repeated = false
            repeating = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                while !Task.isCancelled, let self {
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
