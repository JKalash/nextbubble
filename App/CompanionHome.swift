import SwiftUI
import Network

// An in-memory comparison only. Never put writing preferences or a login identifier in defaults.
@MainActor @Observable final class StyleUpdates {
    private var profile: Vault.CaptureContext?
    private var seen = Set<WritingCue>()
    private(set) var new = Set<WritingCue>()

    func refresh(_ labels: [WritingCue], for owner: Vault.CaptureContext?, acknowledge: Bool) {
        let current = Set(labels)
        if profile != owner || acknowledge || seen.isEmpty {
            profile = owner
            seen = current
        }
        seen.formIntersection(current)
        new = current.subtracting(seen)
    }
}


struct CompanionBack: View {
    var label = "Home"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button { dismiss() } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold)).frame(width: 18)
                Text(LocalizedStringKey(label)).font(Quiet.action)
            }
            .foregroundStyle(Quiet.muted).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20).frame(maxWidth: .infinity, alignment: .leading)
        .background(Quiet.paper)
    }
}

struct CompanionInner<Content: View>: View {
    var back = "Home"
    var padding: CGFloat = 20
    var gap: CGFloat = 12
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) {
            CompanionBack(label: back)
            ScrollView {
                VStack(alignment: .leading, spacing: gap) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, padding).padding(.top, 12).padding(.bottom, 30)
            }
        }
        .frame(maxWidth: 570).frame(maxWidth: .infinity)
        .foregroundStyle(Quiet.ink).background(Quiet.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .buttonStyle(.plain)
    }
}

extension View {
    func companionCapsule(height: CGFloat = 52) -> some View {
        font(Quiet.sans(16, .semibold)).foregroundStyle(Quiet.paper)
            .frame(maxWidth: .infinity, minHeight: height).background(Quiet.ink, in: Capsule())
    }

    func companionTitle() -> some View {
        font(Quiet.sans(32, .semibold, relativeTo: .title)).tracking(-0.64).accessibilityAddTraits(.isHeader)
    }
}

