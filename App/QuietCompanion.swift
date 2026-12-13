import SwiftUI
import UIKit

/// Quiet companion, System board. Semantic text styles follow iOS text size.
enum Quiet {
    static func pair(_ day: UInt32, _ night: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? night : day
            return UIColor(red: CGFloat(rgb >> 16) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        let face: String
        switch weight {
        case .bold, .heavy, .black: face = "Bold"
        case .semibold, .medium: face = "SemiBold"
        default: face = "Regular"
        }
        return .custom("InstrumentSans-" + face, size: size, relativeTo: style)
    }

    static let title = sans(30, .semibold, relativeTo: .title)
    static let headline = sans(16, .semibold, relativeTo: .headline)
    static let text = sans(15)
    static let action = sans(15, .semibold, relativeTo: .subheadline)
    static let caption = sans(13.5, relativeTo: .footnote)
    static let label = sans(13.5, .semibold, relativeTo: .footnote)
    static let kicker = sans(12, .bold, relativeTo: .caption)

    static let paper = pair(0xF7F3EC, 0x151417)
    static let card = pair(0xFFFFFF, 0x222026)
    static let ink = pair(0x1C1B20, 0xF2EEE7)
    static let muted = pair(0x55515C, 0xB8B2BD)
    static let line = pair(0xCFC8BC, 0x56525C)
    static let bubble = pair(0xEFEAE2, 0x2E2B33)
    static let chat = pair(0xFAFAFA, 0x0C0C0E)
    static let keys = pair(0xE2DCD1, 0x2A282D)
    static let key = pair(0xFFFFFF, 0x4B4850)
    static let stone = pair(0xEAE4D9, 0x2B2830)
    static let teal = pair(0x0D6B58, 0x5FC3A8)
    static let mint = pair(0xDDEFE8, 0x17352D)
    static let deep = pair(0x0B5A49, 0x8FD9C3)
    static let clay = pair(0x9A4A22, 0xE8A47E)
    static let peach = pair(0xF6E3D6, 0x3A261B)
    static let amber = pair(0xFBEBC8, 0x3D3115)
}

struct QuietHeader: View {
    let title: String
    let detail: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Quiet.title).tracking(-0.65)
                .foregroundStyle(Quiet.ink).accessibilityAddTraits(.isHeader)
            Text(detail).font(Quiet.text).foregroundStyle(Quiet.muted).lineSpacing(3)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(color, in: RoundedRectangle(cornerRadius: 24))
    }
}

private struct QuietPage<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { content }
                .padding(.horizontal, 18).padding(.vertical, 12)
                .frame(maxWidth: 570).frame(maxWidth: .infinity)
        }
        .foregroundStyle(Quiet.ink)
        .background(Quiet.paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .buttonStyle(.plain)
        .scrollDismissesKeyboard(.interactively)
    }
}

/// Keep only aggregate counts in Home. Do not retain a conversation, name,
/// example, screenshot or edited suggestion in navigation state.
struct QuietSummary {
    var knowledge = "Writing habits and saved chats"
    var actions = "Automatic help and learning"
    var lastOpened: Date?

    @MainActor static func read(_ checks: SetupDetection) -> Self {
        var summary = Self()
        if checks.access { summary.lastOpened = KeyboardSetupCheck.load().keyboardAvailableAt }
        guard let owner = checks.owner else { return summary }
        do {
            try owner.withCurrent {
                let preferences = try Vault.load()
                let edits = try EditMemory.load()
                let typing = try TypingStyle.load()
                let chats = try SavedChatStore.keychain.count()
                var counts: [String] = []
                if !edits.pairs.isEmpty {
                    counts.append(edits.pairs.count == 1 ? "1 edit kept" : "\(edits.pairs.count) edits kept")
                } else if edits.hasPracticePatterns || typing.samples > 0 {
                    counts.append("Writing patterns")
                }
                if !preferences.myTexts.isEmpty { counts.append("Examples") }
                if chats > 0 { counts.append(chats == 1 ? "1 saved chat" : "\(chats) saved chats") }
                summary.knowledge = counts.isEmpty ? "Nothing saved yet" : counts.joined(separator: " · ")
                let auto = checks.automatic == true || preferences.automaticSelections == true
                let learns = edits.enabled || typing.enabled
                let mode = !checks.live ? "Live help off" : (auto ? "Automatic help" : "Only when you ask")
                summary.actions = mode + (learns ? " · learning on" : " · learning off")
            }
        } catch { return Self(lastOpened: summary.lastOpened) }
        return summary
    }
}

