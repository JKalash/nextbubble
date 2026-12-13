import SwiftUI

/// The tour deliberately has no text input proxy, pasteboard, photo or network access.
/// Replaying replaces the entire attempt, including its delayed transitions.
struct TourLesson: View {
    let number: Int
    let close: () -> Void
    let next: () -> Void
    var standalone = false
    @State private var attempt = 0

    var body: some View {
        LessonScene(number: number, close: close, replay: { attempt += 1 }, next: next, standalone: standalone)
            .id(attempt)
    }
}

private struct LessonScene: View {
    typealias Phase = LessonContent.Phase
    let number: Int
    let lesson: LessonContent
    let standalone: Bool
    let close: () -> Void
    let replay: () -> Void
    let next: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var phase: Phase
    @State private var shown: Int
    @State private var typing = false
    @State private var index = 0
    @State private var seen: Set<Int> = [0]
    @State private var guess: Int?
    @State private var draft = ""
    @State private var fixed = false
    @State private var wrongLine: Int?
    @State private var misses = 0
    @State private var consulted = false
    @State private var flash = false

    init(number: Int, close: @escaping () -> Void, replay: @escaping () -> Void, next: @escaping () -> Void, standalone: Bool) {
        self.standalone = standalone
        self.number = number
        self.close = close
        self.replay = replay
        self.next = next
        let lesson = LessonContent.tour[number - 1]
        self.lesson = lesson
        _phase = State(initialValue: number == 3 ? .choose : .arrive)
        _shown = State(initialValue: number == 3 ? lesson.messages.count : (number == 5 ? 1 : 0))
    }

    private var idea: LessonContent.Idea { lesson.ideas[index] }
    private var ready: Bool { phase == .inserted || phase == .used }
    private var canPick: Bool {
        (number != 1 || seen.count == lesson.ideas.count) && (number != 5 || consulted)
    }
    private var step: LessonContent.Step {
        if let updated = lesson.afterAction,
           (phase == .browse && canPick) || (phase == .stuck && guess == lesson.answer) {
            return updated
        }
        // Every reachable phase belongs to the current lesson.
        return lesson.steps[phase] ?? .init(0, lesson.title)
    }
    private var drop: AnyTransition {
        reduced ? .opacity : .offset(y: -14).combined(with: .scale(scale: 0.96)).combined(with: .opacity)
    }
    private var sheetMotion: AnyTransition {
        reduced ? .opacity : .move(edge: .bottom)
    }

    private func move(_ target: Phase) {
        let duration = target.hasSheet ? 0.5 : 0.25
        withAnimation(.easeOut(duration: reduced ? 0.16 : duration)) { phase = target }
    }

