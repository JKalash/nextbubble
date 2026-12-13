import SwiftUI

@MainActor
struct SetupFlow: View {
    let onFinish: () -> Void
    let replay: () -> Void
    let selectedMode: (Vault.CaptureContext, Bool) -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @FocusState private var focused: Bool
    @AccessibilityFocusState private var titleFocus: Bool
    @State private var stage: SetupStage
    @State private var visited: [SetupStage] = []
    @State private var state: SetupDetection
    @State private var automatic: Bool
    @State private var requestedSettings = false
    @State private var fieldOpened: Date?
    @State private var copied = false
    @State private var shooting = false
    @State private var draft = ""
    @State private var error: String?
    @State private var highlight = 0

    init(onFinish: @escaping () -> Void, replay: @escaping () -> Void,
         selectedMode: @escaping (Vault.CaptureContext, Bool) -> Void) {
        self.selectedMode = selectedMode
        self.onFinish = onFinish
        self.replay = replay
        let now = SetupDetection.current()
        _state = State(initialValue: now)
        _stage = State(initialValue: now.firstUnfinished)
        _automatic = State(initialValue: now.automatic ?? true)
    }

    private var transition: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button(action: back) {
                    Image(systemName: "chevron.left").font(.body.weight(.medium))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .foregroundStyle(Tour.soft).accessibilityLabel("Back").padding(.leading, -12)
                TourProgress(count: 6, step: stage.number, fraction: stage == .signIn ? 0 : 1)
                Text("\(stage.number) of 6").font(Tour.body(12.5, .bold)).foregroundStyle(Tour.soft)
            }
            .padding(.horizontal, 22)
            GeometryReader { available in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        page
                        if let error {
                            Text(error).font(Tour.body(13, .semibold)).foregroundStyle(Tour.peach)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: max(0, available.size.height - 30), alignment: .topLeading)
                    .padding(.horizontal, 22).padding(.top, 10).padding(.bottom, 20)
                    .id(stage).transition(transition)
                }
                .scrollDismissesKeyboard(.interactively)
                .id(stage)
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 570).frame(maxWidth: .infinity)
        .onboardingSurface()
        .onAppear { refresh() }
        .onChange(of: scenePhase) { _, value in
            if value == .background && stage == .switching {
                // A keyboard opened in another app while we were away must
                // never count as a switch in the practice field.
                focused = false
                fieldOpened = nil
            } else if value == .active {
                if stage == .switching && fieldOpened == nil { fieldOpened = Date() }
                refresh()
            }
        }
        .onChange(of: focused) { _, value in
            if value && stage == .switching {
                #if ONBOARDING_TESTS
                _ = SetupDetection.advanceFixture(to: 3)
                #endif
                refresh()
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                refresh()
                do { try await Task.sleep(for: .seconds(1)) }
                catch { break }
            }
        }
        .task(id: stage) {
            titleFocus = true
            guard stage == .add, !voiceOver, !reduceMotion else { return }
            while !Task.isCancelled && !state.added {
                do { try await Task.sleep(for: .milliseconds(900)) }
                catch { break }
                withAnimation(.easeInOut(duration: 0.35)) { highlight = (highlight + 1) % 5 }
            }
        }
    }

    @ViewBuilder private var page: some View {
        switch stage {
        case .add: addKeyboard
        case .access: fullAccess
        case .switching: switchKeyboard
        case .sample: sample
        case .pasteHelp: pasteHelp
        case .permission: permission
        case .share: share
        case .mode, .signIn:
            if state.pendingDeletion {
                heading("Account", "Account deletion unconfirmed",
                        "Live replies are off. Review your account before choosing when to get suggestions.")
                Spacer(minLength: 0)
                NavigationLink("Review account", value: CompanionRoute.connection)
                    .buttonStyle(TourPill()).tourHalo(true, radius: 48)
                link("Not now, keep practising offline") { go(.done) }
            } else if stage == .mode { mode }
            else { signIn }
        case .done: done
        }
    }

    private func refresh() {
        let next = SetupDetection.current(fieldOpened: focused && stage == .switching ? fieldOpened : nil)
        if state.pendingDeletion && !next.pendingDeletion && stage == .signIn && next.automatic == nil {
            go(.mode)
        }
        if state.owner != next.owner { automatic = next.automatic ?? true }
        if next != state {
            withAnimation(.easeInOut(duration: 0.2)) { state = next }
        }
        if stage == .pasteHelp && next.pasted { go(.sample) }
        if stage == .permission && !next.pasted { go(next.firstUnfinished) }
        if stage == .signIn && next.live && next.automatic != nil { go(.done) }
    }

    // Back follows the path taken. Skipping a check must not put its
    // confirmation screen in the path. Returning to a previous screen
    // removes the detour (for example, opening Full Access help twice).
    private func go(_ target: SetupStage) {
        guard target != stage else { return }
        if target == .done {
            visited.removeAll()
        } else if let index = visited.firstIndex(of: target) {
            visited.removeSubrange(index...)
        } else {
            visited.append(stage)
        }
        show(target)
    }

    private func show(_ target: SetupStage) {
        focused = false
        draft = ""
        fieldOpened = nil
        shooting = false
        copied = false
        requestedSettings = false
        error = nil
        highlight = 0
        withAnimation(reduceMotion ? .easeInOut(duration: 0.18) : .easeInOut(duration: 0.4)) {
            stage = target
        }
    }

    private func back() {
        if let previous = visited.last {
            go(previous)
            return
        }
        // A relaunch starts with the first unfinished check and no path.
        // Revisit the previous check, never an optional help page.
        switch stage {
        case .add: onFinish()
        case .access: show(.add)
        case .switching: show(.access)
        case .sample: show(.switching)
        case .pasteHelp, .permission: show(.sample)
        case .share: show(state.pasted ? .permission : .sample)
        case .mode: show(.share)
        case .signIn: show(state.pendingDeletion ? .share : .mode)
        case .done: show(.mode)
        }
    }

    private func finishKeyboardPractice() {
        if visited.contains(.done) { go(.done) }
        else if state.shared { finishShare() }
        else { go(.share) }
    }

    private func finishShare() {
        // Fixing an individual checklist item should not ask someone to
        // change a mode they chose earlier or reconnect an active account.
        if visited.contains(.done) || (state.live && state.automatic != nil) { go(.done) }
        else { go(.mode) }
    }

    private func openCheck(_ target: SetupStage) {
        switch target {
        case .switching, .sample, .permission:
            // These checks need the keyboard, access and a switch first.
            go(state.firstUnfinished)
        default:
            go(target)
        }
    }

    private func settings() {
        focused = false
        requestedSettings = true
        #if ONBOARDING_TESTS
        if SetupDetection.advanceFixture(to: 1) {
            refresh()
            return
        }
        #endif
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url) { success in
            if !success { error = "Open Settings from your Home Screen, then follow the path here." }
        }
    }

    private func heading(_ eyebrow: String, _ title: String, _ hint: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(eyebrow.uppercased()).font(Tour.body(11, .bold)).tracking(1).foregroundStyle(Tour.teal)
            Text(title).font(Tour.serif(30)).tracking(-0.6).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader).accessibilityFocused($titleFocus)
            Text(hint).font(Tour.body(14.5)).foregroundStyle(Tour.muted)
                .lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
        }
    }

    private func status(_ text: String, checked: Bool, waiting: Bool = false) -> some View {
        HStack(spacing: 10) {
            if checked {
                Image(systemName: "checkmark.circle.fill").font(.title3)
                    .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                    .accessibilityHidden(true)
            } else if waiting {
                ProgressView().controlSize(.small).accessibilityHidden(true)
            } else {
                Circle().fill(Tour.soft.opacity(0.55)).frame(width: 8, height: 8).accessibilityHidden(true)
            }
            Text(text).font(Tour.body(13.5, .semibold)).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(checked ? Tour.deep : Tour.muted)
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(checked ? Tour.wash : Tour.bubble, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
        .accessibilityValue(checked ? "Checked" : "Not checked")
        .animation(reduceMotion ? .easeIn(duration: 0.2) : .spring(duration: 0.4, bounce: 0.28), value: checked)
    }

    private func action(_ title: String, verified: Bool = false, perform: @escaping () -> Void) -> some View {
        Button(title, action: perform).buttonStyle(TourPill(teal: verified)).tourHalo(true, radius: 48)
    }

    private func link(_ title: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(title)
                .font(Tour.body(13.5, .semibold)).foregroundStyle(Tour.soft)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Tour.body(12.5)).foregroundStyle(Tour.soft)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    private var addKeyboard: some View {
        Group {
            heading("Setup", "Add NextBubble to your keyboards",
                    "iOS only lets you do this in Settings. We’ll open it for you. Follow the highlighted path, then come back.")
            VStack(alignment: .leading, spacing: 0) {
                Text("IN iOS SETTINGS").tracking(0.6).font(Tour.body(11, .bold))
                    .foregroundStyle(Tour.soft).padding(.horizontal, 16).padding(.vertical, 10)
                ForEach(Array(["General", "Keyboard", "Keyboards", "Add New Keyboard…", "NextBubble"].enumerated()), id: \.offset) { i, label in
                    let active = state.added ? i == 4 : highlight == i
                    HStack(spacing: 12) {
                        Text("\(i + 1)").font(Tour.body(12, .bold)).foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(i == 4 ? Tour.ink : i == 3 ? Tour.teal : Tour.soft, in: RoundedRectangle(cornerRadius: 8))
                        Text(label).font(Tour.body(15, active || state.added || i < highlight ? .bold : .medium))
                        Spacer()
                        if active { Image(systemName: "smallcircle.filled.circle.fill").foregroundStyle(Tour.teal).accessibilityHidden(true) }
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(Tour.soft).accessibilityHidden(true)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10).background(active ? Tour.wash : .white)
                    .accessibilityElement(children: .combine)
                }
            }.padding(.vertical, 8).clipShape(RoundedRectangle(cornerRadius: 22)).tourCard()
            // On some devices activeInputModes omits the extension even after
            // installation. Let the user reach the real keyboard check without
            // requiring another trip to Settings or claiming we detected it.
            if state.added {
                status("NextBubble is added", checked: true)
                Spacer(minLength: 0)
                action("Continue", verified: true) { go(.access) }
                note("Nice. Next, one switch that lets it help you.")
            } else if requestedSettings {
                status("We’ll confirm when you open NextBubble in the practice field.", checked: false)
                Spacer(minLength: 0)
                action("I added NextBubble") { go(.access) }
                link("Open Settings again", settings)
            } else {
                status("Keyboard not confirmed yet", checked: false)
                Spacer(minLength: 0)
                action("Open Settings", perform: settings)
                note("If Settings opens on NextBubble, tap Keyboards or go back to General.")
                link("Already added it? Check Full Access") { go(.access) }
            }
        }
    }

    private var fullAccess: some View {
        Group {
            heading("Setup", "Turn on Full Access",
                    "This lets NextBubble go online to write replies. iOS shows a scary-sounding warning for every keyboard. Here’s what it really means for this one.")
            VStack(alignment: .leading, spacing: 13) {
                Text("Keyboards › NextBubble").font(Tour.body(12, .semibold)).foregroundStyle(Tour.soft)
                Divider()
                HStack {
                    Text("Allow Full Access").font(Tour.body(15, .semibold))
                    Spacer()
                    Capsule().fill(Tour.teal).frame(width: 48, height: 28)
                        .overlay(alignment: .trailing) { Circle().fill(.white).padding(2) }.accessibilityHidden(true)
                }
            }.padding(16).tourCard().accessibilityElement(children: .ignore)
                .accessibilityLabel("Example setting. Turn on Allow Full Access in Settings.")
            VStack(alignment: .leading, spacing: 10) {
                Text("Goes to the AI").font(Tour.body(12, .bold)).foregroundStyle(Tour.deep)
                Text("With live replies on, messages you copy or share, context you choose and relevant wording examples. In automatic mode, paused drafts in another language can go for translation.")
                Divider()
                Text("Stays on your phone").font(Tour.body(12, .bold)).foregroundStyle(Tour.muted)
                Text("Screenshot images and your saved library. Only selected text and examples leave the phone.")
            }.font(Tour.body(13)).lineSpacing(2).padding(16).tourCard()
            status(state.access ? "Full Access checked" : "We’ll confirm on the next step when you open the keyboard.",
                   checked: state.access)
            Spacer(minLength: 0)
            if state.access {
                action("Continue", verified: true) { go(.switching) }
            } else if requestedSettings {
                action("Check on the next step") { go(.switching) }
                link("Open Settings again", settings)
            } else {
                action("Open Settings", perform: settings)
                link("Skip for now: typing still works, replies won’t") { go(.switching) }
            }
        }
    }

    private var practiceField: some View {
        TextField("", text: $draft, prompt: Text("Tap here to type").foregroundColor(Tour.soft))
            .accessibilityLabel("Practice typing")
            .font(Tour.body(15)).focused($focused)
            .padding(.horizontal, 16).frame(minHeight: 54)
            .background(.white, in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).stroke(focused ? Tour.teal : Tour.line, lineWidth: 2) }
            .tourHalo(!focused && stage == .switching && !state.switched)
            .onAppear { fieldOpened = Date() }
    }

    private var switchKeyboard: some View {
        Group {
            heading("Try it here", "Switch to NextBubble",
                    state.switched ? "That’s it. Do the same in WhatsApp, Messages, Instagram, anywhere." :
                    focused ? "Hold the globe at the bottom left. Now pick NextBubble from the list." :
                    "Tap the field to open your keyboard. Let’s practise the switch once, right here.")
            practiceField
            if state.switched {
                status("You’re on NextBubble. That’s how you’ll switch in any app.", checked: true)
                action("Continue", verified: true) { go(.sample) }
            } else {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "globe").font(.title2).foregroundStyle(Tour.teal).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("The globe is your switch.").font(Tour.body(13, .bold))
                        Text("Tap it to jump to the next keyboard, or hold it to choose from the list.").font(Tour.body(13))
                    }
                }.lineSpacing(2).padding(16).tourCard()
                if focused {
                    status("Waiting for NextBubble with Full Access…", checked: false, waiting: true)
                    link("Need help? Check Full Access") { go(.access) }
                }
                Spacer(minLength: 0)
                link("Skip for now", finishKeyboardPractice)
            }
        }
    }

    private var sample: some View {
        Group {
            heading("Try it here · part 1 of 2", "Let NextBubble read what you copy",
                    "Copying is how you ask for help. Copy this message and watch what iOS does.")
            VStack(alignment: .leading, spacing: 12) {
                bubble(KeyboardPracticeSample.cinema.message, mine: false)
                if !state.pasted {
                    Button(action: copyPractice) {
                        Label(copied ? "Copy again" : "Copy message", systemImage: "doc.on.doc")
                            .font(Tour.body(14, .semibold)).foregroundStyle(copied ? Tour.deep : Color.white)
                            .padding(.horizontal, 17).frame(minHeight: 44)
                            .background(copied ? Tour.wash : Tour.teal, in: Capsule())
                            .contentShape(Rectangle())
                    }
                    .tourHalo(!copied, radius: 48)
                }
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading).tourCard()
            if state.pasted {
                status("Practice message read by NextBubble.", checked: true)
                action("Stop iOS asking every time") { go(.permission) }
            } else if copied {
                Text("Choose NextBubble with the globe, then tap Paste above the keys. If iOS asks, tap Allow Paste.")
                    .font(Tour.body(14, .semibold)).lineSpacing(2)
                practiceField.onAppear { focused = true }
                link("Paste didn’t work?") { go(.pasteHelp) }
            }
            Spacer(minLength: 0)
            if !state.pasted {
                note("This practice message works offline. Copying replaces your current clipboard.")
                link("Skip for now", finishKeyboardPractice)
            }
        }
    }

    private func copyPractice() {
        draft = ""
        SetupDetection.copySample()
        if copied { focused = true }
        copied = true
        refresh()
    }

    private var pasteHelp: some View {
        Group {
            heading("Paste help", "Try the practice paste again",
                    "If you tapped Don’t Allow Paste, you can change your choice in Settings.")
            VStack(alignment: .leading, spacing: 14) {
                instruction("1", "Open NextBubble in Settings and find Paste from Other Apps.")
                instruction("2", "Choose Ask to decide each time, or Allow to stop repeated prompts.")
                instruction("3", "Come back here, copy the practice message again and tap Paste on NextBubble.")
            }.padding(16).tourCard()
            Text("No Paste option? Check Keyboards → NextBubble → Allow Full Access. Then try the practice paste again.")
                .font(Tour.body(14)).foregroundStyle(Tour.muted).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if requestedSettings {
                action("Copy and try again", perform: retryPaste)
                link("Open Settings again", settings)
            } else {
                action("Open Settings", perform: settings)
                link("Copy and try again", retryPaste)
            }
            note("Copying replaces your clipboard. Only a successful practice paste completes this check.")
        }
    }

    private func retryPaste() {
        go(.sample)
        copyPractice()
    }

    private var permission: some View {
        Group {
            heading("Part 2 of 2", "Make it automatic",
                    "If iOS asks every time, choose Allow once in Settings. Follow the path, then come back.")
            VStack(alignment: .leading, spacing: 0) {
                Text("Settings › Apps › NextBubble › Paste from Other Apps")
                    .font(Tour.body(12, .semibold)).foregroundStyle(Tour.soft).padding(16)
                ForEach(["Ask", "Deny", "Allow"], id: \.self) { label in
                    Divider()
                    HStack {
                        Text(label).font(Tour.body(15, label == "Allow" ? .bold : .medium))
                        Spacer()
                        if label == "Allow" {
                            Image(systemName: state.allowed ? "checkmark" : "arrow.left")
                                .foregroundStyle(Tour.teal).accessibilityHidden(true)
                        }
                    }.padding(14).background(label == "Allow" ? Tour.wash : .white)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 22)).tourCard()
            status(state.allowed ? "You confirmed Allow in Settings." :
                    requestedSettings ? "Choose Allow, then come back…" : "iOS doesn’t tell us which option is selected.",
                   checked: state.allowed, waiting: requestedSettings)
            Spacer(minLength: 0)
            if state.allowed {
                action("Continue", verified: true, perform: finishKeyboardPractice)
            } else {
                Text(PastePermissionHelp.instructions).font(Tour.body(13)).lineSpacing(2).foregroundStyle(Tour.muted)
                if requestedSettings {
                    action("I chose Allow") {
                        SetupDetection.confirmAllow()
                        refresh()
                    }
                    link("Open Settings again", settings)
                } else {
                    action("Open Settings", perform: settings)
                }
                link("Skip for now", finishKeyboardPractice)
            }
        }
    }

    private func bubble(_ content: String, mine: Bool) -> some View {
        Text(content).font(Tour.body(15, .medium)).fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(mine ? Color.white : Tour.ink)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(mine ? Tour.teal : Tour.bubble, in: UnevenRoundedRectangle(
                topLeadingRadius: 16, bottomLeadingRadius: mine ? 16 : 5,
                bottomTrailingRadius: mine ? 5 : 16, topTrailingRadius: 16))
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            .accessibilityLabel((mine ? "You: " : "Them: ") + content)
    }

    private var share: some View {
        Group {
            if !shooting || state.shared {
                heading("Try it here", "Pin NextBubble to your share sheet",
                        state.shared ? "From now on: screenshot, tap the preview, Share, NextBubble." :
                        "When one message isn’t enough, you’ll share a screenshot. Let’s make NextBubble one tap away.")
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("A practice chat").font(Tour.body(12, .bold)).foregroundStyle(Tour.soft)
                ForEach(Array(ChatCapture.practiceMessages.enumerated()), id: \.offset) { index, text in
                    bubble(text, mine: index == 1)
                }
            }.padding(16).tourCard()
            if state.shared {
                status("4 messages read on your iPhone. You’ve practised sharing.", checked: true)
            } else if shooting {
                VStack(alignment: .leading, spacing: 12) {
                    instruction("1", "Take a screenshot now. On Face ID iPhones, press the side and volume up buttons together.")
                    instruction("2", "Tap the preview, then Share. Swipe the apps to More → Edit. Tap + beside NextBubble to add it to Favorites, then Done.")
                    instruction("3", "Choose NextBubble, then Finish practice. Return here for the check.")
                }
                status("Waiting for the practice chat…", checked: false, waiting: true)
            }
            HStack(alignment: .top) {
                Image(systemName: "lock").foregroundStyle(Tour.teal).accessibilityHidden(true)
                Text("No access to your Photos needed. You choose each screenshot, and the image never leaves your phone.")
                    .font(Tour.body(13)).foregroundStyle(Tour.muted).lineSpacing(2)
            }
            Spacer(minLength: 0)
            if state.shared {
                action("Continue", verified: true, perform: finishShare)
                note("Last step: how much help you want.")
            } else {
                if !shooting {
                    action("Take a practice screenshot") {
                        #if ONBOARDING_TESTS
                        _ = SetupDetection.advanceFixture(to: 6)
                        #endif
                        shooting = true
                        refresh()
                    }
                }
                link("Skip for now", finishShare)
            }
        }
    }

    private func instruction(_ number: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number).font(Tour.body(13, .bold)).foregroundStyle(Tour.deep).frame(width: 26, height: 26)
                .background(Tour.wash, in: Circle())
            Text(detail).font(Tour.body(14)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var mode: some View {
        Group {
            heading("Almost there", "When should I help?", "You can change this any time in Settings.")
            modeChoice(true, title: "When I copy", detail: "Copy a message and ideas just appear. Fastest, and it’s how the lessons worked.")
            modeChoice(false, title: "Only when I tap", detail: "Copy, then tap Paste in the keyboard. Nothing is read until you ask.")
            if automatic {
                Text("With live replies on, new copies and paused drafts in another language can go to OpenAI while the keyboard is open.")
                    .font(Tour.body(13)).lineSpacing(2).foregroundStyle(Tour.muted)
            }
            Spacer(minLength: 0)
            action("Continue") {
                do {
                    guard let owner = state.owner else { throw TranslateIssue("Unlock this iPhone to save your choice.") }
                    _ = try owner.updateSuggestions {
                        $0.setAutomaticReplies(automatic, pasteboardVersion: UIPasteboard.general.changeCount)
                    }
                    refresh()
                    if !state.signedIn { selectedMode(owner, automatic) }
                    go(state.live ? .done : .signIn)
                } catch {
                    refresh()
                    self.error = error.localizedDescription
                }
            }
        }
    }

    private func modeChoice(_ enabled: Bool, title: String, detail: String) -> some View {
        let active = enabled == automatic
        return Button {
            automatic = enabled
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: active ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(active ? Tour.teal : Tour.soft).font(.title3).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 7) {
                    if enabled {
                        Text("RECOMMENDED").tracking(0.6).font(Tour.body(11, .bold)).foregroundStyle(Tour.teal)
                    }
                    Text(title).font(Tour.body(16, .bold))
                    Text(detail).font(Tour.body(13.5)).foregroundStyle(Tour.muted).lineSpacing(2)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(18).multilineTextAlignment(.leading)
            .background(active ? Tour.wash : .white, in: RoundedRectangle(cornerRadius: 22))
            .overlay { RoundedRectangle(cornerRadius: 22).stroke(active ? Tour.teal : Tour.line, lineWidth: 2) }
        }.accessibilityAddTraits(active ? .isSelected : [])
    }

    private var allowance: String {
        let value = Bundle.main.object(forInfoDictionaryKey: "NBDailyAllowance") as? String
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !value.hasPrefix("$(") else { return "[DAILY ALLOWANCE]" }
        return value
    }

    private var signIn: some View {
        Group {
            #if NEXTBUBBLE_HOSTED
            heading("Last thing", "Turn on live replies", state.signedIn ?
                    "You’re signed in. Allow live replies to let NextBubble help you write." :
                    "Sign in so NextBubble can write fresh replies. No email, no password, no API key.")
            #else
            heading("Last thing", "Turn on live replies", "Add your OpenAI API key to use fresh replies in this development build.")
            #endif
            VStack(alignment: .leading, spacing: 16) {
                #if NEXTBUBBLE_HOSTED
                bullet("With your permission, our service sends text to OpenAI. Automatic mode can include new copies and paused drafts in another language.")
                #else
                bullet("This build sends your requests directly to OpenAI.")
                #endif
                bullet("Saved chats and your wording live on this iPhone. A request can include the context you choose and relevant examples of how you write.")
                #if NEXTBUBBLE_HOSTED
                bullet("Free every day: \(allowance). Delete your account any time.", color: Tour.gold)
                #endif
            }.padding(18).tourCard()
            Spacer(minLength: 0)
            NavigationLink(value: CompanionRoute.connection) {
                #if NEXTBUBBLE_HOSTED
                if state.signedIn {
                    Text("Allow live replies")
                } else {
                    Label("Sign in with Apple", systemImage: "apple.logo")
                }
                #else
                Text("Add API key")
                #endif
            }.buttonStyle(TourPill()).tourHalo(true, radius: 48)
            link("Not now, keep practising offline") { go(.done) }
        }
    }

    private func bullet(_ text: String, color: Color = Tour.teal) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(Tour.body(13.5)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var done: some View {
        Group {
            VStack(spacing: 10) {
                Image(systemName: "sparkles").font(.largeTitle).foregroundStyle(Tour.gold)
                    .accessibilityHidden(true)
                (Text("You’re ").font(Tour.serif(34)) +
                 Text(state.firstUnfinished == .done ? "ready." : "almost there.")
                    .font(Tour.serif(34, italic: true)).foregroundColor(Tour.teal))
                    .accessibilityAddTraits(.isHeader).accessibilityFocused($titleFocus)
                Text(state.firstUnfinished == .done
                     ? (state.automatic == true ? "Open any chat, switch to NextBubble and copy a message. That’s all it takes."
                        : "Copy a message, switch to NextBubble and tap Paste.")
                     : "Gold marks what’s left. You can finish setup from Home whenever you’re ready.")
                    .font(Tour.body(14.5)).foregroundStyle(Tour.muted).lineSpacing(3)
            }.multilineTextAlignment(.center).frame(maxWidth: .infinity)
            VStack(spacing: 0) {
                row("Keyboard added", state.added, .add)
                row("Full Access checked", state.access, .access)
                row("Switching practised", state.switched, .switching)
                row("Paste allowed", state.allowed, state.pasted ? .permission : .sample)
                row("Share sheet practised", state.shared, .share)
                row(state.pendingDeletion ? "Review account deletion" :
                    state.live ? "Live replies on" : "Offline practice (connect later)", state.live, .signIn)
            }.padding(.horizontal, 16).padding(.vertical, 6).tourCard()
            Spacer(minLength: 0)
            link("Replay the tour", replay)
            action("Start chatting", verified: true, perform: onFinish)
        }
    }

    private func row(_ title: String, _ checked: Bool, _ target: SetupStage) -> some View {
        VStack(spacing: 0) {
            Button {
                openCheck(target)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: checked ? "checkmark.circle.fill" : "clock.fill")
                        .foregroundStyle(checked ? Tour.teal : Tour.gold).accessibilityHidden(true)
                    Text(title).font(Tour.body(14, .semibold)).multilineTextAlignment(.leading)
                    Spacer()
                    if !checked { Image(systemName: "chevron.right").font(.caption).foregroundStyle(Tour.soft).accessibilityHidden(true) }
                }
                .frame(minHeight: 46).contentShape(Rectangle())
            }
            .buttonStyle(TourReadableButton())
            .disabled(checked)
            .accessibilityValue(checked ? "Checked" : "Pending")
            if target != .signIn { Divider() }
        }
    }
}