private struct QuietLink: View {
    let title: String
    let detail: String
    let route: CompanionRoute
    var hint: String? = nil
    var fill = Quiet.card
    var accent = Quiet.muted

    var body: some View {
        NavigationLink(value: route) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(hint == nil ? Quiet.headline : Quiet.sans(20, .semibold, relativeTo: .title3)).tracking(-0.35)
                    Text(detail).font(hint == nil ? Quiet.caption : Quiet.label)
                        .foregroundStyle(accent)
                    if let hint { Text(hint).font(Quiet.caption).foregroundStyle(Quiet.muted) }
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(Quiet.label)
            }
            .padding(.horizontal, 18).padding(.vertical, hint == nil ? 13 : 16)
            .background(fill, in: RoundedRectangle(cornerRadius: hint == nil ? 18 : 22))
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityValue([detail, hint].compactMap { $0 }.joined(separator: ". "))
    }
}

struct QuietBrand: View {
    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 7).fill(Color(red: 0.11, green: 0.106, blue: 0.125))
                Capsule().fill(.white).frame(width: 11, height: 7).offset(x: -2, y: -2)
                Capsule().fill(Color(red: 0.37, green: 0.76, blue: 0.66)).frame(width: 11, height: 7).offset(x: 2, y: 3)
            }.frame(width: 26, height: 26).accessibilityHidden(true)
            Text("NextBubble").font(Quiet.sans(16, .bold, relativeTo: .headline)).tracking(-0.3).accessibilityAddTraits(.isHeader)
        }.fixedSize()
    }
}

struct QuietHome<Capture: View, Balance: View>: View {
    let checks: SetupDetection
    let summary: QuietSummary
    let sessionEnded: Bool
    @ViewBuilder let capture: Capture
    @ViewBuilder let balance: Balance
    @Environment(\.dynamicTypeSize) private var size

    private var ready: Bool { checks.firstUnfinished == .done }

    var body: some View {
        QuietPage {
            ViewThatFits(in: .horizontal) {
                HStack { QuietBrand(); Spacer(); account }.fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading) { QuietBrand(); account }
            }
            status
            capture
            balance
            VStack(spacing: 8) {
                QuietLink(title: "What it knows", detail: summary.knowledge, route: .voice,
                          hint: "Your writing habits, people, screenshots", fill: Quiet.peach, accent: Quiet.clay)
                QuietLink(title: "What it does", detail: summary.actions, route: .settings,
                          hint: "Automatic help, highlighted text, learning, sharing", fill: Quiet.mint, accent: Quiet.deep)
                QuietLink(title: "What it needs", detail: ready ? "Keyboard and paste access" : "Setup in progress",
                          route: .needs, hint: "Setup, permissions and connection", fill: ready ? Quiet.stone : Quiet.amber,
                          accent: Quiet.ink)
            }
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                pill("How do I…?", .help)
                pill("Find something", .finder)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    @ViewBuilder private var account: some View {
        #if NEXTBUBBLE_HOSTED
        NavigationLink("Account & plan", value: CompanionRoute.connection)
            .font(Quiet.label).foregroundStyle(Quiet.deep).padding(.horizontal, 14)
            .frame(minHeight: 44).background(Quiet.mint, in: Capsule()).fixedSize()
        #endif
    }

    private func pill(_ title: String, _ route: CompanionRoute) -> some View {
        NavigationLink(value: route) {
            Text(title).font(Quiet.action).multilineTextAlignment(.center)
                .padding(.horizontal, 8).padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 48)
                .overlay(Capsule().strokeBorder(Quiet.line))
                .contentShape(Rectangle())
        }
    }

    private var next: (String, String) {
        switch checks.firstUnfinished {
        case .add where !checks.added:
            return ("Add NextBubble to your keyboards.", "Turn on Full Access in the same visit to Settings.")
        case .add, .switching:
            return ("Try your keyboard.", "Open NextBubble with the globe to check Full Access.")
        case .sample, .pasteHelp, .permission:
            return ("Check paste access.", "Try a sample and choose when to allow pasting.")
        case .mode:
            return ("Choose when to get help.", "You decide what goes to OpenAI and what stays on this iPhone.")
        case .signIn:
            #if NEXTBUBBLE_HOSTED
            return (checks.signedIn ? "Choose whether to use live help." : "Sign in for live help.", "You can already type with the keyboard.")
            #else
            return ("Connect live help.", "Check the AI connection for this development build.")
            #endif
        default:
            return ("Ready to try in a chat.", checks.automatic == true
                    ? "Copy a message and switch to NextBubble."
                    : "Copy a message, switch to NextBubble and tap Paste.")
        }
    }

