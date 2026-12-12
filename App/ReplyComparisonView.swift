#if !NEXTBUBBLE_HOSTED
import SwiftUI

struct ReplyComparisonView: View {
    @Binding var preferences: Preferences
    let configure: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var scenarioIndex = 0
    @State private var showEarlier = false
    @State private var result: ReplyComparison.Result?
    @State private var task: Task<Void, Never>?
    @State private var error: String?
    @State private var revealed = false

    private var scenario: ReplyComparison.Scenario { ReplyComparison.scenarios[scenarioIndex] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                scenarioCard
                actions
                if let error {
                    Label(error, systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.red)
                }
                if let result { results(result) }
            }
            .padding(16).frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(Style.paper.ignoresSafeArea())
        .navigationTitle("Compare replies")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: scenarioIndex) {
            stop()
            result = nil
            error = nil
            revealed = false
            showEarlier = false
        }
        .onDisappear(perform: stop)
    }

    private var scenarioCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Example chat", selection: $scenarioIndex) {
                ForEach(ReplyComparison.scenarios.indices, id: \.self) { index in
                    Text(ReplyComparison.scenarios[index].title).tag(index)
                }
            }
            .pickerStyle(.menu)

            let turns = scenario.thread.turns
            if turns.count > 4 {
                DisclosureGroup("Earlier messages", isExpanded: $showEarlier) {
                    messageRows(Array(turns.dropLast(4)))
                        .padding(.top, 8)
                }.font(.subheadline)
            }
            messageRows(Array(turns.suffix(4)))
            Label(scenario.review, systemImage: "checkmark.circle")
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16).cardSurface()
    }

    private func messageRows(_ turns: [Turn]) -> some View {
        VStack(spacing: 5) {
            ForEach(Array(turns.enumerated()), id: \.offset) { _, turn in
                let mine = turn.speaker == .me
                Text(turn.text)
                    .font(.subheadline)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(mine ? Style.action.opacity(0.13) : Style.field,
                                in: RoundedRectangle(cornerRadius: 12))
                    .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
                    .accessibilityLabel("\(mine ? "Me" : "Them"), \(turn.text)")
            }
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            if task != nil {
                HStack {
                    ProgressView("Drafting both versions…")
                    Spacer()
                    Button("Cancel", action: stop).font(.subheadline.weight(.semibold))
                }
            } else if preferences.apiKey.isEmpty {
                Button("Add API key", action: configure).buttonStyle(.bordered).controlSize(.large)
            } else {
                Button(action: compare) {
                    Label(result == nil ? "Compare both modes" : "Compare again", systemImage: "rectangle.split.2x1")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 12))
                .tint(Style.action).controlSize(.large)
            }
            Text("Runs three API requests with a fictional chat.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func results(_ result: ReplyComparison.Result) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Which would you send?").font(.headline)
                Spacer()
                if !revealed {
                    Button("Reveal modes") { revealed = true }.font(.subheadline.weight(.semibold))
                }
            }
            if sizeClass == .regular {
                HStack(alignment: .top, spacing: 10) { draftCard(result.a, label: "A"); draftCard(result.b, label: "B") }
            } else {
                draftCard(result.a, label: "A")
                draftCard(result.b, label: "B")
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func draftCard(_ drafts: ReplyComparison.Drafts, label: String) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Text(label).font(.headline.monospaced()).foregroundStyle(Style.accent)
                    .frame(width: 30, height: 30).background(Style.field, in: RoundedRectangle(cornerRadius: 9))
                if revealed {
                    Text(drafts.mode.rawValue).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(drafts.seconds, specifier: "%.1f") s").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            CoachRead(coaching: drafts.coaching)
            ForEach(Array(drafts.coaching.replies.enumerated()), id: \.offset) { _, item in
                Divider()
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.style).font(.caption.weight(.semibold)).foregroundStyle(Style.accent)
                    Text(item.reply).font(.subheadline.weight(.medium)).textSelection(.enabled)
                    if !item.meaning.isEmpty {
                        Text(item.meaning).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).cardSurface()
    }

    private func compare() {
        let example = scenario
        let settings = preferences
        let first = ReplyComparison.Mode.allCases.randomElement() ?? .quick
        result = nil
        error = nil
        revealed = false
        task = Task {
            do {
                let drafts = try await ReplyComparison.run(example, with: settings, first: first)
                try Task.checkCancellation()
                result = drafts
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
            if !Task.isCancelled { task = nil }
        }
    }

    private func stop() {
        task?.cancel()
        task = nil
    }
}
#endif
