import SwiftUI
#if NEXTBUBBLE_HOSTED
import AuthenticationServices
#endif

@MainActor enum LiveHelpChoice {
    static func save(_ enabled: Bool, for owner: Vault.CaptureContext) throws {
        let version = UIPasteboard.general.changeCount
        #if NEXTBUBBLE_HOSTED
        let current = try owner.withCurrent { LiveSession.current() }
        if !enabled, let current {
            _ = try current.settingConsent(false, pasteboardVersion: 0)
            return
        }
        #endif
        _ = try owner.updateSuggestions {
            $0.setAutomaticReplies(enabled, pasteboardVersion: version)
            $0.automaticScreenshotsSince = enabled ? Date() : nil
            $0.automaticSelections = enabled
        }
        #if NEXTBUBBLE_HOSTED
        if let current { _ = try current.settingConsent(true, pasteboardVersion: version, automatic: true) }
        #endif
    }
}

private struct Arrival: ViewModifier {
    let delay: Double
    let rise: CGFloat
    @Environment(\.accessibilityReduceMotion) var reduce
    @State private var visible = false
    func body(content: Content) -> some View {
        content.opacity(visible ? 1 : 0).offset(y: visible || reduce ? 0 : rise)
            .allowsHitTesting(visible).accessibilityHidden(!visible)
            .task {
                if reduce { visible = true; return }
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: rise == 60 ? 0.5 : 0.45)) { visible = true }
            }
    }
}

extension View {
    func firstArrival(_ delay: Double = 0, rise: CGFloat = 10) -> some View {
        modifier(Arrival(delay: delay, rise: rise))
    }
}

struct FirstButton: ButtonStyle {
    var secondary = false
    var height: CGFloat = 56
    var size: CGFloat = 17
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Quiet.sans(size, .semibold)).padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: height)
            .foregroundStyle(secondary ? Quiet.ink : Quiet.paper)
            .background(secondary ? Quiet.stone : Quiet.ink, in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct LiveHelpPrompt: View {
    let accept: () -> Void
    let decline: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Turn on AI help?").font(Quiet.sans(22, .semibold)).tracking(-0.22).firstArrival(0.4)
            Text("Paused drafts, new copies, selected text and text from screenshots you share can go to AI automatically. Turn it off any time in Account.")
                .font(Quiet.sans(14.5)).lineSpacing(3).fixedSize(horizontal: false, vertical: true).firstArrival(0.8)
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                Button("Not now", action: decline).buttonStyle(FirstButton(secondary: true, height: 52, size: 16))
                Button("Turn on", action: accept).buttonStyle(FirstButton(height: 52, size: 16))
            }.firstArrival(1.2)
        }.padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 12)
            .foregroundStyle(Quiet.ink).background(Quiet.keys)
    }
}

struct FirstPage<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        GeometryReader { frame in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content() }
                    .frame(maxWidth: .infinity, minHeight: max(0, frame.size.height - 22), alignment: .leading)
                    .padding(.horizontal, 26).padding(.top, 9).padding(.bottom, 13)
            }.scrollBounceBehavior(.basedOnSize)
        }
    }
}

struct FirstRun: View {
    nonisolated static func key(_ name: String) -> String {
        #if ONBOARDING_TESTS
        if let trial = ProcessInfo.processInfo.environment["SETUP_TRIAL"] { return "firstRun.v2." + trial + "." + name }
        #endif
        return "firstRun.v2." + name
    }

    enum Step: Int { case hello, learn, keyboard, live, save, paste, ready }
    static func recentTrip(_ timestamp: Double) -> Bool {
        (0...1800).contains(Date().timeIntervalSince1970 - timestamp)
    }

    static var interruptedReplay: Bool {
        let defaults = UserDefaults.standard
        switch Step(rawValue: defaults.integer(forKey: key("chapter"))) {
        case .keyboard: return recentTrip(defaults.double(forKey: key("keyboardSettingsTrip")))
        case .paste: return recentTrip(defaults.double(forKey: key("pasteTrip")))
        default: return false
        }
    }

    let entry: Step
    var canClose = false
    let finish: () -> Void
    @AppStorage(FirstRun.key("chapter")) private var saved = 0
    @Environment(PracticeCarry.self) private var carry
    @Environment(\.scenePhase) private var phase
    @State private var step: Step = .hello
    @State private var restored = false
    @State private var resuming = false
    @State private var checks = SetupDetection()
    @State private var fieldOpened: Date?
    @State private var agreement: Vault.CaptureContext?
    @AppStorage(FirstRun.key("keyboardSettingsTrip")) private var settingsTrip = 0.0
    @AppStorage(FirstRun.key("pasteTrip")) private var pasteTrip = 0.0
    @State private var visited = false
    @State private var problem: String?
    @State private var introOwner: Vault.CaptureContext?