struct QuietHome<Capture: View, Balance: View>: View {
    let checks: SetupDetection
    @Binding var summary: QuietSummary
    let sessionEnded: Bool
    @ViewBuilder let capture: Capture
    @ViewBuilder let balance: Balance
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.openURL) private var openURL
    @AppStorage("quiet.firstHomeVisit") private var firstVisit = 0.0
    @AppStorage("quiet.didSeeShare") private var seenShare = false
    @Environment(StyleUpdates.self) private var updates
    @State private var offline = false
    @State private var monitor: NWPathMonitor?
    @State private var error: String?
    @State private var appliedOwner: Vault.CaptureContext?

    private var fix: (String, String, CompanionRoute?)? {
        if checks.pendingDeletion { return ("Account deletion unconfirmed", "Review", .account) }
        if sessionEnded { return ("Your session ended.", "Sign in", .account) }
        if !checks.added { return ("Add the keyboard.", "Open Settings", nil) }
        if !checks.access { return ("Full Access is off, so it can only type.", "Open Settings", nil) }
        #if NEXTBUBBLE_HOSTED
        #if NEXTBUBBLE_REVENUECAT
        if !checks.signedIn { return ("Sign in to check your plan.", "Sign in", .account) }
        #else
        if !checks.signedIn { return ("Sign in to keep your daily AI help.", "Sign in", .account) }
        #endif
        #else
        if !checks.live { return ("Connect live help.", "AI connection", .connection) }
        #endif
        // Tap-only assistance is a valid choice, not a setup problem.
        if !checks.live && (appliedOwner == nil || appliedOwner != checks.owner) {
            return ("AI help is off.", "Turn it on", nil)
        }
        return nil
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8.57).fill(Tour.color(0x1C1B20))
                            Capsule().fill(Tour.color(0xF7F3EC)).frame(width: 11.79, height: 7.5).offset(x: -2.68, y: -2.68)
                            Capsule().fill(Tour.color(0x5FC3A8)).frame(width: 11.79, height: 7.5).offset(x: 2.68, y: 3.21)
                        }.frame(width: 30, height: 30).accessibilityLabel("NextBubble")
                        Spacer()
                        NavigationLink(value: CompanionRoute.account) {
                            if let initial = summary.displayName.first {
                                Text(verbatim: String(initial).uppercased())
                                    .font(Quiet.sans(16, .semibold))
                                    .foregroundStyle(Quiet.ink)
                                    .frame(width: 44, height: 44)
                                    .background(Quiet.card, in: Circle())
                                    .shadow(color: Quiet.divider, radius: 0, y: 1)
                            } else {
                                Image(systemName: "person").font(.system(size: 17, weight: .medium))
                                    .frame(width: 44, height: 44).background(Quiet.card, in: Circle())
                                    .shadow(color: Quiet.divider, radius: 0, y: 1)
                            }
                        }.accessibilityLabel("Account and plan")
                    }
                    capture
                    status.firstArrival(0)
                    if offline {
                        Text("Offline. Typing still works.").font(Quiet.sans(14)).foregroundStyle(Quiet.muted)
                    }
                    if let error { Text(error).font(Quiet.text) }
                    #if NEXTBUBBLE_REVENUECAT
                    balance
                    #endif
                    VStack(spacing: 0) {
                        style.firstArrival(0.15)
                        #if NEXTBUBBLE_HOSTED
                        PortraitRefresh(owner: checks.owner) {
                            let latest = QuietSummary.read(checks)
                            summary = latest
                            updates.refresh(latest.labels, for: checks.owner, acknowledge: !latest.learning)
                        }
                        #endif
                    }
                    let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) :
                        AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                    VStack(spacing: 12) {
                        layout {
                            tile(title: "Share a screenshot",
                                 subtitle: "Several messages at once",
                                 icon: "camera.viewfinder", tint: Quiet.clay,
                                 wash: Quiet.peach, route: .shareDemo, badge: !seenShare, markShare: true)
                            if #available(iOS 18.0, *) {
                                tile(title: "Back Tap",
                                     subtitle: "Tap the back of your iPhone to capture",
                                     icon: "hand.tap", tint: Quiet.clay,
                                     wash: Quiet.peach, route: .shortcut, badge: false)
                            }
                        }
                        layout {
                            tile(title: "What it can do",
                                 subtitle: "Five short examples. Changes nothing.",
                                 icon: "play.fill", tint: Quiet.deep,
                                 wash: Quiet.mint, route: .help, badge: false)
                            tile(title: "Keyboard setup",
                                 subtitle: "Checks each step on this iPhone",
                                 icon: "keyboard", tint: Quiet.deep,
                                 wash: Quiet.mint, route: .needs, badge: false)
                        }
                    }
                    .firstArrival(0.3)
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "gearshape")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Quiet.ink).frame(width: 36, height: 36)
                                .background(Quiet.stone, in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("NextBubble in iPhone Settings").font(Quiet.sans(15.5, .semibold)).foregroundStyle(Quiet.ink)
                                Text("Keyboards, Full Access, Paste").font(Quiet.caption).foregroundStyle(Quiet.muted)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.forward").font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Quiet.muted)
                        }
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
                        .shadow(color: Quiet.divider, radius: 0, y: 1)
                    }
                    .accessibilityIdentifier("home.systemSettings")
                    .firstArrival(0.38)
                    if summary.hasSamples { tellFriend.firstArrival(0.42) }
                    if summary.people > 0 {
                        NavigationLink(value: CompanionRoute.people) {
                            HStack(spacing: 6) {
                                Text("People").font(Quiet.headline).foregroundStyle(Quiet.ink)
                                Spacer()
                                Text("\(summary.people)").font(Quiet.text)
                                Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium)).frame(width: 16)
                            }.foregroundStyle(Quiet.muted).padding(.horizontal, 6).frame(minHeight: 52).contentShape(Rectangle())
                        }.firstArrival(0.45)
                    }
                    #if !NEXTBUBBLE_REVENUECAT
                    balance
                    #endif
                }
                .padding(.horizontal, 20).padding(.top, max(0, 50 - geo.safeAreaInsets.top)).padding(.bottom, 30)
                .frame(maxWidth: 570).frame(maxWidth: .infinity)
            }
        }
        .foregroundStyle(Quiet.ink).background(Quiet.paper.ignoresSafeArea())
        .buttonStyle(.plain).toolbar(.hidden, for: .navigationBar)
        .onAppear {
            let watch = NWPathMonitor()
            watch.pathUpdateHandler = { path in
                let unavailable = path.status == .unsatisfied
                Task { @MainActor in offline = unavailable }
            }
            monitor = watch
            watch.start(queue: DispatchQueue(label: "NextBubble.Home.network"))
            appliedOwner = nil
            if firstVisit == 0 { firstVisit = Date().timeIntervalSince1970 }
        }
        .onDisappear {
            monitor?.cancel()
            monitor = nil
        }
    }

    @ViewBuilder private var status: some View {
        if let (title, action, route) = fix {
            VStack(alignment: .leading, spacing: 14) {
                Text(LocalizedStringKey(title)).font(Quiet.sans(22, .semibold, relativeTo: .title2)).tracking(-0.22)
                    .foregroundStyle(Tour.ochre)
                if let route {
                    NavigationLink(value: route) { Text(LocalizedStringKey(action)).companionCapsule() }
                } else {
                    if checks.added && checks.access {
                        Text("Live help automatically sends paused drafts, copied or selected text and text from shared screenshots to AI.")
                            .font(Quiet.caption).foregroundStyle(Quiet.muted)
                    }
                    Button {
                        if !checks.added || !checks.access {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        } else {
                            guard let owner = checks.owner else {
                                error = String(localized: "Unlock your iPhone and try again.")
                                return
                            }
                            do {
                                try LiveHelpChoice.save(true, for: owner)
                                appliedOwner = owner
                                error = nil
                            } catch { self.error = error.localizedDescription }
                        }
                    } label: { Text(LocalizedStringKey(action)).companionCapsule() }
                }
            }.padding(20).background(Quiet.amber, in: RoundedRectangle(cornerRadius: 24)).padding(.top, 22)
        } else {
            let greeting = summary.displayName.hasVisibleText
                ? String(localized: "Hi \(summary.displayName).")
                : String(localized: "Hi.")
            Text(verbatim: greeting).font(Quiet.sans(40, .semibold, relativeTo: .largeTitle))
                .tracking(-1.2).padding(.top, 28).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
        }
    }

    /// The system share sheet only. Nothing about the person or their chats is attached.
    private var tellFriend: some View {
        ShareLink(item: URL(string: "https://apps.apple.com/app/id6846670555")!,
                  message: Text("I text in other languages with this keyboard. I write it my way and it comes out in theirs.")) {
            HStack(spacing: 12) {
                Image(systemName: "paperplane")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Quiet.deep).frame(width: 36, height: 36)
                    .background(Quiet.mint, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Send NextBubble to a friend").font(Quiet.sans(15.5, .semibold)).foregroundStyle(Quiet.ink)
                    Text("Know someone texting across languages?").font(Quiet.caption).foregroundStyle(Quiet.muted)
                }
                Spacer()
                Image(systemName: "square.and.arrow.up").font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Quiet.muted)
            }
            .multilineTextAlignment(.leading)
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
            .shadow(color: Quiet.divider, radius: 0, y: 1)
        }
        .accessibilityIdentifier("home.tellFriend")
    }

    private var printTitle: String {
        summary.displayName.hasVisibleText
            ? String(localized: "\(summary.displayName)’s Bubbleprint")
            : String(localized: "My Bubbleprint")
    }

    private var style: some View {
        NavigationLink(value: summary.hasSamples ? CompanionRoute.style : .teach) {
            VStack(alignment: .leading, spacing: 12) {
                if summary.hasSamples {
                    HStack(spacing: 12) {
                        BubbleprintMark(seed: summary.mark ?? "preview", details: summary.markDetails)
                            .frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: printTitle).font(Quiet.sans(18, .semibold)).foregroundStyle(Quiet.ink)
                            if !summary.learning {
                                Text("Learning is paused").font(Quiet.sans(13)).foregroundStyle(Quiet.muted)
                            }
                        }
                        Spacer(minLength: 4)
                        let freshCount = max(summary.newCount, updates.new.count)
                        if summary.learning && freshCount > 0 {
                            Text("\(freshCount) new").font(Quiet.sans(12.5, .semibold)).foregroundStyle(Quiet.deep)
                                .padding(.horizontal, 9).padding(.vertical, 3).background(Quiet.mint, in: Capsule())
                        }
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Quiet.muted)
                    }
                    if summary.style.hasVisibleText {
                        Text(verbatim: summary.style).font(Tour.meaning(21)).foregroundStyle(Quiet.teal)
                            .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                    } else {
                        Text("Chat with someone to start your Bubbleprint.").font(Quiet.text).foregroundStyle(Quiet.muted)
                    }
                } else {
                    HStack(spacing: 12) {
                        BubbleprintMark(seed: "preview").frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: printTitle).font(Quiet.sans(18, .semibold)).foregroundStyle(Quiet.ink)
                            Text("Start with a quick chat").font(Quiet.caption).foregroundStyle(Quiet.muted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Quiet.muted)
                    }
                }
            }
            .padding(20).frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            .background(Quiet.card, in: RoundedRectangle(cornerRadius: 24))
            .shadow(color: Quiet.divider, radius: 0, y: 1)
        }
    }

    private func tile(title: String, subtitle: String, icon: String, tint: Color, wash: Color,
                      route: CompanionRoute, badge: Bool, markShare: Bool = false) -> some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 4) {
                    Image(systemName: icon)
                        .font(.system(size: icon == "play.fill" ? 13 : 16, weight: .medium))
                        .foregroundStyle(tint).frame(width: 38, height: 38)
                        .background(wash, in: RoundedRectangle(cornerRadius: 12))
                    Spacer(minLength: 0)
                    if badge {
                        Text("New").font(Quiet.sans(12, .semibold)).foregroundStyle(Quiet.clay)
                            .padding(.horizontal, 8).padding(.vertical, 2).background(Quiet.peach, in: Capsule())
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .leading, spacing: 3) {
                    Text(LocalizedStringKey(title))
                        .font(Quiet.sans(16, .semibold)).foregroundStyle(Quiet.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(LocalizedStringKey(subtitle))
                        .font(Quiet.sans(12.5)).foregroundStyle(Quiet.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 122, alignment: .leading)
            .padding(16).background(Quiet.card, in: RoundedRectangle(cornerRadius: 22))
            .shadow(color: Quiet.divider, radius: 0, y: 1)
        }
        .simultaneousGesture(TapGesture().onEnded { if markShare { seenShare = true } })
    }
}

