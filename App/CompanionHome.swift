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
                            Image(systemName: "person").font(.system(size: 17, weight: .medium))
                                .frame(width: 44, height: 44).background(Quiet.card, in: Circle())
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
                            tile(title: "What it can do", icon: "play.fill", tint: Quiet.deep,
                                 wash: Quiet.mint, route: .help, badge: false)
                            tile(title: "Share a screenshot", icon: "doc.plaintext", tint: Quiet.clay,
                                 wash: Quiet.peach, route: .shareDemo, badge: !seenShare, markShare: true)
                        }
                        layout {
                            if #available(iOS 18.0, *) {
                                tile(title: "Capture with Back Tap", icon: "hand.tap", tint: Quiet.clay,
                                     wash: Quiet.peach, route: .shortcut, badge: false)
                            }
                            tile(title: "Keyboard setup", icon: "keyboard", tint: Quiet.deep,
                                 wash: Quiet.mint, route: .demo, badge: false)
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
                                Text("iPhone Settings").font(Quiet.sans(16, .semibold)).foregroundStyle(Quiet.ink)
                                Text("Keyboards, Full Access & Paste").font(Quiet.caption).foregroundStyle(Quiet.muted)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.forward").font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Quiet.muted)
                        }
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Quiet.card, in: RoundedRectangle(cornerRadius: 24))
                    }
                    .accessibilityIdentifier("home.systemSettings")
                    .firstArrival(0.38)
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
            let again = firstVisit > 0 && Date().timeIntervalSince1970 - firstVisit >= 6 * 86400
            Text(LocalizedStringKey(again ? "Hi again." : "All set.")).font(Quiet.sans(40, .semibold, relativeTo: .largeTitle))
                .tracking(-1.2).padding(.top, 34).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
        }
    }

    private var style: some View {
        NavigationLink(value: summary.hasSamples ? CompanionRoute.style : .teach) {
            VStack(alignment: .leading, spacing: 8) {
                if summary.hasSamples {
                    HStack {
                        BubbleprintMark(seed: summary.mark ?? "preview").frame(width: 42, height: 42)
                        Text("My Bubbleprint").font(Quiet.sans(18, .semibold))
                        Spacer()
                        if summary.learning && !updates.new.isEmpty {
                            Text("\(updates.new.count) new").font(Quiet.sans(13, .semibold)).foregroundStyle(Quiet.deep)
                                .padding(.horizontal, 8).padding(.vertical, 1).background(Quiet.mint, in: Capsule())
                        }
                    }
                    if summary.style.hasVisibleText {
                        Text(verbatim: summary.style).font(Tour.meaning(26)).foregroundStyle(Quiet.teal)
                            .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                    } else {
                        Text("Talk to Maya for a first impression.").font(Quiet.text).foregroundStyle(Quiet.muted)
                    }
                    if !summary.learning { Text("Learning is off").font(Quiet.sans(13)).foregroundStyle(Quiet.muted) }
                } else {
                    HStack {
                        BubbleprintMark(seed: "preview").frame(width: 42, height: 42)
                        Text("Teach it how you text").font(Quiet.sans(18, .semibold))
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 14, weight: .medium)).frame(width: 18)
                    }
                }
            }
            .padding(20).frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            .background(Quiet.card, in: RoundedRectangle(cornerRadius: 24))
        }
    }

    private func tile(title: String, icon: String, tint: Color, wash: Color,
                      route: CompanionRoute, badge: Bool, markShare: Bool = false) -> some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 4) {
                    Image(systemName: icon)
                        .font(.system(size: icon == "play.fill" ? 12 : 15, weight: .medium))
                        .foregroundStyle(tint).frame(width: 36, height: 36)
                        .background(wash, in: RoundedRectangle(cornerRadius: 12))
                    Spacer(minLength: 0)
                    if badge {
                        Text("New").font(Quiet.sans(12, .semibold)).foregroundStyle(Quiet.clay)
                            .padding(.horizontal, 8).padding(.vertical, 2).background(Quiet.peach, in: Capsule())
                    }
                }
                Spacer(minLength: 0)
                Text(LocalizedStringKey(title))
                    .font(Quiet.sans(17, .semibold)).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 94, alignment: .leading)
            .padding(18).background(Quiet.card, in: RoundedRectangle(cornerRadius: 24))
        }
        .simultaneousGesture(TapGesture().onEnded { if markShare { seenShare = true } })
    }
}

#if NEXTBUBBLE_REVENUECAT
/// An invitation only. The existing account screen owns offer checks and checkout.
/// The two local flags contain no conversation text or account identifiers.
struct ProInvitation: View {
    let account: LiveAccount
    let later: () -> Void
    @Environment(\.dynamicTypeSize) private var size

    private static let practiceKey = "pro.practiceInsert"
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

    /// Called only with the fresh Home allowance response. A failed check
    /// leaves the ordinary allowance notice in place and never opens an offer.
    static func claim(_ session: LiveSession, owner: Vault.CaptureContext) -> Bool {
        guard owner.hasLogin, owner.consent, session.consent, session.pendingDeletion != true else { return false }
        return (try? owner.withCurrent {
            guard try RevenueCatSandbox.Checkout.status(session) == .ready else { return false }
            let practiced = try Vault.load(Bool.self, account: practiceKey) == true
            guard eligible(session.account, practiced: practiced, now: Date()) else { return false }
            return try Vault.insertRevisioned(true, account: "pro.invited", service: Vault.checkoutService)
        }) == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if account.remaining.reply < account.cap.reply {
                Text("You used \(account.cap.reply - account.remaining.reply) of today’s \(account.cap.reply) sets of replies")
                    .font(Quiet.sans(13, .semibold)).foregroundStyle(Quiet.teal)
            }
            Text("Need more room for replies?")
                .font(Quiet.sans(20, .semibold)).accessibilityAddTraits(.isHeader)
            Text("NextBubble Pro raises your daily limits. You keep every feature on Free.")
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

struct BubbleprintMark: View {
    let seed: String
    var details: Int = 0

    var body: some View {
        let hash = seed.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        let phase = Double(hash & 255) * .pi / 128
        let tilt = Double((hash >> 8) & 255) / 512 - 0.25
        let ripple = 3 + Double((hash >> 16) % 4)
        Canvas { context, size in
            let side = min(size.width, size.height)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: side, y: side)
            context.rotate(by: .radians(tilt))
            let rings = 9 + details
            for ring in 0..<rings {
                let r = 0.066 + 0.376 * Double(ring) / Double(rings - 1)
                let start = phase + 0.62 * Double(ring)
                var path = Path()
                for step in 0...124 {
                    let a = start + Double(step) * .pi / 66
                    let tail = pow(max(0, cos(a - 2.24)), 55) * 0.21 * r * r
                    let wave = r * (0.91 + 0.06 * sin(a * ripple + phase + r * 3) + 0.03 * cos(a * 2 - phase))
                    let point = CGPoint(x: wave * cos(a) - tail, y: wave * sin(a) * 0.92 + tail)
                    if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                context.stroke(path, with: .color(ring == 0 ? Quiet.clay : Quiet.teal),
                               style: StrokeStyle(lineWidth: 0.022 * 9 / CGFloat(rings), lineCap: .round))
            }
        }.accessibilityHidden(true)
    }
}
