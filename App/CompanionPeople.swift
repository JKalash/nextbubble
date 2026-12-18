import SwiftUI

struct CompanionPeople: View {
    @State private var owner: Vault.CaptureContext?
    @State private var people: [SavedChat] = []
    @State private var selected: UUID?
    @State private var forgotten: SavedChat?
    @State private var error: String?
    @Environment(\.scenePhase) private var phase

    @State private var showPreviews = false

    private var namesakes: Set<UUID> {
        let groups = Dictionary(grouping: people) {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines)
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        }
        return Set(groups.values.filter { $0.count > 1 }.flatMap { $0.map(\.id) })
    }

    var body: some View {
        let duplicates = namesakes
        CompanionInner(gap: 10) {
            Text("People").companionTitle().padding(.bottom, 6)
            if !duplicates.isEmpty {
                Button(LocalizedStringKey(showPreviews ? "Hide last messages" : "Show last messages")) { showPreviews.toggle() }
                    .font(Quiet.action).frame(minHeight: 44)
            }
            ForEach(people) { person in
                Button { selected = person.id } label: {
                    HStack(spacing: 12) {
                        avatar(person, size: 38)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: person.name).font(Quiet.headline)
                            if showPreviews, duplicates.contains(person.id), let last = person.thread.turns.last {
                                Text(verbatim: last.text).font(Quiet.caption).foregroundStyle(Quiet.muted)
                                    .lineLimit(2).privacySensitive()
                            } else {
                                Text(detail(person)).font(Quiet.caption).foregroundStyle(Quiet.muted)
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
                    .background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
                }.firstArrival()
            }
            if people.isEmpty && error == nil { Text("Nobody yet.").font(Quiet.sans(16)).foregroundStyle(Quiet.muted) }
            if let error { Text(error).font(Quiet.text) }
        }
        .navigationDestination(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
            if let person = people.first(where: { $0.id == selected }) {
                personPage(person)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let forgotten {
                CompanionUndo(text: String(localized: "\(forgotten.name) forgotten.")) { undo(forgotten) }
            }
        }
        .task(id: forgotten?.id) {
            guard forgotten != nil else { return }
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            forgotten = nil
        }
        .onAppear { load() }
        .onDisappear { showPreviews = false }
        .onChange(of: phase) { _, value in
            if value == .active { load() } else { forgotten = nil }
        }
    }

    private func avatar(_ person: SavedChat, size: CGFloat) -> some View {
        Text(verbatim: String(person.name.prefix(1)).uppercased())
            .font(Quiet.sans(size == 38 ? 16 : 28, .bold)).minimumScaleFactor(0.6)
            .frame(width: size, height: size).background(Quiet.stone, in: Circle()).accessibilityHidden(true)
    }

    private func detail(_ person: SavedChat) -> String {
        if let language = person.thread.turns.last(where: { $0.speaker == .me && $0.language != nil })?.language {
            return String(localized: "You write in ") + language.displayName
        }
        let count = person.thread.turns.count
        return count == 1 ? String(localized: "1 saved message") : String(localized: "\(count) saved messages")
    }

    private func personPage(_ person: SavedChat) -> some View {
        VStack(spacing: 0) {
            CompanionBack(label: "People")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    avatar(person, size: 72)
                    Text(verbatim: person.name).companionTitle()
                    Text(detail(person)).font(Tour.meaning(20)).foregroundStyle(Quiet.teal)
                    #if NEXTBUBBLE_HOSTED
                    if let owner {
                        ChatAudiencePicker(chat: person, owner: owner) { _ in load() }
                    }
                    #endif
                    if let error { Text(error).font(Quiet.text) }
                    Spacer(minLength: 20)
                    Button { forget(person) } label: {
                        Text("Forget \(person.name)")
                            .font(Quiet.headline).foregroundStyle(Quiet.danger)
                            .frame(maxWidth: .infinity, minHeight: 54).background(Quiet.stone, in: Capsule())
                    }.accessibilityHint("Removes this conversation and its examples from this iPhone.")
                }
                .padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 26)
                .containerRelativeFrame(.vertical, alignment: .top)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .foregroundStyle(Quiet.ink).background(Quiet.paper.ignoresSafeArea()).buttonStyle(.plain)
    }

    private func load() {
        showPreviews = false
        do {
            let context = try Vault.captureContext()
            guard owner == nil || context == owner else { throw TranslateIssue("Your account changed.") }
            owner = context
            people = try context.withCurrent { try SavedChatStore.keychain.list() }
            if !people.contains(where: { $0.id == selected }) { selected = nil }
        } catch {
            selected = nil
            forgotten = nil
            people = []
            self.error = error.localizedDescription
        }
    }

    private func forget(_ person: SavedChat) {
        guard let owner else { return }
        do {
            try owner.withCurrent {
                try SavedChatStore.keychain.remove(unchanged: person)
            }
            selected = nil
            forgotten = person
            self.error = nil
        } catch { self.error = error.localizedDescription }
        load()
    }

    private func undo(_ person: SavedChat) {
        guard let owner else { return }
        forgotten = nil
        do {
            guard try owner.withCurrent({ try SavedChatStore.keychain.save(person) }) else {
                throw TranslateIssue("This chat already exists.")
            }
            self.error = nil
        } catch { self.error = error.localizedDescription }
        load()
    }
}

#if NEXTBUBBLE_HOSTED
/// Only the owner assigns a saved conversation to a discovered audience.
/// Never derive a relationship from the display name or form of address.
struct ChatAudiencePicker: View {
    let chat: SavedChat
    let owner: Vault.CaptureContext
    let updated: (SavedChat) -> Void
    @Environment(\.scenePhase) private var phase
    @State private var seed: String?
    @State private var choices: [VoicePortrait.Context] = []
    @State private var problem: String?

    private var selected: String? {
        guard let selection = chat.audience, selection.seed == seed,
              choices.contains(where: { $0.id == selection.id }) else { return nil }
        return selection.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !choices.isEmpty {
                HStack {
                    Text("Bubbleprint audience").font(Quiet.headline)
                    Spacer()
                    Picker("Bubbleprint audience", selection: Binding(get: { selected }, set: choose)) {
                        Text("No audience").tag(String?.none)
                        ForEach(choices, id: \.id) { group in
                            Text(verbatim: group.label).tag(Optional(group.id))
                        }
                    }.labelsHidden().pickerStyle(.menu).accessibilityIdentifier("saved.audience")
                }
                Text("Only used when you choose this saved chat.").font(Quiet.caption).foregroundStyle(Quiet.muted)
            }
            if let problem { Text(problem).font(Quiet.caption).foregroundStyle(Quiet.danger) }
        }
        .onChange(of: phase, initial: true) { _, value in
            if value == .active { refresh() }
            else { choices = []; seed = nil }
        }
    }

    private func refresh() {
        let profile = try? owner.withCurrent { try TypingStyle.load().portrait }
        choices = profile?.contexts ?? []
        seed = profile?.seed
    }

    private func choose(_ id: String?) {
        guard let seed else { return }
        do {
            let saved = try owner.withCurrent {
                let profile = try TypingStyle.load().portrait
                guard let profile, profile.seed == seed,
                      profile.contexts == choices else {
                    throw TranslateIssue("Your examples changed. Choose the messages again.", retryable: false)
                }
                let selection = id.map { SavedChat.Audience(seed: seed, id: $0) }
                return try SavedChatStore.keychain.setAudience(selection, in: chat)
            }
            problem = nil
            updated(saved)
        } catch {
            refresh()
            problem = error.localizedDescription
        }
    }
}
#endif