#if NEXTBUBBLE_REVENUECAT
/// An invitation only. The existing account screen owns offer checks and checkout.
/// The local flags contain no conversation text or account identifiers.
struct ProInvitation: View {
    enum Moment: Equatable { case introduction, limit(AllowanceKind) }

    let account: LiveAccount
    let moment: Moment
    let later: () -> Void
    @Environment(\.dynamicTypeSize) private var size

    private static let practiceKey = "pro.practiceInsert"
    private static let limitKey = "pro.limitInvited"
    // A daily limit can recur. Leave a few days between invitations.
    private static let limitPause: TimeInterval = 3 * 86_400
    static func recordPracticeInsert() {
        guard let owner = try? Vault.captureContext(), owner.hasLogin, owner.consent else { return }
        try? owner.withCurrent { try Vault.save(true, account: practiceKey) }
    }

    static func eligible(_ account: LiveAccount, practiced: Bool, now: Date) -> Bool {
        guard !account.requiresPro, !account.paid, account.billingCustomerID != nil, account.billingVerificationPending != true,
              account.revenueCat == nil, account.pilotEligible != true, account.testerUntil == nil,
              account.expires > now, account.reset > now, let held = account.held,
              held.reply == 0, held.translation == 0, held.guidance == 0,
              account.plus.reply > account.cap.reply else { return false }
        // Only a settled use counts. In-flight reservations can still be refunded.
        return practiced || account.remaining.reply < account.cap.reply
            || account.remaining.translation < account.cap.translation
            || account.remaining.guidance < account.cap.guidance
    }

