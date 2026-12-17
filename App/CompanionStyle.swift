import SwiftUI

extension WritingCue {
    var title: String {
        switch self {
        case .lowercase: String(localized: "lowercase")
        case .sentenceCase: String(localized: "Capitals")
        case .noPeriod: String(localized: "no full stops")
        case .periods: String(localized: "full stops")
        case .brief: String(localized: "short")
        case .shorthand: String(localized: "abbreviations")
        case .emphatic: String(localized: "expressive punctuation")
        case .emoji: String(localized: "emoji")
        case .noEmoji: String(localized: "few emoji")
        case .arabizi: String(localized: "Arabizi")
        }
    }

    // Ordinary typing is reduced to counters. Do not retain or reconstruct a user's text.
    fileprivate var illustration: String {
        switch self {
        case .lowercase: String(localized: "hey, are you still coming?")
        case .sentenceCase: String(localized: "Hey, are you still coming?")
        case .noPeriod: String(localized: "i’ll be there")
        case .periods: String(localized: "I’ll be there.")
        case .brief: String(localized: "works for me")
        case .shorthand: String(localized: "omw rn")
        case .emphatic: String(localized: "really??")
        case .emoji: String(localized: "oops 😅")
        case .noEmoji: String(localized: "sounds good")
        case .arabizi: String(localized: "kifak?")
        }
    }
}

struct CompanionStyle: View {
    @Environment(StyleUpdates.self) private var updates
    @State private var owner: Vault.CaptureContext?
    @State private var typing = TypingStyle()
    @State private var memory = EditMemory()
    @State private var hasExamples = false
    @State private var expanded: WritingCue?
    @State private var message: String?
    @State private var undo: Undo?
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(PracticeCarry.self) private var carry

    private struct Undo {
        let id = UUID()
        let title: String
        let typing: TypingStyle
        let edits: EditMemory
        let examples: String?
    }

    static func labels(_ typing: TypingStyle, _ edits: EditMemory) -> [WritingCue] {
        let combined = Set(typing.cues + edits.practice.cues)
        var labels = [WritingCue.lowercase, .sentenceCase, .periods, .noPeriod, .brief, .shorthand,
                      .emphatic, .emoji, .noEmoji, .arabizi].filter { combined.contains($0) }
        for pair in [[WritingCue.lowercase, .sentenceCase], [.periods, .noPeriod], [.emoji, .noEmoji]] {
            if pair.allSatisfy(combined.contains) {
                labels.removeAll { pair.contains($0) && !typing.cues.contains($0) }
            }
        }
        return labels
    }

    private var labels: [WritingCue] { Self.labels(typing, memory) }
    private var count: Int { typing.samples + memory.practice.samples + memory.pairs.count }

