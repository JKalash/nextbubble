import SwiftUI

@MainActor
struct SetupFlow: View {
    @Environment(PracticeCarry.self) private var carry
    @State private var learn = false
    let onFinish: () -> Void
    let replay: () -> Void
    let selectedMode: (SetupChoice) -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @AccessibilityFocusState private var titleFocus: Bool
    @State private var stage: SetupStage
    @State private var visited: [SetupStage] = []
    @State private var state: SetupDetection
    @State private var helpMode: SetupMode
    @State private var permissionID = UUID()
    @State private var requestedSettings = false
    @State private var fieldOpened: Date?
    @State private var copied = false
    @State private var shooting = false
    @State private var draft = ""
    @State private var error: String?
    @State private var otherPasteRead: Bool?
    @State private var retryingPaste = false

    // Keep the text field (and its input session) mounted between the two tasks.
    private var pageID: SetupStage { stage == .sample ? .switching : stage }

    init(onFinish: @escaping () -> Void, replay: @escaping () -> Void,
         selectedMode: @escaping (SetupChoice) -> Void) {
        self.selectedMode = selectedMode
        self.onFinish = onFinish
        self.replay = replay
        let now = SetupDetection.current()
        _state = State(initialValue: now)
        _stage = State(initialValue: now.firstUnfinished)
        _helpMode = State(initialValue: SetupMode(now))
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
                if stage == .share {
                    Text("Optional practice").font(Tour.body(13, .bold)).foregroundStyle(Tour.soft)
                    Spacer()
                } else {
                    TourProgress(count: 4, step: stage.number, fraction: stage == .mode ? 0.5 : 1)
                    Text("\(stage.number) of 4").font(Tour.body(12.5, .bold)).foregroundStyle(Tour.soft)
                }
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
                    .id(pageID).transition(transition)
                }
                .scrollDismissesKeyboard(.interactively)
                .id(pageID)
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 570).frame(maxWidth: .infinity)
        .onboardingSurface()
        .onAppear {
            UsageAnalytics.shared.record(.setupStarted)
            refresh()
        }
        .onChange(of: scenePhase) { _, value in
            if value == .background && stage == .permission && otherPasteRead == false {
                otherPasteRead = nil
            } else if value == .background && stage == .switching {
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
            switch stage {
            case .add, .switching: UsageAnalytics.shared.record(.keyboardStep)
            case .sample, .pasteHelp, .permission: UsageAnalytics.shared.record(.pasteStep)
            case .mode: UsageAnalytics.shared.record(.modeStep)
            case .signIn: UsageAnalytics.shared.record(.accountStep)
            case .done:
                if SetupDetection.complete { UsageAnalytics.shared.record(.setupCompleted) }
            case .share: break
            }
            if !focused { titleFocus = true }
        }
        .task(id: copied) {
            guard stage == .sample, copied, !state.pasted, !focused else { return }
            // On a retry the field may still be mounting during the slide.
            await Task.yield()
            guard !Task.isCancelled, stage == .sample, copied, !state.pasted else { return }
            focused = true
        }
    }

    @ViewBuilder private var page: some View {
        switch stage {
        case .add: addKeyboard
        case .switching, .sample:
            practice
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
        if let owner = carry.owner, owner != next.owner { carry.clear() }
        if state.pendingDeletion && !next.pendingDeletion && stage == .signIn && next.automatic == nil {
            go(.mode)
        }
        if state.owner != next.owner || state.canOfferAll != next.canOfferAll {
            draft = ""
            helpMode = SetupMode(next)
            permissionID = UUID()
        }
        if next != state {
            withAnimation(.easeInOut(duration: 0.2)) { state = next }
        }
        if stage == .pasteHelp && next.pasted { go(.sample) }
        if stage == .permission && !next.switched { go(next.firstUnfinished) }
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
        let keepKeyboard = stage == .switching && target == .sample
        if !keepKeyboard { focused = false }
        draft = ""
        fieldOpened = nil
        shooting = false
        copied = false
        requestedSettings = false
        error = nil
        otherPasteRead = nil
        retryingPaste = false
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
        case .switching: show(.add)
        case .sample: show(.switching)
        case .pasteHelp, .permission: show(.sample)
        case .share: show(.mode)
        case .mode: show(state.crossAppPaste || state.pasted ? .permission : .sample)
        case .signIn: show(state.pendingDeletion ? .permission : .mode)
        case .done: show(.mode)
        }
    }

    private func finishKeyboardPractice() {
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
            Text(title).font(Tour.heading(30)).tracking(-0.6).fixedSize(horizontal: false, vertical: true)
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
                    "Turn on both switches in one visit to Settings. Then come back here to try the keyboard.")
            VStack(alignment: .leading, spacing: 14) {
                instruction("1", "In NextBubble’s settings, tap Keyboards.")
                instruction("2", "Turn on NextBubble.")
                instruction("3", "Turn on Allow Full Access and confirm Allow.")
            }.padding(16).tourCard()
            VStack(alignment: .leading, spacing: 8) {
                Text("Why Full Access?").font(Tour.body(14, .bold)).foregroundStyle(Tour.deep)
                Text("It lets the keyboard read copies and reach the AI. You can still type without it.")
                Text("With live replies on, copied or shared text, chosen context and relevant examples can go to the AI. Automatic mode can also translate paused drafts. Screenshot images stay on your phone.")
                    .foregroundStyle(Tour.muted)
            }.font(Tour.body(13)).lineSpacing(2).padding(16).tourCard()
            Spacer(minLength: 0)
            if state.access {
                status("Full Access checked", checked: true)
                action("Continue", verified: true) { go(.switching) }
            } else if requestedSettings {
                status("We’ll confirm Full Access when you open the keyboard.", checked: false)
                action("Try the keyboard") { go(.switching) }
                link("Open Settings again", settings)
            } else {
                status(state.added ? "Keyboard added. We’ll check Full Access next." : "Keyboard not confirmed yet", checked: state.added)
                action("Open Settings", perform: settings)
                link("Already set up? Try the keyboard") { go(.switching) }
            }
            if !state.access {
                note("Missing Keyboards? Go to Settings → General → Keyboard → Keyboards → Add New Keyboard, then choose NextBubble.")
                link("Skip for now", finishKeyboardPractice)
            }
        }
    }

    private var practiceField: some View {
        TextField("", text: $draft, prompt: Text("Tap here to type").foregroundColor(Tour.soft))
            .background(SetupKeyboardAccess())
            .accessibilityLabel("Practice typing")
            .font(Tour.body(15)).focused($focused)
            .padding(.horizontal, 16).frame(minHeight: 54)
            .background(Quiet.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).stroke(focused ? Tour.teal : Tour.line, lineWidth: 2) }
            .tourHalo(!focused && stage == .switching && !state.switched)
            .onAppear { fieldOpened = Date() }
    }

    private var practice: some View {
        Group {
            if stage == .switching {
                heading("Try it here", "Switch to NextBubble",
                        state.switched ? "You can switch the same way in any chat." :
                        focused ? "Hold the globe at the bottom left, then choose NextBubble." :
                        "Tap the field. Hold the globe on your keyboard and choose NextBubble.")
            } else {
                heading("Copies from other apps", "Paste a practice message",
                        state.pasted ? "The keyboard read the sample offline." :
                        copied ? "Tap Paste above the keys on NextBubble. If iOS asks, choose Allow Paste." :
                        "In Notes, type popcorn and copy that word. Come back here and tap Check paste. Choose Allow Paste if asked.")
            }
            if stage == .switching, let line = carry.sample {
                bubble(line, mine: false)
                note("Try a reply from your practice chat. Nothing here is sent to that person.")
            }
            practiceField
            if stage == .switching {
                if state.switched {
                    status("NextBubble is open with Full Access.", checked: true)
                    action("Continue", verified: true) { go(.sample) }
                } else {
                    if focused {
                        status("Waiting for NextBubble with Full Access…", checked: false, waiting: true)
                        note("Still seeing Apple’s keys? Tap the globe once to switch, or hold it and choose NextBubble again.")
                        link("Need help? Check Full Access") { go(.add) }
                    } else {
                        note("Want Apple’s emoji keyboard? Hold the globe and choose Emoji.")
                    }
                    link("Skip for now", finishKeyboardPractice)
                }
            } else if state.pasted {
                status("Practice message read by NextBubble.", checked: true)
                action("Try a copy from another app") { go(.permission) }
            } else {
                if !copied {
                    action("Check paste") {
                        go(.permission)
                        checkPaste()
                    }
                    note("This checks once for “popcorn” and doesn’t store or send the text.")
                    Text("Optional · Try the keyboard’s Paste button first")
                        .font(Tour.body(13, .semibold)).foregroundStyle(Tour.muted)
                    bubble(KeyboardPracticeSample.cinema.message, mine: false)
                    link("Copy message", copyPractice)
                    note("This replaces your clipboard with the sample above.")
                } else {
                    if !focused {
                        action("Show keyboard") { focused = true }
                    }
                    link("Paste didn’t work?") { go(.pasteHelp) }
                    link("Copy again", copyPractice)
                }
                link("Skip for now", finishKeyboardPractice)
            }
            Spacer(minLength: 0)
        }
    }

    private func copyPractice() {
        draft = ""
        SetupDetection.copySample()
        copied = true
        refresh()
        if !focused && !state.pasted { focused = true }
    }

    private var pasteHelp: some View {
        Group {
            heading("Paste help", "Try the practice paste again",
                    "Copying alone won’t finish this check. Use Paste on the NextBubble keyboard.")
            VStack(alignment: .leading, spacing: 14) {
                instruction("1", "Check Keyboards → NextBubble → Allow Full Access in Settings.")
                instruction("2", "If Paste from Other Apps is visible and set to Deny, change it to Ask or Allow.")
                instruction("3", "Come back here, copy the practice message again and tap Paste on NextBubble.")
            }.padding(16).tourCard()
            Text("No Paste from Other Apps setting yet? That’s normal. The next step uses a copy from another app.")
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

    private func checkPaste() {
        finishPasteCheck(SetupDetection.checkOtherAppPaste())
    }

    private func finishPasteCheck(_ success: Bool) {
        otherPasteRead = success
        if success {
            retryingPaste = false
            requestedSettings = false
        }
        refresh()
    }

    private var permission: some View {
        Group {
            heading("Copies from other apps", "Allow paste from other apps",
                    "Choose whether iOS should ask every time you copy a message.")
            if state.allowed {
                status("You confirmed Allow in Settings.", checked: true)
                action("Continue", verified: true, perform: finishKeyboardPractice)
            } else {
                if !state.crossAppPaste || retryingPaste {
                    VStack(alignment: .leading, spacing: 14) {
                        instruction("1", "Switch to Notes. In a new note, type popcorn and copy that word.")
                        instruction("2", "Return here and tap Check paste. If iOS asks, choose Allow Paste.")
                    }.padding(16).tourCard()
                    note("Check paste reads your clipboard once to look for “popcorn”. This check doesn’t save or send the text.")
                    if otherPasteRead == false {
                        status("Couldn’t read “popcorn”. Copy just that word, or tap Paste below to try once.", checked: false)
                        PasteButton(payloadType: String.self) { items in
                            guard stage == .permission else { return }
                            finishPasteCheck(items.count == 1 && SetupDetection.recordPracticeWord(items[0]))
                        }
                        .controlSize(.large)
                        .accessibilityIdentifier("setup.pasteOnce")
                        .frame(maxWidth: .infinity)
                    } else {
                        action("Check paste", perform: checkPaste)
                    }
                    if requestedSettings {
                        link("I can’t find Paste from Other Apps") {
                            requestedSettings = false
                            otherPasteRead = nil
                        }
                    } else { link("Open Settings", settings) }
                } else {
                    status("Read “popcorn”. This confirms one paste only.", checked: true)
                    VStack(alignment: .leading, spacing: 14) {
                        instruction("1", "In NextBubble’s settings, tap Paste from Other Apps.")
                        instruction("2", "Choose Allow to stop repeated prompts. Then come back and confirm your choice.")
                    }.padding(16).tourCard()
                    note("iOS doesn’t tell us which option is selected. You can keep Ask and skip this step.")
                    if requestedSettings {
                        action("I chose Allow") {
                            SetupDetection.confirmAllow()
                            refresh()
                        }
                        link("Open Settings again", settings)
                        link("I can’t find Paste from Other Apps") {
                            requestedSettings = false
                            retryingPaste = true
                            otherPasteRead = nil
                        }
                    } else {
                        action("Open Settings", perform: settings)
                    }
                }
                link("Skip for now", finishKeyboardPractice)
            }
            Spacer(minLength: 0)
        }
    }

    private func bubble(_ content: String, mine: Bool) -> some View {
        Text(content).font(Tour.body(15, .medium)).fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(mine ? Quiet.paper : Tour.ink)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(mine ? Tour.teal : Tour.bubble, in: UnevenRoundedRectangle(
                topLeadingRadius: 16, bottomLeadingRadius: mine ? 16 : 5,
                bottomTrailingRadius: mine ? 5 : 16, topTrailingRadius: 16))
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            .accessibilityLabel((mine ? "You: " : "Them: ") + content)
    }

    private func beginShare() {
        go(.share)
        #if ONBOARDING_TESTS
        _ = SetupDetection.advanceFixture(to: 6)
        #endif
        shooting = true
        refresh()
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
                action("Continue", verified: true, perform: back)
            } else {
                if !shooting {
                    action("Take a practice screenshot", perform: beginShare)
                }
                link("Back to setup", back)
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
            heading("Almost there", "When should I help?", "You can change this later under What it does.")
            if state.canOfferAll {
                modeChoice(.full, title: "Automatic help & learning", detail: "Get ideas when you copy, highlight or share. Learn from your typing and edits.")
            }
            modeChoice(.copies, title: "When I copy", detail: "Get ideas for copies and translations for paused drafts.")
            modeChoice(.manual, title: "Only when I tap", detail: "Copy, then tap Paste in the keyboard. Nothing is read until you ask.")
            if helpMode == .full && state.canOfferAll {
                #if NEXTBUBBLE_HOSTED
                if !state.signedIn {
                    note("After sign-in you can allow all or choose individually. Nothing is shared by choosing this option.")
                } else { permissionChoice }
                #else
                permissionChoice
                #endif
            } else if helpMode.automatic {
                Text("With live replies on, new copies and paused drafts in another language can go to OpenAI while the keyboard is open.")
                    .font(Tour.body(13)).lineSpacing(2).foregroundStyle(Tour.muted)
            }
            Spacer(minLength: 0)
            if !state.shared {
                link("Take a practice screenshot", beginShare)
            }
            if helpMode != .full || needsLogin {
                action("Continue") { saveMode() }
            }
        }
    }

    private var needsLogin: Bool {
        #if NEXTBUBBLE_HOSTED
        !state.signedIn
        #else
        false
        #endif
    }

    private var permissionChoice: some View {
        SetupPermissionChoice { saveMode($0) }
            .id(permissionID).padding(16).tourCard()
    }

    private func saveMode(_ permissions: SetupPermissions? = nil) {
        do {
            guard let owner = state.owner else { throw TranslateIssue("Unlock this iPhone to save your choice.") }
            if helpMode == .full && state.canOfferAll {
                if needsLogin {
                    try owner.withCurrent { selectedMode(SetupChoice(owner: owner, mode: .full)) }
                } else {
                    guard let permissions else { return }
                    try permissions.apply(to: owner)
                    permissions.finishDiagnostics()
                    carry.applied(permissions)
                }
            } else {
                _ = try owner.updateSuggestions {
                    $0.setAutomaticReplies(helpMode.automatic, pasteboardVersion: UIPasteboard.general.changeCount)
                }
                if needsLogin { selectedMode(SetupChoice(owner: owner, mode: helpMode)) }
            }
            refresh()
            go(state.live ? .done : .signIn)
        } catch {
            refresh()
            self.error = error.localizedDescription
        }
    }

    private func modeChoice(_ choice: SetupMode, title: String, detail: String) -> some View {
        let active = choice == helpMode
        return Button {
            helpMode = choice
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: active ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(active ? Tour.teal : Tour.soft).font(.title3).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 7) {
                    if choice == .full {
                        Text("RECOMMENDED").tracking(0.6).font(Tour.body(11, .bold)).foregroundStyle(Tour.teal)
                    }
                    Text(title).font(Tour.body(16, .bold))
                    Text(detail).font(Tour.body(13.5)).foregroundStyle(Tour.muted).lineSpacing(2)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(18).multilineTextAlignment(.leading)
            .background(active ? Tour.wash : Quiet.card, in: RoundedRectangle(cornerRadius: 22))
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
                    "Sign in for daily AI help with NextBubble.")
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
                #if NEXTBUBBLE_REVENUECAT
                bullet("Sign in to check your plan.", color: Tour.gold)
                #elseif NEXTBUBBLE_HOSTED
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
                (Text("You’re ").font(Tour.heading(34)) +
                 Text(state.firstUnfinished == .done ? "ready." : "almost there.")
                    .font(Tour.meaning(34)).foregroundColor(Tour.teal))
                    .accessibilityAddTraits(.isHeader).accessibilityFocused($titleFocus)
                Text(state.firstUnfinished == .done
                     ? (state.automatic == true ? "Open any chat, switch to NextBubble and copy a message. That’s all it takes."
                        : "Copy a message, switch to NextBubble and tap Paste.")
                     : "Gold marks what’s left. You can finish setup from Home whenever you’re ready.")
                    .font(Tour.body(14.5)).foregroundStyle(Tour.muted).lineSpacing(3)
            }.multilineTextAlignment(.center).frame(maxWidth: .infinity)
            VStack(spacing: 0) {
                row("Keyboard added", state.added, .add)
                row("Full Access checked", state.access, .add)
                row("Switching practised", state.switched, .switching)
                row("Paste allowed", state.allowed, .permission)
                row(state.pendingDeletion ? "Review account deletion" :
                    state.live ? "Live replies on" : "Offline practice (connect later)", state.live, .signIn)
            }.padding(.horizontal, 16).padding(.vertical, 6).tourCard()
            voiceChoice
            Spacer(minLength: 0)
            link(state.shared ? "Review screenshot sharing" : "Practise screenshot sharing (optional)") { go(.share) }
            link("Replay the tour", replay)
            action("Start chatting", verified: true, perform: onFinish)
        }
    }

    @ViewBuilder private var voiceChoice: some View {
        if let owner = state.owner, !state.pendingDeletion {
            #if NEXTBUBBLE_HOSTED
            if carry.guest && carry.owner == owner && owner.hasLogin {
                PracticeTransfer(owner: owner) { error = $0 }
            } else if !carry.offered { learningChoice(owner) }
            #else
            if !carry.offered { learningChoice(owner) }
            #endif
        }
    }

    private func learningChoice(_ owner: Vault.CaptureContext) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Learn from my edits", isOn: Binding(get: { learn }, set: { value in
                do { learn = try EditMemory.update(owner: owner) { $0.setEnabled(value) }.enabled }
                catch { self.error = error.localizedDescription }
            })).font(Tour.body(16, .bold))
            note("Keep up to 40 suggestions and your edits on this iPhone for up to 90 days, even if unsent. Style hints from these edits can go to OpenAI for replies and Rewrite. Pause in What it does or delete in What it knows.")
        }.padding(16).tourCard().task(id: owner) {
            learn = (try? owner.withCurrent { try EditMemory.load().enabled }) ?? false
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

#if NEXTBUBBLE_HOSTED
@MainActor
private struct PracticeTransfer: View {
    @Environment(PracticeCarry.self) private var carry
    let owner: Vault.CaptureContext
    let report: (String?) -> Void
    @State private var loaded = false
    @State private var permission: UUID?

    var body: some View {
        VStack(spacing: 10) {
            Text("Bring this practice with you?").font(Tour.body(17, .bold))
            if loaded {
                Text("Copy just this chat’s patterns, choices and edits to your signed-in profile on this iPhone. Your signed-out profile stays separate.")
                if permission == nil {
                    Text("This also turns on learning from future edits. Up to 40 edits stay here for up to 90 days, even if unsent. Style hints can go to OpenAI.")
                }
                Button(permission == nil ? "Turn on learning and copy" : "Keep my voice", action: copy)
                    .buttonStyle(TourPill(teal: true)).accessibilityIdentifier("setup.practice.copy")
            } else {
                Button("Check learning settings", action: load)
            }
            Button("Leave practice separate") {
                carry.leaveSeparate()
                report(nil)
            }.font(Tour.body(14, .semibold)).frame(minHeight: 44)
        }
        .font(Tour.body(14)).multilineTextAlignment(.center)
        .padding(16).tourCard().task(id: owner) { load() }
    }

    private func load() {
        do {
            permission = try owner.withCurrent { try EditMemory.load().permission }
            loaded = true
            report(nil)
        } catch { report(error.localizedDescription) }
    }

    private func copy() {
        guard loaded, carry.guest, carry.owner == owner else { return }
        do {
            // A stale button cannot restart paused learning or restore forgotten data.
            var copied = false
            try EditMemory.update(owner: owner, permission: permission) { value in
                copied = value.permission == permission
                guard copied else { return }
                if !value.enabled { value.setEnabled(true) }
                value.learnPractice(carry.samples, edits: carry.edits, feedback: carry.feedback)
            }
            guard copied else {
                carry.leaveSeparate()
                report("Learning settings changed. Your practice stayed separate.")
                return
            }
            carry.leaveSeparate()
            report(nil)
        } catch { report(error.localizedDescription) }
    }
}
#endif