    private static func amount(_ kind: AllowanceKind, _ allowance: Allowance) -> Int {
        switch kind {
        case .reply: return allowance.reply
        case .translation: return allowance.translation
        case .guidance: return allowance.guidance
        }
    }

    /// The first used-up allowance that Pro would raise.
    static func reachedLimit(_ account: LiveAccount) -> AllowanceKind? {
        [AllowanceKind.translation, .reply, .guidance].first {
            amount($0, account.cap) > 0 && amount($0, account.remaining) == 0
                && amount($0, account.plus) > amount($0, account.cap)
        }
    }

    /// Called only with the fresh Home allowance response. A failed check
    /// leaves the ordinary allowance notice in place and never opens an offer.
    static func claim(_ session: LiveSession, owner: Vault.CaptureContext, now: Date = Date()) -> Moment? {
        guard owner.hasLogin, owner.consent, session.consent, session.pendingDeletion != true else { return nil }
        return try? owner.withCurrent { () throws -> Moment? in
            guard try RevenueCatSandbox.Checkout.status(session) == .ready else { return nil }
            let practiced = try Vault.load(Bool.self, account: practiceKey) == true
            guard eligible(session.account, practiced: practiced, now: now) else { return nil }
            if let kind = reachedLimit(session.account) {
                let last = try Vault.load(Date.self, account: limitKey, service: Vault.checkoutService)
                if let last, abs(now.timeIntervalSince(last)) < limitPause { return nil }
                try Vault.save(now, account: limitKey, service: Vault.checkoutService)
                // This replaces the introduction. Never show both.
                _ = try Vault.insertRevisioned(true, account: "pro.invited", service: Vault.checkoutService)
                return .limit(kind)
            }
            return try Vault.insertRevisioned(true, account: "pro.invited", service: Vault.checkoutService)
                ? .introduction : nil
        }
    }