    /// Scoped to the visible phase. Leaving the tour cancels the animation sequence.
    private func animatePhase() async {
        do {
            switch phase {
            case .arrive:
                let tick = number == 2 || number == 5 ? 700 : 650
                while shown < lesson.messages.count {
                    if !lesson.messages[shown].mine {
                        withAnimation(.easeIn(duration: 0.14)) { typing = true }
                        try await Task.sleep(for: .milliseconds(tick))
                    }
                    withAnimation(reduced ? .easeIn(duration: 0.16) : .spring(duration: 0.55, bounce: 0.23)) {
                        typing = false
                        shown += 1
                    }
                    try await Task.sleep(for: .milliseconds(tick))
                }
                move(number == 2 ? .quiz : (number == 5 ? .ask : .copy))
            case .typing:
                if reduced || voiceOver {
                    draft = idea.meaning
                    try await Task.sleep(for: .milliseconds(700))
                } else {
                    for letter in idea.meaning {
                        try await Task.sleep(for: .milliseconds(45))
                        draft.append(letter)
                    }
                }
                move(.thinking)
            case .thinking:
                try await Task.sleep(for: .milliseconds(number <= 2 ? 1600 : 1400))
                move(number == 3 ? .preview : .browse)
            case .guessed:
                try await Task.sleep(for: .milliseconds(1800))
                move(.thinking)
            case .shot:
                if !reduced {
                    flash = true
                    // Let the white frame render before the fade begins.
                    do { try await Task.sleep(for: .milliseconds(50)) }
                    catch { flash = false; return }
                    withAnimation(.easeOut(duration: 0.4)) { flash = false }
                }
            default: break
            }
        } catch { return }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { area in
                ZStack(alignment: .bottom) {
                    stage(height: area.size.height)
                        .allowsHitTesting(!phase.hasSheet)
                        .accessibilityHidden(phase.hasSheet)
                    if phase.hasSheet {
                        sheet
                            .id(phase)
                            .transition(sheetMotion)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .foregroundStyle(Tour.ink)
        .background(Tour.ground.ignoresSafeArea())
        .buttonStyle(.plain)
        .overlay { Color.white.opacity(flash ? 1 : 0).ignoresSafeArea().allowsHitTesting(false) }
        .task(id: phase) { await animatePhase() }
        .task(id: guess) {
            guard number == 4, phase == .ask, guess != nil else { return }
            do { try await Task.sleep(for: .milliseconds(900)) } catch { return }
            move(.stuck)
        }
        .onChange(of: step.headline) { _, _ in
            if voiceOver && !phase.hasSheet {
                UIAccessibility.post(notification: .announcement, argument: step.headline + " " + step.detail)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Tour.soft).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Close lesson")
            .accessibilityIdentifier("tour.close")
            TourProgress(count: 5, step: number, fraction: CGFloat(step.percent) / 100)
            let sparks = (number - (phase == .won ? 0 : 1)) * 10
            HStack(spacing: 4) {
                Image(systemName: "sparkle").foregroundStyle(Tour.gold)
                Text("\(sparks)").font(Tour.body(13, .bold)).foregroundStyle(Tour.ochre)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(sparks) sparks")
        }
        .padding(.leading, 9).padding(.trailing, 20)
    }

    // Constrain the transcript, never the controls. At accessibility sizes the
    // whole lesson scrolls, preserving the text of every choice and translation.
    @State private var topHeight: CGFloat = 56
    @State private var bottomHeight: CGFloat = 390

    private func stage(height: CGFloat) -> some View {
        let picking = phase == .choose || phase == .ask
        let keyHeight: CGFloat = height < 590 || textSize.isAccessibilitySize ? 24 : (picking ? 28 : 38)
        return ScrollView {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    eyebrow("Moment \(number) of 5", color: Tour.teal)
                    Text(lesson.title).font(Tour.serif(25)).tracking(-0.4)
                        .accessibilityAddTraits(.isHeader)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22).padding(.bottom, 12)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topHeight = $0 }

                chat
                    .frame(height: max(textSize.isAccessibilitySize ? 320 : 190, height - topHeight - bottomHeight))
                    .padding(.horizontal, 16)

                VStack(spacing: 0) {
                    coach.padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 8)
                    composer.padding(.horizontal, 12).padding(.bottom, 8)
                    VStack(spacing: 7) {
                        strip
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 6).padding(.vertical, 6)
                            .frame(minHeight: number == 2 || number == 3 ? 74 : 66)
                            .background(Tour.ground, in: RoundedRectangle(cornerRadius: 14))
                        DrawnKeys(height: keyHeight, letter: phase == .typing ? draft.last : nil)
                    }
                    .padding(.horizontal, 6).padding(.vertical, 8)
                    .background(Tour.keyboard.ignoresSafeArea(edges: .bottom))
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomHeight = $0 }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func eyebrow(_ title: String, color: Color) -> some View {
        Text(title.uppercased()).font(Tour.body(11, .bold)).tracking(1).foregroundStyle(color)
    }

    private var chat: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 9) {
                        Text(lesson.name.prefix(2).uppercased())
                            .font(Tour.body(12, .bold)).foregroundStyle(Tour.color(lesson.initialsInk))
                            .frame(minWidth: 30, minHeight: 30)
                            .background(Tour.color(lesson.avatar), in: Circle()).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(lesson.name).font(Tour.body(14, .bold))
                            Text(lesson.context).font(Tour.body(11)).foregroundStyle(Tour.soft)
                        }
                    }
                    Rectangle().fill(Tour.line).frame(height: 1).padding(.vertical, 2)
                    ForEach(0..<shown, id: \.self) { i in
                        message(i).transition(drop)
                        if number == 5 && i == 0 {
                            Text("2 days later").font(Tour.body(11)).foregroundStyle(Tour.soft)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    if typing {
                        TourDots(color: Tour.soft)
                            .padding(12).background(Tour.bubble, in: Capsule())
                            .accessibilityLabel("\(lesson.name) is typing")
                    }
                    if phase == .menu { copyMenu.transition(drop) }
                    if number == 3 || (number == 2 && [.browse, .inserted, .won].contains(phase)) {
                        Label(lesson.meaning, systemImage: "eye")
                            .font(Tour.serif(14, italic: true)).foregroundStyle(Tour.peach)
                            .accessibilityLabel("Meaning. \(lesson.meaning)")
                            .transition(drop)
                    }
                    if phase == .won { bubble(draft, mine: true).transition(drop) }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 5)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: shown) { _, _ in reader.scrollTo("end", anchor: .bottom) }
            .onChange(of: typing) { _, _ in reader.scrollTo("end", anchor: .bottom) }
            .onChange(of: phase) { _, _ in reader.scrollTo("end", anchor: .bottom) }
            .onChange(of: bottomHeight) { _, _ in reader.scrollTo("end", anchor: .bottom) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .tourCard(24)
        .overlay(alignment: .bottomLeading) {
            if phase == .shot {
                Button { move(.share) } label: { thumbnail.tourHalo(true) }
                    .accessibilityLabel("Screenshot preview")
                    .accessibilityIdentifier("tour.thumbnail")
                    .padding(12)
                    .transition(reduced ? .opacity : .scale(scale: 1.8, anchor: .bottomLeading))
            }
        }
    }