    private func go(_ value: Step) {
        settingsTrip = 0
        pasteTrip = 0
        step = value
        resuming = false
        if entry == .hello { saved = value.rawValue }
    }

    private func done() {
        settingsTrip = 0
        pasteTrip = 0
        if entry == .hello { saved = 0 }
        carry.endAgreement()
        carry.clear()
        finish()
    }

    private func refresh() {
        let next = SetupDetection.current(fieldOpened: fieldOpened)
        if next.owner != checks.owner {
            introOwner = next.owner
            if agreement != next.owner { agreement = nil }
        }
        if checks != next { checks = next }
        if carry.owner != nil && next.owner != carry.owner { carry.clear() }
    }

    var body: some View {
        VStack(spacing: 0) {
            if step != .hello && step != .ready {
                ZStack {
                    HStack(spacing: 6) {
                        ForEach(1...5, id: \.self) { n in
                            Capsule().fill(n <= step.rawValue ? Quiet.ink : Quiet.line)
                                .frame(width: n == step.rawValue ? 22 : 6, height: 6)
                        }
                    }.accessibilityElement(children: .ignore)
                        .accessibilityLabel("Step \(step.rawValue) of 5")
                    if canClose {
                        HStack {
                            Button(action: done) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Quiet.muted)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Close setup")
                            .accessibilityIdentifier("setup.close")
                            Spacer()
                        }
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: canClose ? 44 : 22)
            } else if canClose && step == .hello {
                HStack {
                    Button(action: done) {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Quiet.muted)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close setup")
                    .accessibilityIdentifier("setup.close")
                    Spacer()
                }
                .padding(.horizontal, 12)
            }
            Group {
                switch step {
                case .hello:
                    MayaStart(start: start, skip: done, resume: resuming,
                              needsAgreement: agreement == nil && !checks.live)
                case .learn:
                    MayaChat(finish: { go(.keyboard) })
                case .keyboard: keyboard
                case .live:
                    FirstLive(checks: checks, agreement: agreement, opened: { fieldOpened = Date() },
                              accept: approve, back: { go(.keyboard) }, next: { go(.save) })
                case .save:
                    FirstSignIn(checks: checks, agreement: agreement, next: { go(.paste) })
                case .paste: FirstCopy(trip: $pasteTrip, finish: { go(.ready) })
                case .ready: ready
                }
            }.id(step)
        }
        .frame(maxWidth: 580).frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.container, edges: step == .hello || step == .ready ? .vertical : [])
        .font(Quiet.sans(16)).foregroundStyle(Quiet.ink).background(Quiet.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            refresh()
            if !restored {
                restored = true
                step = entry
                resuming = entry == .hello && saved > 0 && Step(rawValue: saved) != nil
                introOwner = checks.owner
                if let owner = checks.owner {
                    if saved > 0 { carry.restore(owner) }
                    if checks.live || carry.agreedOwner == owner { agreement = owner }
                }
                if resuming, saved == Step.paste.rawValue,
                   Self.recentTrip(pasteTrip) {
                    step = .paste
                    resuming = false
                }
                returnFromSettings()
            }
        }
        .onChange(of: phase) { _, value in
            if value == .active { returnFromSettings() }
        }
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                if step != .learn && step != .hello && step != .ready { refresh() }
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
        .alert("Couldn't save that choice", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }

    private func start() {
        let target = resuming ? Step(rawValue: saved) ?? .learn : .learn
        if agreement == nil {
            guard let granted = approve() else { return }
            do { try carry.agree(granted) }
            catch {
                agreement = nil
                problem = error.localizedDescription
                return
            }
        }
        go(target)
    }

    private func approve() -> Vault.CaptureContext? {
        do {
            guard let owner = checks.owner, owner == introOwner else {
                introOwner = checks.owner
                throw TranslateIssue("Your account changed. Check the choice again.")
            }
            try LiveHelpChoice.save(true, for: owner)
            let confirmed = try Vault.captureContext()
            guard owner.sameSession(as: confirmed) else {
                throw TranslateIssue("Your account changed. Check the choice again.")
            }
            agreement = confirmed
            if carry.owner == owner { carry.owner = agreement }
            refresh()
            return confirmed
        } catch { problem = error.localizedDescription; return nil }
    }

