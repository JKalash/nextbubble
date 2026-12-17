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
    let summary: QuietSummary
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
    @State private var confirmAI = false
    @State private var error: String?
    @State private var appliedOwner: Vault.CaptureContext?

    private var fix: (String, String, CompanionRoute?)? {
        if checks.pendingDeletion { return ("Account deletion unconfirmed", "Review", .account) }
        if sessionEnded { return ("Your session ended.", "Sign in", .account) }
        if !checks.added { return ("Add the keyboard.", "Open Settings", nil) }
        if !checks.access { return ("Full Access is off, so it can only type.", "Open Settings", nil) }
        #if NEXTBUBBLE_HOSTED
        if !checks.signedIn { return ("Sign in to keep your daily AI help.", "Sign in", .account) }
        #else
        if !checks.live { return ("Connect live help.", "AI connection", .connection) }
        #endif
        if (!checks.live || checks.automatic != true) && (appliedOwner == nil || appliedOwner != checks.owner) {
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
                    style.firstArrival(0.15)
                    let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) :
                        AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                    layout {
                        feature(false)
                        feature(true)
                    }
                    .firstArrival(0.3)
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
                    balance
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
        .sheet(isPresented: $confirmAI) {
            LiveHelpPrompt(accept: {
                confirmAI = false
                guard let owner = checks.owner else { error = String(localized: "Unlock your iPhone and try again."); return }
                do {
                    try LiveHelpChoice.save(true, for: owner)
                    appliedOwner = owner
                    error = nil
                } catch { self.error = error.localizedDescription }
            }, decline: { confirmAI = false })
            .presentationDetents([.medium, .large])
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
                    Button {
                        if !checks.added || !checks.access {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        } else { confirmAI = true }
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
                        Text("How you text").font(Quiet.sans(13, .semibold)).foregroundStyle(Quiet.muted)
                        Spacer()
                        if summary.learning && !updates.new.isEmpty {
                            Text("\(updates.new.count) new").font(Quiet.sans(13, .semibold)).foregroundStyle(Quiet.deep)
                                .padding(.horizontal, 8).padding(.vertical, 1).background(Quiet.mint, in: Capsule())
                        }
                    }
                    Text(summary.style.isEmpty ? String(localized: "Still getting to know you") : summary.style)
                        .font(Tour.meaning(26)).foregroundStyle(Quiet.teal)
                    if !summary.learning { Text("Learning is off").font(Quiet.sans(13)).foregroundStyle(Quiet.muted) }
                } else {
                    HStack {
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

    private func feature(_ shot: Bool) -> some View {
        NavigationLink(value: shot ? CompanionRoute.shareDemo : .help) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 4) {
                    Image(systemName: shot ? "doc.plaintext" : "play.fill")
                        .font(.system(size: shot ? 15 : 12, weight: .medium))
                        .foregroundStyle(shot ? Quiet.clay : Quiet.deep).frame(width: 36, height: 36)
                        .background(shot ? Quiet.peach : Quiet.mint, in: RoundedRectangle(cornerRadius: 12))
                    Spacer(minLength: 0)
                    if shot && !seenShare {
                        Text("New").font(Quiet.sans(12, .semibold)).foregroundStyle(Quiet.clay)
                            .padding(.horizontal, 8).padding(.vertical, 2).background(Quiet.peach, in: Capsule())
                    }
                }
                Spacer(minLength: 0)
                Text(LocalizedStringKey(shot ? "Share a screenshot" : "What it can do"))
                    .font(Quiet.sans(17, .semibold)).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 94, alignment: .leading)
            .padding(18).background(Quiet.card, in: RoundedRectangle(cornerRadius: 24))
        }
        .simultaneousGesture(TapGesture().onEnded { if shot { seenShare = true } })
    }
}