    private var title: LocalizedStringKey {
        switch moment {
        case .introduction: return "Get more from NextBubble every day"
        case .limit(.translation): return "You’ve used today’s free translations"
        case .limit(.reply): return "You’ve used today’s free reply ideas"
        case .limit(.guidance): return "You’ve used today’s free second opinions"
        }
    }

    private var detail: Text {
        switch moment {
        case .introduction:
            return Text("Each day, Pro gives you \(account.plus.translation) translations and \(account.plus.reply) sets of replies. Every feature stays on Free.")
        case .limit(let kind):
            let time = account.reset.formatted(date: .omitted, time: .shortened)
            return Text("Pro gives you \(Self.amount(kind, account.plus)) a day instead of \(Self.amount(kind, account.cap)), so the chat can keep going. Your free ones are back at \(time).")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if moment == .introduction, account.remaining.reply < account.cap.reply {
                Text("You used \(account.cap.reply - account.remaining.reply) of today’s \(account.cap.reply) sets of replies")
                    .font(Quiet.sans(13, .semibold)).foregroundStyle(Quiet.teal)
            }
            Text(title)
                .font(Quiet.sans(20, .semibold)).accessibilityAddTraits(.isHeader)
            detail
                .font(Quiet.sans(14.5)).foregroundStyle(Quiet.muted)
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                                 : AnyLayout(HStackLayout(spacing: 8))
            layout {
                NavigationLink { AccountView(plansFirst: true) } label: {
                    Text("See Pro").font(Quiet.action).foregroundStyle(Quiet.paper)
                        .padding(.horizontal, 18).frame(minHeight: 44).background(Quiet.ink, in: Capsule())
                }.accessibilityIdentifier("pro.see")
                Button(action: later) {
                    Text("Later").font(Quiet.text).padding(.horizontal, 16)
                        .frame(minHeight: 44).background(Quiet.stone, in: Capsule())
                }.accessibilityIdentifier("pro.later")
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(Quiet.card, in: RoundedRectangle(cornerRadius: 22))
        .shadow(color: Quiet.line.opacity(0.35), radius: 0, y: 1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pro.invitation")
    }
}
#endif

/// Abstract speech contours. The seed is random, never derived from message content.
extension VoicePortrait {
    var markDetails: Int {
        let volume = Double(history?.count ?? 0)
        return min(8, Int(log2(1 + volume) / 2) + moves.filter { $0.strength == "habit" }.count / 3)
    }
}

/// Print code: 3 data rings, clay finder dot, 6 fingerprint-like ridges, and the
/// two NextBubble bubbles at centre. Deterministic from seed; never derived from message text.
struct BubbleprintMark: View {
    let seed: String
    var details: Int = 0
    var animated: Bool = true
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinning = false
    @State private var breathing = false

    private struct RNG {
        var state: UInt64
        init(seed: String) {
            var h: UInt64 = 14695981039346656037
            for b in seed.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
            self.state = h == 0 ? 0x9E3779B97F4A7C15 : h
        }
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func unit() -> Double {
            Double(next() >> 11) / Double(1 << 53)
        }
        mutating func int(in range: ClosedRange<Int>) -> Int {
            let span = UInt64(range.upperBound - range.lowerBound + 1)
            return range.lowerBound + Int(next() % span)
        }
    }

    private struct Geometry {
        struct ArcSeg { let r: Double; let a0: Double; let a1: Double }
        let rings: [[ArcSeg]]
        let loops: [[CGPoint]]

        init(seed: String, details: Int) {
            var rng = RNG(seed: seed)
            let specs: [(Double, Int)] = [(93, 40), (82, 36), (71, 32)]
            var builtRings: [[ArcSeg]] = []
            for (r, n) in specs {
                let step = 2.0 * .pi / Double(n)
                var bits = (0..<n).map { _ in rng.unit() < 0.55 }
                bits[0] = false
                var segs: [ArcSeg] = []
                var i = 1
                while i < n {
                    if bits[i] {
                        var j = i
                        while j + 1 < n && bits[j + 1] && (j - i) < 3 { j += 1 }
                        let a0 = Double(i) * step + step * 0.22
                        let a1 = Double(j + 1) * step - step * 0.22
                        segs.append(ArcSeg(r: r, a0: a0, a1: a1))
                        i = j + 1
                    } else {
                        i += 1
                    }
                }
                builtRings.append(segs)
            }
            self.rings = builtRings

            let k = [5, 6, 7][rng.int(in: 0...2)]
            let ph = rng.unit() * 6.28 + Double(details) * 0.14
            var builtLoops: [[CGPoint]] = []
            for li in 0..<6 {
                let r0 = 57.0 - Double(li) * 5.3
                let amp = 0.9 + rng.unit() * 0.7
                let kk = Double(k + (li % 2))
                var pts: [CGPoint] = []
                pts.reserveCapacity(121)
                for t in 0...120 {
                    let th = Double(t) / 120.0 * 2.0 * .pi
                    let rr = r0 + amp * sin(kk * th + ph + Double(li) * 0.7) + 0.5 * sin(3.0 * th + Double(li))
                    pts.append(CGPoint(x: 100.0 + rr * sin(th), y: 100.0 - rr * cos(th)))
                }
                let cut = rng.int(in: 8...110)
                let gap = 7
                var seq: [CGPoint] = []
                if cut + gap < pts.count { seq.append(contentsOf: pts[(cut + gap)...]) }
                if cut > 1 { seq.append(contentsOf: pts[1..<cut]) }
                builtLoops.append(seq)
            }
            self.loops = builtLoops
        }
    }

    private var shouldAnimate: Bool { animated && !reduceMotion }
    private var inkColor: Color { scheme == .dark ? Tour.color(0xF6F2EA) : Tour.color(0x1B1A1F) }
    private var paperColor: Color { scheme == .dark ? Tour.color(0x1B1A1F) : Tour.color(0xF6F2EA) }
    private var ridgeColor: Color { scheme == .dark ? Tour.color(0x5FC3A8) : Tour.color(0x0D6B58) }
    private var finderColor: Color { scheme == .dark ? Tour.color(0xE39A6E) : Tour.color(0xC96F43) }
    private var bubbleAccent: Color { scheme == .dark ? Tour.color(0x0D6B58) : Tour.color(0x5FC3A8) }

    var body: some View {
        let geom = Geometry(seed: seed, details: details)
        let durations: [Double] = [90, 120, 150]
        let directions: [Double] = [1, -1, 1]
        ZStack {
            ForEach(0..<3, id: \.self) { ri in
                RingCanvas(segments: geom.rings[ri], color: inkColor)
                    .rotationEffect(.degrees(shouldAnimate && spinning ? 360 * directions[ri] : 0))
                    .animation(shouldAnimate ? .linear(duration: durations[ri]).repeatForever(autoreverses: false) : nil,
                               value: spinning)
            }
            RidgeCanvas(loops: geom.loops, color: ridgeColor)
                .scaleEffect(shouldAnimate && breathing ? 1.035 : 1.0)
                .animation(shouldAnimate ? .easeInOut(duration: 3.0).repeatForever(autoreverses: true) : nil,
                           value: breathing)
            StaticOverlayCanvas(ink: inkColor, paper: paperColor, finder: finderColor, accent: bubbleAccent)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
        .onAppear {
            guard shouldAnimate else { return }
            spinning = true
            breathing = true
        }
        .onChange(of: shouldAnimate) { _, active in
            spinning = active
            breathing = active
        }
    }

    private struct RingCanvas: View {
        let segments: [Geometry.ArcSeg]
        let color: Color
        var body: some View {
            Canvas { context, size in
                let scale = min(size.width, size.height) / 200.0
                context.translateBy(x: (size.width - 200 * scale) / 2, y: (size.height - 200 * scale) / 2)
                context.scaleBy(x: scale, y: scale)
                var path = Path()
                for seg in segments {
                    var sub = Path()
                    sub.addArc(center: CGPoint(x: 100, y: 100), radius: seg.r,
                               startAngle: .radians(seg.a0 - .pi / 2),
                               endAngle: .radians(seg.a1 - .pi / 2),
                               clockwise: false)
                    path.addPath(sub)
                }
                context.stroke(path, with: .color(color),
                               style: StrokeStyle(lineWidth: 5.2, lineCap: .round))
            }
        }
    }

    private struct RidgeCanvas: View {
        let loops: [[CGPoint]]
        let color: Color
        var body: some View {
            Canvas { context, size in
                let scale = min(size.width, size.height) / 200.0
                context.translateBy(x: (size.width - 200 * scale) / 2, y: (size.height - 200 * scale) / 2)
                context.scaleBy(x: scale, y: scale)
                var path = Path()
                for seq in loops where seq.count >= 2 {
                    path.move(to: seq[0])
                    for pt in seq.dropFirst() { path.addLine(to: pt) }
                }
                context.stroke(path, with: .color(color),
                               style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
            }
        }
    }

    private struct StaticOverlayCanvas: View {
        let ink: Color
        let paper: Color
        let finder: Color
        let accent: Color
        var body: some View {
            Canvas { context, size in
                let scale = min(size.width, size.height) / 200.0
                context.translateBy(x: (size.width - 200 * scale) / 2, y: (size.height - 200 * scale) / 2)
                context.scaleBy(x: scale, y: scale)
                // Finder dot at top of outer ring
                context.fill(Path(ellipseIn: CGRect(x: 100 - 4.6, y: 7 - 4.6, width: 9.2, height: 9.2)),
                             with: .color(finder))
                // Centre ink circle
                context.fill(Path(ellipseIn: CGRect(x: 100 - 21, y: 100 - 21, width: 42, height: 42)),
                             with: .color(ink))
                // Two app bubbles
                context.fill(Path(roundedRect: CGRect(x: 87, y: 88.5, width: 17, height: 12), cornerRadius: 6),
                             with: .color(paper))
                context.fill(Path(roundedRect: CGRect(x: 96, y: 99.5, width: 17, height: 12), cornerRadius: 6),
                             with: .color(accent))
            }
        }
    }
}