    @ViewBuilder private func message(_ i: Int) -> some View {
        let line = lesson.messages[i]
        if i == lesson.messages.count - 1 && phase == .copy {
            Button { move(number == 4 ? .ask : .menu) } label: {
                bubbleText(line.text, mine: false)
                    .overlay { RoundedRectangle(cornerRadius: 18).stroke(Tour.teal, lineWidth: 2) }
                    .tourHalo(true)
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(line.text)
            .accessibilityHint(number == 4 ? "Copy Sam’s reply" : "Show Copy")
            .accessibilityIdentifier("tour.bubble")
            .padding(.trailing, 22)
        } else {
            bubble(line.text, mine: line.mine)
        }
    }

    private func bubbleText(_ text: String, mine: Bool) -> some View {
        Text(text).font(Tour.body(14.5, mine ? .medium : .regular))
            .foregroundStyle(mine ? .white : Tour.ink)
            .multilineTextAlignment(.leading).lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 13).padding(.vertical, 8)
            .background(mine ? Tour.teal : Tour.bubble,
                        in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: mine ? 18 : 6,
                                                   bottomTrailingRadius: mine ? 6 : 18, topTrailingRadius: 18))
    }

    private func bubble(_ text: String, mine: Bool) -> some View {
        bubbleText(text, mine: mine)
            .padding(mine ? .leading : .trailing, 22)
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            .accessibilityLabel("\(mine ? "You" : lesson.name): \(text)")
    }

    private var copyMenu: some View {
        HStack(spacing: 12) {
            Button("Copy") { move(.thinking) }
                .font(Tour.body(13.5, .semibold))
                .foregroundStyle(.white).padding(.horizontal, 14).frame(minHeight: 44)
                .background(Tour.teal, in: RoundedRectangle(cornerRadius: 9)).tourHalo(true, radius: 10)
                .accessibilityIdentifier("tour.copy")
            if !textSize.isAccessibilitySize {
                Text("Reply").accessibilityHidden(true)
                if number == 1 { Text("React").accessibilityHidden(true) }
            }
        }
        .font(Tour.body(13.5)).foregroundStyle(Tour.color(0xBDB7CA))
        .padding(4).padding(.trailing, 10)
        .background(Tour.ink, in: RoundedRectangle(cornerRadius: 12))
    }

    private var thumbnail: some View {
        VStack(spacing: 5) {
            ForEach(lesson.messages.indices, id: \.self) { i in
                let mine = lesson.messages[i].mine
                Capsule().fill(mine ? Tour.teal : .white).frame(width: i == 3 ? 17 : 30, height: 8)
                    .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            }
            Spacer(minLength: 0)
            RoundedRectangle(cornerRadius: 3).fill(Tour.line).frame(height: 19)
        }
        .padding(7).frame(width: 62, height: 96)
        .background(Tour.bubble, in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).stroke(.white, lineWidth: 3) }
        .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
    }

    private var phaseID: String { "tour.phase." + phase.rawValue }

    private var coach: some View {
        HStack(alignment: .top, spacing: 10) {
            TourMark(size: 32)
            VStack(alignment: .leading, spacing: 9) {
                (Text(step.headline).font(Tour.body(13.5, .bold))
                 + Text(step.detail.isEmpty ? "" : " " + step.detail)
                    .font(Tour.body(13.5)).foregroundColor(Tour.muted))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(phaseID)
                if phase == .choose || phase == .ask { options }
            }
            .padding(.horizontal, 13).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 16,
                                                         bottomTrailingRadius: 16, topTrailingRadius: 16))
            .shadow(color: Tour.color(0xEDE5DA), radius: 0, y: 1)
        }
    }

    private var options: some View {
        let answers = number == 3 ? lesson.ideas.map { "“" + $0.meaning + "”" } : lesson.options
        return VStack(spacing: 6) {
            ForEach(answers.indices, id: \.self) { i in
                let correct = guess != nil && lesson.answer == i
                let wrong = guess == i && lesson.answer != nil && !correct
                let tint = correct ? Tour.wash : wrong ? Tour.peachWash : (number == 2 ? .white : Tour.ground)
                let border = correct ? Tour.teal : wrong ? Tour.color(0xD98A63) : Tour.line
                let shape = RoundedRectangle(cornerRadius: number == 5 ? 24 : 12)
                Button {
                    guard guess == nil else { return }
                    switch number {
                    case 3:
                        index = i
                        move(.typing)
                    case 5:
                        guess = i
                        move(.guessed)
                    default:
                        guess = i
                    }
                } label: {
                    HStack(spacing: 8) {
                        if number == 2 {
                            Text(["A","B","C"][i]).font(Tour.body(12, .bold))
                                .frame(minWidth: 24, minHeight: 24).background(Tour.bubble, in: Circle())
                        }
                        Text(answers[i]).font(Tour.body(number == 2 ? 14.5 : 13.5, .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if correct || wrong {
                            Image(systemName: correct ? "checkmark.circle.fill" : "xmark.circle")
                                .foregroundStyle(correct ? Tour.teal : Tour.peach)
                                .transition(reduced ? .opacity : .scale)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .frame(minHeight: number == 2 ? 52 : 44)
                    .background(tint, in: shape)
                    .overlay { shape.strokeBorder(border, lineWidth: 1.5) }
                    .contentShape(Rectangle())
                }
                .disabled(guess != nil)
                .accessibilityIdentifier("tour.option.\(i)")
                .accessibilityLabel(answers[i])
                .accessibilityValue(correct ? "Correct" : wrong ? "Not quite" : "")
                .tourShake(wrong ? 1 : 0)
                .animation(reduced ? .easeIn(duration: 0.16) : .spring(duration: 0.3), value: correct)
            }
        }
        .tourHalo(guess == nil, color: number == 2 ? Tour.gold : Tour.teal)
    }

    private var composer: some View {
        HStack(spacing: 8) {
            let placeholder = draft.isEmpty || phase == .won
            Text(placeholder ? "Message" : draft + (phase == .typing ? "│" : ""))
                .font(Tour.body(14.5)).foregroundStyle(placeholder ? Tour.soft : Tour.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 8).padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                .background(.white, in: RoundedRectangle(cornerRadius: 19))
                .overlay {
                    RoundedRectangle(cornerRadius: 19).stroke(phase == .typing ? Tour.teal : Tour.line)
                }
                .accessibilityIdentifier("tour.draft")
            Button { if ready { move(.won) } } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(ready ? Tour.teal : Tour.color(0xCFC8BD), in: Circle())
                    .tourHalo(ready, radius: 22)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .disabled(!ready)
            .accessibilityIdentifier("tour.send")
            .accessibilityLabel("Send")
            .accessibilityHint("Only sends in this offline example")
        }
    }

    @ViewBuilder private var strip: some View {
        switch phase {
        case .thinking:
            HStack {
                TourDots()
                if number == 3 { Text("You paused. Translating to Spanish…").font(Tour.body(12.5)).foregroundStyle(Tour.soft) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(number == 3 ? "Translating" : "Thinking")
        case .browse: suggestions
        case .preview: preview
        case .used:
            HStack {
                Text(draft == idea.text ? "Replaced. Changed your mind?" : "Kept your English.")
                    .font(Tour.body(13)).foregroundStyle(Tour.muted)
                Spacer(minLength: 4)
                Button("Undo", systemImage: "arrow.uturn.backward") {
                    draft = idea.meaning
                    move(.preview)
                }
                .font(Tour.body(14, .bold)).foregroundStyle(Tour.teal)
                .frame(minWidth: 44, minHeight: 44).accessibilityIdentifier("tour.undo")
            }
            .padding(.horizontal, 8)
        case .stuck:
            let layout = textSize >= .xxLarge ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
            layout {
                VStack(alignment: .leading, spacing: 1) {
                    Text("“yeah” to what?").font(Tour.serif(14.5, italic: true)).foregroundStyle(Tour.peach)
                    Text("I need the question it answers.").font(Tour.body(12)).foregroundStyle(Tour.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("Share a screenshot") { move(.shot) }
                    .font(Tour.body(13, .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 10).frame(minHeight: 44)
                    .background(Tour.teal, in: Capsule()).tourHalo(true, radius: 48)
                    .accessibilityIdentifier("tour.screenshot")
            }.padding(.horizontal, 6)
        default:
            Text(idleHint).font(Tour.body(13)).foregroundStyle(Tour.soft).multilineTextAlignment(.center)
        }
    }

    private var idleHint: String {
        if number == 3 { return phase == .typing ? "Keep typing…" : "NextBubble is listening for a pause" }
        if phase == .guessed { return "Copying Alex’s messages…" }
        return "Copy a message to get reply ideas"
    }

    private var preview: some View {
        let layout = textSize >= .xxLarge ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                eyebrow("In Spanish", color: Tour.teal)
                Text(idea.text).font(Tour.body(14)).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                Button("Keep mine") { move(.used) }
                    .font(Tour.body(13, .semibold)).foregroundStyle(Tour.soft)
                    .frame(minHeight: 44).accessibilityIdentifier("tour.keep")
                Button("Use") {
                    draft = idea.text
                    move(.used)
                }
                .font(Tour.body(14, .bold)).foregroundStyle(.white)
                .padding(.horizontal, 15).frame(minHeight: 44)
                .background(Tour.teal, in: Capsule()).tourHalo(true, radius: 48)
                .accessibilityIdentifier("tour.use")
            }
            .fixedSize(horizontal: !textSize.isAccessibilitySize, vertical: true)
        }.padding(.horizontal, 6)
    }

    private func cycle(_ offset: Int) {
        let n = lesson.ideas.count
        index = (index + offset + n) % n
        seen.insert(index)
        if voiceOver {
            UIAccessibility.post(notification: .announcement, argument: idea.text + " " + idea.meaning)
        }
    }

    private func arrow(previous: Bool) -> some View {
        Button { cycle(previous ? -1 : 1) } label: {
            Image(systemName: previous ? "chevron.left" : "chevron.right")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(previous ? Tour.soft : Tour.teal)
                .frame(width: 44, height: 44).contentShape(Rectangle())
                .tourHalo(number == 1 && !canPick && !previous, radius: 22)
        }
        .accessibilityIdentifier(previous ? "tour.prev" : "tour.nextIdea")
        .accessibilityLabel(previous ? "Previous idea" : "Next idea")
    }

    private var suggestions: some View {
        HStack(spacing: 4) {
            if number == 5 {
                Button {
                    consulted = true
                    move(.opinion)
                } label: {
                    Image(systemName: "lightbulb.fill").font(.system(size: 21))
                        .foregroundStyle(Tour.ochre)
                        .frame(width: 44, height: 44)
                        .background(Tour.color(0xFFF3DA), in: RoundedRectangle(cornerRadius: 14))
                        .tourHalo(!consulted, color: Tour.gold)
                }
                .accessibilityLabel("Help me think it through")
                .accessibilityIdentifier("tour.bulb")
            } else {
                arrow(previous: true)
            }
            Button {
                guard canPick else { return }
                draft = idea.text
                move(.inserted)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    if number != 2 {
                        let prefix = number == 1 ? idea.tag + " · " : number == 4 ? "Using 4 messages · " : "Idea "
                        Text((prefix + "\(index + 1) of 3").uppercased())
                            .font(Tour.body(10, .bold)).tracking(0.7).foregroundStyle(Tour.deep)
                    }
                    Text(idea.text).font(Tour.body(13.5, .medium))
                    if !idea.meaning.isEmpty {
                        Text(idea.meaning).font(Tour.serif(13, italic: true)).foregroundStyle(Tour.peach)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .padding(.vertical, 6).padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                .background(Tour.wash, in: RoundedRectangle(cornerRadius: 12))
                .tourHalo(canPick)
            }
            .buttonStyle(TourReadableButton())
            .disabled(!canPick)
            .accessibilityIdentifier("tour.idea")
            .accessibilityLabel(idea.text)
            .accessibilityValue(idea.meaning.isEmpty ? "\(index + 1) of 3" : "Meaning. " + idea.meaning)
            arrow(previous: false)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            let delta = value.translation
            if abs(delta.width) > abs(delta.height) { cycle(delta.width < 0 ? 1 : -1) }
        })
    }

    private var sheet: some View {
        ViewThatFits(in: .vertical) {
            panel.fixedSize(horizontal: false, vertical: true)
            ScrollView { panel }
        }
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28)
                .fill(phase == .share ? Tour.color(0xF6F3EE) : .white)
                .ignoresSafeArea(edges: .bottom)
                .shadow(color: Tour.color(0x3C2814).opacity(0.13), radius: 16, y: -8)
        }
        .accessibilityAction(.escape, close)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch phase {
            case .quiz: quiz
            case .share: share
            case .review: review
            case .opinion: opinion
            case .won: completion
            default: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20).padding(.vertical, 22)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var spokenConversation: String {
        lesson.messages.map { ($0.mine ? "You" : lesson.name) + ". " + $0.text }.joined(separator: ". ")
    }

    @ViewBuilder private var quiz: some View {
        eyebrow("Quick guess · no peeking", color: Tour.ochre)
            .accessibilityLabel("Quick guess. " + spokenConversation)
        Text("What is Marta asking you?").font(Tour.serif(23))
            .accessibilityAddTraits(.isHeader).accessibilityIdentifier(phaseID)
        options
        if let guess {
            let verdict = guess == lesson.answer
                ? "Spot on. Now let’s make sure, the way you will in real life."
                : "Not quite, and that’s exactly when NextBubble helps."
            Text(verdict).font(Tour.body(13.5)).foregroundStyle(Tour.muted)
                .onAppear {
                    if voiceOver { UIAccessibility.post(notification: .announcement, argument: verdict) }
                }
            Button("Check with NextBubble") { move(.copy) }
                .buttonStyle(TourPill()).tourHalo(true, radius: 48)
                .accessibilityIdentifier("tour.check")
        }
    }

    @ViewBuilder private var share: some View {
        HStack(spacing: 12) {
            thumbnail.scaleEffect(0.65).frame(width: 40, height: 62).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Screenshot").font(Tour.body(14, .bold)).accessibilityIdentifier(phaseID)
                Text("The iPhone share sheet").font(Tour.body(12)).foregroundStyle(Tour.soft)
            }
        }
        .padding(.bottom, 6)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 6),
                                 count: textSize.isAccessibilitySize ? 2 : 4), spacing: 12) {
            forApp("Messages")
            forApp("Mail")
            Button { move(.review) } label: {
                VStack(spacing: 6) {
                    TourMark(size: 58, circle: false).tourHalo(true)
                    Text("NextBubble").font(Tour.body(11.5, .bold))
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityIdentifier("tour.share").accessibilityLabel("NextBubble")
            forApp("Notes")
        }
    }

    private func forApp(_ label: String) -> some View {
        VStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 15).fill(Tour.color(0xDCD6CC)).frame(width: 58, height: 58)
            Text(label).font(Tour.body(11.5)).foregroundStyle(Tour.soft)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var review: some View {
        eyebrow("Read on your iPhone · nothing sent yet", color: Tour.ochre)
            .accessibilityLabel("Read on your iPhone. Nothing sent yet. Original conversation. " + spokenConversation)
        Text("Check who said what").font(Tour.serif(23)).accessibilityIdentifier(phaseID)
        Text(fixed ? "All four lines look right. Nice catch." : "One line is on the wrong side. Tap it to swap who said it.")
            .font(Tour.body(13.5)).foregroundStyle(Tour.muted)
        VStack(spacing: 7) {
            ForEach(lesson.messages.indices, id: \.self) { i in
                let line = lesson.messages[i]
                let mine = i == 2 ? fixed : line.mine
                let who = mine ? "You" : lesson.name
                let corrected = i == 2 && fixed
                Button {
                    if i == 2 {
                        withAnimation(reduced ? .easeIn(duration: 0.16) : .spring(duration: 0.35)) {
                            fixed = true
                        }
                        if voiceOver {
                            UIAccessibility.post(notification: .announcement, argument: "All four lines look right. Nice catch.")
                        }
                    } else {
                        wrongLine = i
                        misses += 1
                        if voiceOver {
                            UIAccessibility.post(notification: .announcement, argument: "That line is already correct.")
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(who).font(Tour.body(11, .bold)).foregroundStyle(mine ? .white : Tour.purple)
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(mine ? Tour.teal : Tour.lavender, in: Capsule())
                            .fixedSize()
                        Text(line.text).font(Tour.body(14))
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        if corrected {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Tour.teal)
                                .transition(reduced ? .opacity : .scale)
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .frame(minHeight: 44)
                    .background(corrected ? Tour.wash : .white, in: RoundedRectangle(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(corrected ? Tour.teal : Tour.line) }
                }
                .tourShake(wrongLine == i ? misses : 0)
                .accessibilityLabel("\(who): \(line.text)")
                .accessibilityIdentifier("tour.line.\(i)")
                .accessibilityHint("Check the speaker")
            }
        }
        .tourHalo(!fixed)
        Button("Use in keyboard") { if fixed { move(.browse) } }
            .buttonStyle(TourPill()).disabled(!fixed).tourHalo(fixed, radius: 48)
            .accessibilityIdentifier("tour.confirm")
    }

    @ViewBuilder private var opinion: some View {
        Label("Help me think it through", systemImage: "lightbulb")
            .font(Tour.body(11, .bold)).textCase(.uppercase).tracking(1).foregroundStyle(Tour.ochre)
            .accessibilityIdentifier(phaseID)
        thought("What Alex actually said", "“Maybe”, and that work is intense this month. No new date, but no no either.")
        thought("What you can’t know yet", "Whether it’s a polite pass or genuinely bad timing. Guessing won’t tell you.")
        VStack(alignment: .leading, spacing: 4) {
            Text("A good next step").font(Tour.body(12, .bold)).foregroundStyle(Tour.teal)
            Text("Make it easy and low-pressure. Offer once, then let Alex come back to you.")
                .font(Tour.serif(16)).foregroundStyle(Tour.deep).lineSpacing(3)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Tour.wash, in: RoundedRectangle(cornerRadius: 16))
        Button("See ideas with this in mind") { move(.browse) }
            .buttonStyle(TourPill()).tourHalo(true, radius: 48).accessibilityIdentifier("tour.opinion")
    }

    private func thought(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(Tour.body(12, .bold)).foregroundStyle(Tour.soft)
            Text(detail).font(Tour.body(14.5)).lineSpacing(3)
        }
    }

    private var takeaway: Text {
        let copy = lesson.takeaway
        guard let range = copy.range(of: "peach italic line") else { return Text(copy) }
        return Text(copy[..<range.lowerBound])
            + Text(copy[range]).font(Tour.serif(14.5, italic: true)).foregroundColor(Tour.peach)
            + Text(copy[range.upperBound...])
    }

    @ViewBuilder private var completion: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkle").foregroundStyle(Tour.gold).accessibilityHidden(true)
            Text(number == 5 ? "+10 sparks · all five done" : "+10 sparks")
                .font(Tour.body(13, .bold)).foregroundStyle(Tour.ochre)
        }
        Text(lesson.celebration).font(Tour.serif(27)).tracking(-0.4)
            .accessibilityIdentifier(phaseID).accessibilityAddTraits(.isHeader)
        takeaway.font(Tour.body(14.5)).foregroundStyle(Tour.muted).lineSpacing(3)
        let layout = textSize >= .xLarge ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        layout {
            Button(action: replay) {
                Text("Replay").font(Tour.body(15, .semibold)).padding(.horizontal, 18)
                    .frame(minHeight: 52).overlay { Capsule().strokeBorder(Tour.line) }
            }
            .fixedSize()
            .accessibilityIdentifier("tour.replay")
            Button(standalone ? "Done" : lesson.advance, action: next).buttonStyle(TourPill()).accessibilityIdentifier("tour.next")
        }
        .padding(.top, 6)
    }
}

/// A visual keyboard only. Unlike a text field, it cannot wake the device
/// keyboard, send text to another extension or expose the real pasteboard.
private struct DrawnKeys: View {
    let height: CGFloat
    let letter: Character?

    var body: some View {
        let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        VStack(spacing: 6) {
            ForEach(rows, id: \.self) { row in
                GeometryReader { area in
                    let width = (area.size.width - 45) / 10
                    HStack(spacing: 5) {
                        ForEach(Array(row), id: \.self) { key in
                            cap(String(key)).frame(width: width)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .frame(height: height)
            }
            HStack(spacing: 5) {
                cap("123", modifier: true).frame(width: 48)
                cap("space")
                cap("return", modifier: true).frame(width: 80)
            }
            .padding(.horizontal, 3)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func cap(_ text: String, modifier: Bool = false) -> some View {
        let lit = letter.map { String($0) == text } == true
        return Text(text).font(Tour.body(text.count == 1 ? 18 : 14))
            .dynamicTypeSize(...DynamicTypeSize.large)
            .foregroundStyle(lit ? .white : Tour.ink)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .background(lit ? Tour.teal : (modifier ? Tour.color(0xD6D0C6) : .white),
                        in: RoundedRectangle(cornerRadius: 6))
            .shadow(color: Tour.color(0xB9B2A6), radius: 0, y: 1)
    }
}