    @ViewBuilder private var status: some View {
        if checks.pendingDeletion || sessionEnded {
            QuietLink(title: checks.pendingDeletion ? "Account deletion unconfirmed" : "Your session ended",
                      detail: checks.pendingDeletion ? "Live replies are off. Review your options." : "Sign in again to see your saved conversations.",
                      route: .connection, fill: Quiet.amber)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Circle().fill(ready ? Quiet.teal : Quiet.clay).frame(width: 10, height: 10)
                        .padding(3).background((ready ? Quiet.teal : Quiet.clay).opacity(0.18), in: Circle())
                    Text(ready ? "Keyboard" : "Next step").font(Quiet.label)
                        .foregroundStyle(ready ? Quiet.deep : Quiet.clay)
                }
                Group {
                    if ready, let date = summary.lastOpened, date <= Date() {
                        Text("Last opened \(date, style: .relative) ago.")
                    } else { Text(next.0) }
                }.font(Quiet.sans(25, .semibold, relativeTo: .title2)).tracking(-0.55).accessibilityAddTraits(.isHeader)
                Text(next.1).font(Quiet.text).foregroundStyle(Quiet.muted)
                if !ready {
                    NavigationLink("Finish setup", value: CompanionRoute.setup)
                        .font(Quiet.action).foregroundStyle(Quiet.paper)
                        .padding(.horizontal, 18).frame(minHeight: 44).background(Quiet.ink, in: Capsule())
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(ready ? Quiet.mint : Quiet.card, in: RoundedRectangle(cornerRadius: 24))
        }
    }
}

struct QuietNeeds: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var checks = SetupDetection.current()

    var body: some View {
        QuietPage {
            QuietHeader(title: "What it needs",
                        detail: checks.firstUnfinished == .done
                          ? "Setup is complete. If something changes, you can repeat a check."
                          : (checks.added ? "Finish the remaining checks or revisit a permission."
                                          : "Add NextBubble and turn on Allow Full Access in the same visit to Settings."),
                        color: Quiet.stone)
            QuietLink(title: checks.firstUnfinished == .done ? "Review setup" : "Finish setup",
                      detail: "Try the keyboard, check paste or practise sharing a screenshot.", route: .setup)
            VStack(alignment: .leading, spacing: 14) {
                check("In your keyboards", checks.added,
                      checks.added ? "NextBubble was detected." : "Open Settings → Keyboards and turn on NextBubble.")
                Divider()
                check("Full Access", checks.access, checks.access
                      ? "Confirmed when you last opened NextBubble’s keyboard."
                      : "Open the keyboard with the globe to confirm Full Access. This lets it paste and reach the AI.")
                Divider()
                check("Paste when you copy", checks.allowed, checks.allowed
                      ? "You confirmed Allow. iOS doesn’t show us the current setting."
                      : PastePermissionHelp.instructions)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .font(Quiet.action).padding(.horizontal, 18).frame(minHeight: 44)
                .foregroundStyle(Quiet.paper).background(Quiet.ink, in: Capsule())
                #if NEXTBUBBLE_HOSTED
                Divider()
                check("Signed in", checks.signedIn, checks.pendingDeletion
                      ? "Account deletion is awaiting confirmation."
                      : (checks.signedIn ? "Connected with Apple." : "Sign in with Apple to connect live help."))
                #endif
                Divider()
                check("Live help", checks.live, checks.live
                      ? "Live help is enabled. Requests need an internet connection."
                      : "The keyboard can still type while live help is off.")
            }
            .padding(16).background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
            #if NEXTBUBBLE_HOSTED
            QuietLink(title: "Account & plan", detail: "Sign-in, live help and your allowance", route: .connection)
            if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
               let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String {
                Text("Version \(version) · Build \(build)")
                    .font(Quiet.caption.monospacedDigit()).foregroundStyle(Quiet.muted)
                    .textSelection(.enabled).accessibilityIdentifier("needs.version")
            }
            #else
            QuietLink(title: "AI connection", detail: "Development build", route: .connection)
            if let sha = Bundle.main.object(forInfoDictionaryKey: "NBSourceRevision") as? String,
               sha.count == 40, sha.allSatisfy(\.isHexDigit),
               let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String {
                Text("Build \(build) · \(String(sha.prefix(12)))").font(.footnote.monospacedDigit())
                    .textSelection(.enabled).accessibilityLabel("Build \(build), commit \(String(sha.prefix(12)))")
            }
            #endif
        }
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                let latest = SetupDetection.current()
                if latest != checks { checks = latest }
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
    }

    private func check(_ title: String, _ done: Bool, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? Quiet.teal : Quiet.muted).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Quiet.headline)
                Text(detail).font(Quiet.text).foregroundStyle(Quiet.muted)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? "Checked" : "Not confirmed")
    }
}