    var body: some View {
        CompanionInner {
            Text("How you text").companionTitle()
            if count > 0 {
                Text(count == 1 ? String(localized: "From 1 message") : String(localized: "From \(count) messages")).font(Quiet.text)
                    .foregroundStyle(Quiet.muted).padding(.top, -6)
            }
            VStack(spacing: 8) {
                ForEach(labels, id: \.self) { cue in
                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            withAnimation(reduce ? nil : .easeInOut(duration: 0.22)) {
                                expanded = expanded == cue ? nil : cue
                            }
                        } label: {
                            HStack {
                                Text(cue.title).font(Tour.meaning(22))
                                Spacer()
                                if updates.new.contains(cue) {
                                    Text("New").font(Quiet.sans(12, .semibold)).foregroundStyle(Quiet.deep)
                                        .padding(.horizontal, 8).padding(.vertical, 2).background(Quiet.mint, in: Capsule())
                                }
                            }
                                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                                .contentShape(Rectangle())
                        }.accessibilityValue(Text(expanded == cue ? String(localized: "Expanded") : String(localized: "Collapsed")))
                        if expanded == cue {
                            HStack(spacing: 10) {
                                Text("Example · “\(cue.illustration)”").font(Quiet.text).foregroundStyle(Quiet.muted)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Button("Forget") { forget(cue) }
                                    .font(Quiet.sans(14, .semibold)).foregroundStyle(Quiet.danger)
                                    .padding(.horizontal, 16).frame(minHeight: 44).background(Quiet.stone, in: Capsule())
                            }.padding(.bottom, 14)
                        }
                    }.padding(.horizontal, 18).background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
                }
            }.padding(.top, 8)
            if labels.isEmpty {
                NavigationLink(value: CompanionRoute.teach) {
                    Text("Teach it how you text").companionCapsule(height: 54)
                }
            }
            Toggle(isOn: Binding(get: { typing.enabled || memory.enabled }, set: setLearning)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Learn from my activity").font(Quiet.headline)
                    Text("Your typing and your edits. Stays on this iPhone.")
                        .font(Quiet.sans(13)).foregroundStyle(Quiet.muted)
                }
            }
            .accessibilityIdentifier("style.learning").disabled(owner == nil).tint(Quiet.teal).padding(.horizontal, 18).padding(.vertical, 14)
            .frame(minHeight: 64).background(Quiet.card, in: RoundedRectangle(cornerRadius: 20)).padding(.top, 14)
            NavigationLink("Saved edits and examples", value: CompanionRoute.voice)
                .font(Quiet.action).foregroundStyle(Quiet.deep).frame(minHeight: 44)
            if count > 0 || hasExamples || memory.hasPracticePreference {
                Button("Forget all of it") { forget(nil) }.font(Quiet.sans(14, .semibold)).foregroundStyle(Quiet.danger)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            if let message { Text(message).font(Quiet.text) }
        }
        .safeAreaInset(edge: .bottom) {
            if let undo { CompanionUndo(text: undo.title) { restore(undo) } }
        }
        .task(id: undo?.id) {
            guard undo != nil else { return }
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            undo = nil
        }
        .onAppear { reload() }
        .onDisappear {
            updates.refresh(labels, for: owner, acknowledge: true)
            undo = nil
        }
        .onChange(of: phase) { _, value in
            if value == .active { reload() } else { undo = nil }
        }
    }

    private func reload() {
        do {
            let context = try Vault.captureContext()
            try context.withCurrent {
                typing = try TypingStyle.load()
                memory = try EditMemory.load()
                hasExamples = !(try Vault.load()).myTexts.isEmpty
                owner = context
            }
        } catch {
            owner = nil
            typing = TypingStyle()
            memory = EditMemory()
            hasExamples = false
            undo = nil
            message = error.localizedDescription
        }
    }

    private func setLearning(_ on: Bool) {
        guard let owner else { return }
        undo = nil
        do {
            try ActivityLearning.set(on, for: owner)
            if !on { carry.clear() }
            message = nil
        } catch { message = error.localizedDescription }
        reload()
    }

    private func forget(_ cue: WritingCue?) {
        guard let owner else { return }
        undo = nil
        do {
            try owner.withCurrent {
                let oldTyping = try TypingStyle.load()
                let oldEdits = try EditMemory.load()
                var preferences = try Vault.load()
                let backup = Undo(title: cue.map { String(localized: "Forgot \($0.title).") } ?? String(localized: "Forgotten."),
                                  typing: oldTyping, edits: oldEdits, examples: cue == nil ? preferences.myTexts : nil)
                try TypingStyle.update(owner: owner) { value in
                    if let cue { value.forgetPattern(cue) }
                    else { value = TypingStyle(); value.setEnabled(oldTyping.enabled) }
                }
                try EditMemory.update(owner: owner) { value in
                    if let cue { value.forgetPattern(cue) }
                    else { value = EditMemory(); value.setEnabled(oldEdits.enabled) }
                }
                if cue == nil {
                    preferences.myTexts = ""
                    try Vault.save(preferences)
                }
                carry.clear()
                undo = backup
                expanded = nil
                message = nil
            }
        } catch { message = error.localizedDescription }
        reload()
    }

    private func restore(_ previous: Undo) {
        guard let owner else { return }
        undo = nil
        do {
            try owner.withCurrent {
                var preferences = try Vault.load()
                guard try TypingStyle.load() == typing, try EditMemory.load() == memory,
                      previous.examples == nil || preferences.myTexts.isEmpty else {
                    throw TranslateIssue("Your style changed. Couldn’t undo.")
                }
                try TypingStyle.update(owner: owner) { value in
                    guard value == typing else { return }
                    value = previous.typing
                    value.setEnabled(previous.typing.enabled)
                }
                try EditMemory.update(owner: owner) { value in
                    guard value == memory else { return }
                    value = previous.edits
                    value.prune()
                    value.setEnabled(previous.edits.enabled)
                }
                if let examples = previous.examples {
                    preferences.myTexts = examples
                    try Vault.save(preferences)
                }
            }
        } catch { message = error.localizedDescription }
        reload()
    }
}

extension Quiet {
    static let danger = pair(0xA3302A, 0xF08A80)
}

struct CompanionUndo: View {
    let text: String
    let action: () -> Void
    var body: some View {
        HStack {
            Text(text).font(Quiet.text)
            Spacer()
            Button("Undo", action: action).font(Quiet.action).frame(minHeight: 44)
        }.padding(.horizontal, 18).padding(.vertical, 4)
            .foregroundStyle(Quiet.paper).background(Quiet.ink, in: RoundedRectangle(cornerRadius: 18))
            .padding(16)
    }
}