    private var keyboard: some View {
        FirstPage {
            VStack(alignment: .leading, spacing: 26) {
                Text("Add the keyboard.").font(Quiet.sans(34, .semibold, relativeTo: .title)).tracking(-0.68).firstArrival()
                if visited || checks.access {
                    VStack(alignment: .leading, spacing: 14) {
                        check("NextBubble", checks.added)
                        check("Allow Full Access", checks.access)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("KEYBOARDS").font(.system(size: 12)).foregroundStyle(Color(white: 0.36)).padding(.leading, 6)
                        VStack(spacing: 0) {
                            SwitchExample(label: "NextBubble", delay: 1.4)
                            Color(white: 0.9).frame(height: 1).padding(.leading, 14)
                            SwitchExample(label: "Allow Full Access", delay: 2.2)
                        }.background(.white, in: RoundedRectangle(cornerRadius: 12))
                    }.padding(14).background(Color(red: 0.95, green: 0.95, blue: 0.97), in: RoundedRectangle(cornerRadius: 20)).firstArrival(0.5)
                }
                Text(LocalizedStringKey(visited && !checks.access ? "We’ll check Full Access when you open the keyboard." : "Full Access lets it help with what you type."))
                    .font(Quiet.text).foregroundStyle(Quiet.muted).lineSpacing(3).firstArrival(visited || checks.access ? 0 : 2.8)
            }
            Spacer(minLength: 24)
            if visited || checks.access {
                Button("Next") { go(.live) }.buttonStyle(FirstButton()).firstArrival(0.5)
                if !checks.access {
                    Button("Open Settings again", action: openSettings).font(Quiet.caption).frame(maxWidth: .infinity, minHeight: 44)
                }
            } else {
                Button("Open Settings", action: openSettings).buttonStyle(FirstButton()).firstArrival(0.8)
            }
        }
    }

    // iOS may terminate the containing app when an input mode is added.
    // Resume the practice field even if the keyboard ID isn't visible yet.
    // Only the extension's fresh receipt can confirm Full Access.
    private func returnFromSettings() {
        guard settingsTrip > 0 else { return }
        let recent = Self.recentTrip(settingsTrip)
        settingsTrip = 0
        guard recent,
              step == .keyboard || (step == .hello && saved == Step.keyboard.rawValue) else { return }
        visited = true
        fieldOpened = nil
        refresh()
        go(.live)
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        // Persist before handing off. The completion handler may never run.
        settingsTrip = Date().timeIntervalSince1970
        #if ONBOARDING_TESTS
        if SetupDetection.advanceFixture(to: 1) {
            if ProcessInfo.processInfo.environment["INTERRUPT_SETTINGS"] != "1" { returnFromSettings() }
            return
        }
        #endif
        UIApplication.shared.open(url) { success in
            if !success { settingsTrip = 0 }
        }
    }

    private func check(_ label: String, _ ok: Bool) -> some View {
        HStack(spacing: 14) {
            Circle().fill(ok ? Quiet.teal : Color.clear).overlay {
                if ok { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Quiet.paper) }
                else { Circle().strokeBorder(Quiet.line, lineWidth: 2) }
            }.frame(width: 28, height: 28)
            Text(LocalizedStringKey(label)).font(Quiet.sans(19, .semibold))
        }.accessibilityElement(children: .combine).accessibilityValue(Text(ok ? String(localized: "Verified") : String(localized: "Not verified")))
    }

    private var ready: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            VStack(alignment: .leading, spacing: 14) {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 16).fill(Color(red: 0.11, green: 0.106, blue: 0.125))
                    Capsule().fill(Color(red: 0.97, green: 0.95, blue: 0.925)).frame(width: 22, height: 14).offset(x: 12, y: 16)
                    Capsule().fill(Color(red: 0.373, green: 0.765, blue: 0.659)).frame(width: 22, height: 14).offset(x: 22, y: 27)
                }.frame(width: 56, height: 56).firstArrival()
                Text("You’re ready.").font(Quiet.sans(38, .semibold, relativeTo: .largeTitle)).tracking(-0.95).firstArrival(0.4)
                Text("Go say something.").font(Tour.meaning(21)).foregroundStyle(Quiet.muted).firstArrival(0.9)
            }
            Spacer()
            Button("Done", action: done).buttonStyle(FirstButton()).firstArrival(1.4)
        }.padding(.horizontal, 28).padding(.bottom, 26)
    }
}

struct SwitchExample: View {
    let label: String
    let delay: Double
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) var reduce
    var body: some View {
        HStack {
            Text(LocalizedStringKey(label)).font(.system(size: 17)).foregroundStyle(.black)
            Spacer()
            Capsule().fill(on ? Color(red: 0.204, green: 0.78, blue: 0.35) : Color(white: 0.92))
                .frame(width: 51, height: 31)
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle().fill(.white).frame(width: 27, height: 27).shadow(color: .black.opacity(0.3), radius: 2, y: 1).padding(2)
                }
        }.padding(.horizontal, 14).padding(.vertical, 12).accessibilityLabel("Turn on \(NSLocalizedString(label, comment: ""))")
        .task {
            if reduce { on = true; return }
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            withAnimation(.easeInOut(duration: 0.25)) { on = true }
        }
    }
}