struct QuietHelp: View {
    var body: some View {
        QuietPage {
            Text("How do I…?").font(Quiet.title).accessibilityAddTraits(.isHeader)
            Text("Try one move in a fictional chat. These examples work offline and nothing is sent.")
                .font(Quiet.text).foregroundStyle(Quiet.muted)
            VStack(spacing: 8) {
                QuietLink(title: "Understand a message", detail: "See what Marta means", route: .lesson(2))
                QuietLink(title: "Write in another language", detail: "Use a preview or keep your own words", route: .lesson(3))
                QuietLink(title: "Get ideas for a reply", detail: "Browse three ways to answer Noor", route: .lesson(1))
                QuietLink(title: "Give more context", detail: "Check who said what in Sam’s screenshot", route: .lesson(4))
                QuietLink(title: "Get a second opinion", detail: "Separate facts from guesses", route: .lesson(5))
            }
            QuietLink(title: "Capture a conversation", detail: "Choose a screenshot or review a sample", route: .capture, fill: Quiet.stone)
            QuietLink(title: "Replay the tour", detail: "Start again or practise your own conversation", route: .demo, fill: Quiet.mint)
        }
    }
}

struct QuietFinder: View {
    @State private var query = ""
    private struct Answer {
        let title: String
        let place: String
        let keywords: String
        let route: CompanionRoute
        init(_ title: String, _ place: String, _ keywords: String, _ route: CompanionRoute) {
            self.title = title
            self.place = place
            self.keywords = keywords
            self.route = route
        }
    }

    private var results: [Answer] {
        var answers: [Answer] = [
            Answer("See or forget what it learned", "What it knows", "voice edit habits words examples memory practise practice", .voice),
            Answer("Stop automatic help", "What it does", "highlight selection clipboard copy paste screenshot translate draft", .settings),
            Answer("Pause learning", "What it does", "edits typing habits opt out", .settings),
            Answer("Fix or discard a screenshot", "Capture a conversation", "share photo speaker", .capture),
            Answer("Find or forget a person", "Saved conversations", "messages history delete chat", .conversations),
            Answer("Fix my keyboard", "What it needs", "access setup settings permission paste keyboard connection globe", .needs),
            Answer("Check my data", "Privacy and data", "analytics diagnostics crash sharing", .privacy),
            Answer("Try an example", "How do I…?", "replay practice tour demo translate reply", .help)
        ]
        #if NEXTBUBBLE_HOSTED
        answers.append(Answer("My plan, allowance or account", "Account and plan", "sign in out apple subscription limits delete live help", .connection))
        #else
        answers.append(Answer("Set up live help", "AI connection", "developer api key", .connection))
        #endif
        let words = query.split(whereSeparator: \.isWhitespace)
        return answers.filter { answer in
            let index = answer.title + " " + answer.place + " " + answer.keywords
            return words.allSatisfy { index.localizedStandardContains(String($0)) }
        }
    }

    var body: some View {
        QuietPage {
            Text("Find something").font(Quiet.title).accessibilityAddTraits(.isHeader)
            TextField("Search controls and help", text: $query)
                .autocorrectionDisabled().textInputAutocapitalization(.never)
                .padding(14).background(Quiet.card, in: RoundedRectangle(cornerRadius: 16))
            if results.isEmpty {
                ContentUnavailableView.search(text: query)
                Button("Show all controls") { query = "" }.foregroundStyle(Quiet.teal).frame(minHeight: 44)
            }
            ForEach(results, id: \.title) { answer in
                QuietLink(title: answer.title, detail: answer.place, route: answer.route)
            }
        }
    }
}
