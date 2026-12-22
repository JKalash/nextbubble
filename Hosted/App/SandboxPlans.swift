#if NEXTBUBBLE_REVENUECAT
import SwiftUI
import UIKit
import StoreKit

// Sandbox controls only. Never compiled into the free or direct StoreKit app.
struct SandboxPlans: View {
    let current: LiveSession
    @Binding var session: LiveSession?
    @Binding var busy: Bool
    @Binding var manage: Bool
    let stale: Bool
    var introduction = false
    var restoreOnEntry = false
    var onDecline: (() -> Void)? = nil
    var onPurchased: ((RevenueCatSandbox.Offer) -> Void)? = nil
    // A purchase seen by billing/connect takes precedence over the free
    // account snapshot. Only an authoritative billing refresh can clear it.
    @State private var purchaseDetected = false
    @State private var entered = false
    private enum OfferProblem { case unavailable, changed }
    @State private var offerProblem: OfferProblem?
    @State private var cancelled = false
    @State private var confirming = false
    @Environment(\.locale) private var locale
    @State private var offers: [RevenueCatSandbox.Offer] = []
    @State private var selectedSKU: String?
    @State private var notice: String?
    @State private var noticeIsSuccess = false
    @State private var checkout: RevenueCatSandbox.Checkout?
    @State private var resumePending = true
    @State private var managementPending = false
    @State private var confirmDecline = false
    @Environment(\.scenePhase) private var phase

    private var catalog: RevenueCatSandbox.Catalog? {
        func setting(_ key: String) -> String? {
            guard let text = Bundle.main.object(forInfoDictionaryKey:key) as? String,
                  !text.isEmpty, !text.hasPrefix("$(") else { return nil }
            return text
        }
        guard let key = setting("NBRevenueCatPublicKey"), key.hasPrefix("appl_"),
              LiveService.privacy != nil else { return nil }
        let week = setting("NBRevenueCatWeeklySKU")
        let month = setting("NBRevenueCatMonthlySKU")
        let year = setting("NBRevenueCatAnnualSKU")
        if !RevenueCatSandbox.isProductionBuild {
            guard let month, let year, year != month else { return nil }
        }
        return .init(publicKey: key, weeklySKU: week, monthlySKU: month, annualSKU: year)
    }

    private var copy: PlansCopy { PlansCopy(locale: locale) }
    private var canShowOffer: Bool {
        !purchaseDetected && checkout == .ready && !stale && !current.account.paid && current.account.billingVerificationPending != true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if introduction {
                if busy { ProgressView(copy.checking) }
                recovery
                if let notice { Text(notice).font(Quiet.text) }
                if !busy {
                    if canShowOffer, let catalog {
                        Button(copy.seePlans) { load(catalog) }.buttonStyle(FirstButton())
                    }
                    if let catalog {
                        Button(accountText("Restore purchases")) { restore(catalog) }.frame(minHeight: 44)
                    } else {
                        Text(RevenueCatSandbox.isProductionBuild
                             ? accountText("Plans aren’t available right now.")
                             : accountText("This build is missing sandbox configuration."))
                    }
                    if !canShowOffer || notice != nil {
                        Button(accountText("Check purchase status")) { check() }.frame(minHeight: 44)
                    }
                    Button(copy.notNow) { onDecline?() }
                        .buttonStyle(FirstButton(secondary: true, height: 48, size: 16))
                }
            } else {
                accountControls
            }
        }
        .sheet(isPresented: Binding(get: {
            canShowOffer && (!offers.isEmpty || offerProblem != nil)
        }, set: { showing in
            if !showing && canShowOffer && !busy && (!offers.isEmpty || offerProblem != nil) { close() }
        })) {
            Group {
                if current.account.requiresPro || RevenueCatSandbox.isProductionBuild {
                    TrialOfferSheet(offers: offers, selectedSKU: $selectedSKU, cancelled: cancelled,
                                    confirming: confirming, changed: offerProblem == .changed, reset: current.account.reset,
                                    free: current.account.requiresPro ? nil : current.account.cap,
                                    pick: { cancelled = false }, close: close, purchase: purchase,
                                    retry: { if let catalog { load(catalog) } },
                                    restore: { if let catalog { restore(catalog) } })
                        .presentationDetents([.large])
                        .presentationCornerRadius(26)
                        .presentationDragIndicator(.hidden)
                } else {
                    ScrollView { planPicker.padding(22).padding(.top, 12) }
                        .background(Quiet.paper.ignoresSafeArea())
                        .foregroundStyle(Quiet.ink)
                        .presentationDragIndicator(.visible)
                }
            }
            .disabled(busy)
            .interactiveDismissDisabled(busy)
        }
        .disabled(busy)
        .onChange(of: busy, initial:true) { _, working in
            if !working { resumeCheckout() }
        }
        .onChange(of: phase) { _, value in
            guard value == .active, !busy else { return }
            if introduction && !entered { resumeCheckout() }
            else if purchaseDetected || checkout != .ready { check() }
            else { perform { session = try await StoreAccess.refresh(current) } }
        }
        .onChange(of: manage) { wasPresented, presented in
            guard wasPresented && !presented else { return }
            if busy { managementPending = true }
            else { check() }
        }
    }

    private func close() {
        offers = []
        selectedSKU = nil
        offerProblem = nil
        if introduction { onDecline?() }
    }

    private func load(_ catalog: RevenueCatSandbox.Catalog) {
        cancelled = false
        perform {
            do {
                var active = current
                if offerProblem == .changed {
                    active = try await StoreAccess.refresh(current)
                    session = active
                    guard !active.account.paid, active.account.billingVerificationPending != true,
                          active.account.requiresPro || RevenueCatSandbox.isProductionBuild else {
                        offerProblem = nil
                        return
                    }
                }
                let usesOfferSheet = active.account.requiresPro || RevenueCatSandbox.isProductionBuild
                let loaded = try await RevenueCatSandbox.shared.load(for: active, catalog: catalog,
                                                                     verifyDisplay: usesOfferSheet)
                offers = loaded.sorted { $0.plan == .annual && $1.plan != .annual }
                if offerProblem != .changed || !offers.contains(where: { $0.sku == selectedSKU }) {
                    selectedSKU = offers.first?.sku
                }
                offerProblem = nil
            } catch RevenueCatSandbox.Issue.unavailable where current.account.requiresPro || RevenueCatSandbox.isProductionBuild {
                offerProblem = .unavailable
            }
        }
    }

    private var accountControls: some View {
        Section(RevenueCatSandbox.isProductionBuild ? accountText("Subscription") : accountText("Subscription testing · Sandbox")) {
            if stale {
                Text(accountText("Check purchase status to confirm your current subscription."))
            } else if let plan = current.account.revenueCat {
                Text(plan.plan == .annual ? accountText("Annual Pro") : (plan.plan == .weekly ? accountText("Weekly Pro") : accountText("Monthly Pro")))
                let end = plan.expiresAt.formatted(date:.abbreviated, time:.shortened)
                switch plan.period {
                case .trial: Text(accountText("Trial ends %@", end))
                case .grace: Text(accountText("Payment issue. Grace period ends %@.", end))
                case .paid: Text(plan.renews == true ? accountText("Renews %@", end) : accountText("Current period ends %@", end))
                }
                if plan.renews == false { Text(accountText("Automatic renewal is off.")) }
            }
            recovery
            if current.account.requiresPro && canShowOffer {
                Text(accountText("Keep using AI after practice with Pro. You can always type without a subscription."))
                    .font(Quiet.text)
            }
            Text(accountText("RevenueCat links Apple purchases to a random ID for your account to verify access and measure subscription activity. Checking offers or restoring also shares device details, your vendor ID when available, language preferences and storefront. No chat text is included."))
                .font(.footnote)
            Text(RevenueCatSandbox.isProductionBuild
                 ? accountText("Purchase updates can continue after sign-out while this app runs. Deleting your account queues removal of your billing ID. RevenueCat’s records may remain.")
                 : accountText("Purchase updates can continue after sign-out while this app runs. Deleting your account flags this test ID for separate cleanup. RevenueCat’s records may remain."))
                .font(.footnote)
            if let catalog {
                if canShowOffer {
                    if offers.isEmpty {
                        Button(accountText("Try Pro")) { load(catalog) }
                        .buttonStyle(FirstButton(height: 52, size: 16))
                        .accessibilityHint(RevenueCatSandbox.isProductionBuild
                                           ? accountText("View available plans. This won’t start a purchase.")
                                           : accountText("Check sandbox offers. This won’t start a purchase."))
                    }
                }
                Button(accountText("Restore purchases")) { restore(catalog) }
            } else {
                Text(RevenueCatSandbox.isProductionBuild
                     ? accountText("Plans aren’t available right now.")
                     : accountText("This build is missing sandbox configuration."))
            }
            Button(accountText("Check purchase status")) { check() }
            Button(accountText("Manage subscription")) { manage = true }
            if let notice, !noticeIsSuccess || (!stale && current.account.paid) { Text(notice).font(.footnote) }
        }
    }

    @ViewBuilder private var recovery: some View {
        if !current.account.paid, checkout == .approval || checkout == .verifying {
            Text(checkout == .approval ? accountText("Waiting for Apple approval") : accountText("Checking a previous purchase")).bold()
            Text(current.account.requiresPro ? accountText("You can keep typing while you wait.") :
                 accountText("If Apple approved the purchase, check its status or restore it. You can keep using free replies while you wait."))
            Button(accountText("Apple declined or cancelled the request")) { confirmDecline = true }
                .confirmationDialog(accountText("Did Apple confirm the request was declined or cancelled?"),
                                    isPresented:$confirmDecline, titleVisibility:.visible) {
                    Button(accountText("Yes, check again and clear the reminder")) { check(declined:true) }
                    Button(accountText("Keep waiting"),role:.cancel) {}
                } message: {
                    Text(accountText("This only clears the reminder after a fresh check. It won’t cancel an Apple purchase."))
                }
        } else if current.account.billingVerificationPending == true {
            Text(current.account.requiresPro ? accountText("Check your subscription before trying again.") :
                 accountText("We couldn’t verify your subscription. Free limits apply for now. Check purchase status before buying again."))
        }
    }

    private func restore(_ catalog: RevenueCatSandbox.Catalog) {
        perform {
            offers = []
            offerProblem = nil
            session = try await RevenueCatSandbox.shared.restore(for:current, catalog:catalog, refresh:Self.refresh)
            noticeIsSuccess = true
            notice = accountText("Access restored.")
        }
    }

    private func comparison(_ title: String, _ free: Int, _ pro: Int) -> some View {
        GridRow {
            Text(title)
            if !current.account.requiresPro { Text(free.formatted()) }
            Text(pro.formatted()).foregroundStyle(Quiet.deep).bold()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(current.account.requiresPro ? "\(title), Pro \(pro)" :
                            "\(title), \(accountText("Free")) \(free), Pro \(pro)")
    }

    private var planPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: "NextBubble Pro").font(Quiet.headline).foregroundStyle(Quiet.teal)
            Text(current.account.requiresPro ? accountText("Try NextBubble Pro") : accountText("More room on busy days."))
                .font(Quiet.sans(30, .semibold, relativeTo: .title)).accessibilityAddTraits(.isHeader)
            Text(current.account.requiresPro ?
                 accountText("Keep using AI after practice with Pro. You can always type without a subscription.") :
                 accountText("Every feature stays on Free. Pro raises your daily limits."))
                .font(Quiet.text).foregroundStyle(Quiet.muted)
            if let daily = offers.first(where: { $0.sku == selectedSKU })?.daily {
                let free = current.account.cap
                Grid(horizontalSpacing: 14, verticalSpacing: 10) {
                    GridRow {
                        Text(accountText("Each day")).gridColumnAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !current.account.requiresPro { Text(accountText("Free")) }
                        Text(verbatim: "Pro").foregroundStyle(Quiet.deep)
                    }.font(Quiet.sans(14, .bold))
                    Divider().gridCellUnsizedAxes(.horizontal)
                    comparison(accountText("Language previews"), free.translation, daily.translation)
                    comparison(accountText("Reply requests"), free.reply, daily.reply)
                    comparison(accountText("Second opinions"), free.guidance, daily.guidance)
                }
                .font(Quiet.sans(14)).monospacedDigit().padding(16)
                .background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("subscription.offer.dailyLimits")
            }
            ForEach(offers, id: \.sku) { offer in
                let selected = offer.sku == selectedSKU
                Button { selectedSKU = offer.sku } label: {
                    HStack {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? Quiet.teal : Quiet.muted).accessibilityHidden(true)
                        Text(offer.plan == .annual ? accountText("Yearly") : (offer.plan == .weekly ? accountText("Weekly") : accountText("Monthly"))).font(Quiet.sans(15, .bold))
                        Spacer()
                        Text(offer.localizedPrice).font(Quiet.text).foregroundStyle(Quiet.muted)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12).frame(minHeight: 44)
                    .background(selected ? Quiet.mint : Quiet.card, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(
                        selected ? Quiet.teal : Quiet.divider, lineWidth: selected ? 1.5 : 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(offer.plan == .annual ? "plan.year" : (offer.plan == .weekly ? "plan.week" : "plan.month"))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            if let offer = offers.first(where: { $0.sku == selectedSKU }) {
                VStack(alignment: .leading, spacing: 2) {
                    if let trial = offer.trialDuration { Text(accountText("Free for %@, then", trial)).font(Quiet.text) }
                    Text(accountText("%@ every %@", offer.localizedPrice, offer.localizedPeriod)).font(Quiet.headline)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("subscription.offer.terms")
                Text(RevenueCatSandbox.isProductionBuild
                     ? accountText("Renews automatically unless cancelled in the App Store.")
                     : accountText("Renews automatically unless cancelled in the App Store. Sandbox transactions use simulated charges.")).font(Quiet.caption)
                Button(RevenueCatSandbox.isProductionBuild
                       ? (offer.trialDuration == nil ? accountText("Subscribe") : accountText("Start free trial"))
                       : (offer.trialDuration == nil ? accountText("Test subscription") : accountText("Test free trial"))) {
                    purchase(offer)
                }.buttonStyle(FirstButton(height: 52, size: 16))
            }
            ViewThatFits(in: .horizontal) {
                HStack { actions }
                VStack { actions }
            }.font(Quiet.sans(14, .semibold)).foregroundStyle(Quiet.deep).frame(maxWidth: .infinity)
            if let privacy = LiveService.privacy {
                HStack(spacing: 16) {
                    Link(accountText("Terms of use"), destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                    Link(accountText("Privacy policy"), destination: privacy)
                }.font(Quiet.caption).foregroundStyle(Quiet.teal).frame(maxWidth: .infinity, minHeight: 44)
            }
        }.firstArrival()
    }

    @ViewBuilder private var actions: some View {
        Button(accountText("Not now")) { offers = []; selectedSKU = nil }
            .frame(minHeight: 44)
        if let catalog {
            Button(accountText("Restore purchases")) { restore(catalog) }
                .frame(minHeight: 44)
        }

    }

    static func refresh(_ expected: LiveSession) async throws -> LiveSession {
        let active = try StoreAccess.current(expected)
        guard active.pendingDeletion != true, active.account.billingCustomerID != nil else { throw RevenueCatSandbox.Issue.accountChanged }
        let account: LiveAccount = try await LiveService.call("billing/refresh",data:[:],token:active.token)
        guard account.billingCustomerID == active.account.billingCustomerID,
              (account.revenueCat != nil) == account.paid, !account.needsPlanRefresh(),
              try StoreAccess.current(active).pendingDeletion != true else { throw RevenueCatSandbox.Issue.verification }
        return try StoreAccess.update(active, with:account)
    }

    private func resumeCheckout() {
        guard !busy, let active = try? StoreAccess.current(current) else { return }
        if managementPending {
            managementPending = false
            check()
            return
        }
        do {
            checkout = try RevenueCatSandbox.Checkout.afterRefresh(active)
            guard phase == .active else { return }
            let shouldCheck = resumePending && checkout != .ready
            resumePending = false
            if introduction && !entered {
                entered = true
                if restoreOnEntry, let catalog { restore(catalog); return }
                if canShowOffer, let catalog { load(catalog); return }
            }
            if shouldCheck { check() }
        } catch {
            checkout = nil
            notice = accountText("Couldn’t read the purchase status. Unlock this iPhone and check again.")
        }
    }

    private func check(declined: Bool = false) {
        resumePending = false
        perform { try await reconcilePurchase(declined: declined) }
    }

    private func reconcilePurchase(declined: Bool = false) async throws {
        offers = []
        offerProblem = nil
        let updated = try await Self.refresh(current)
        session = updated
        purchaseDetected = updated.account.billingVerificationPending == true
        checkout = try RevenueCatSandbox.Checkout.afterRefresh(updated, declined:declined)
        if updated.account.paid {
            noticeIsSuccess = true
            notice = accountText("Access verified.")
        } else if updated.account.billingVerificationPending == true {
            // The unverified banner is authoritative. A failed check
            // cannot establish inactivity or imply an approval reminder.
            notice = nil
        } else if checkout == .ready {
            notice = accountText("No active purchase found.")
        } else {
            notice = accountText("No active subscription yet. We’ll keep the reminder.")
        }
    }

    private func purchase(_ offer: RevenueCatSandbox.Offer) {
        perform {
            confirming = true
            cancelled = false
            defer { confirming = false }
            if let result = try await RevenueCatSandbox.shared.purchase(offer, for:current, refresh:Self.refresh) {
                offers = []
                onPurchased?(offer)
                session = result
                noticeIsSuccess = true
                notice = accountText("Access verified.")
            } else {
                if current.account.requiresPro {
                    cancelled = true
                } else {
                    offers = []
                    notice = accountText("Purchase cancelled.")
                }
            }
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        notice = nil
        noticeIsSuccess = false
        Task { @MainActor in
            defer { busy = false }
            do {
                do { try await action() }
                catch RevenueCatSandbox.Issue.existingPurchase {
                    purchaseDetected = true
                    // Never start StoreKit, restore or replay the intent here.
                    try await reconcilePurchase()
                }
            }
            catch RevenueCatSandbox.Issue.changedOffer where current.account.requiresPro {
                // Both loading and preflight can reject a stale quote. Never
                // replay the purchase or leave the previous buy button active.
                guard session?.token == current.token else { return }
                offerProblem = .changed
                offers = []
            }
            catch {
                guard session?.token == current.token else { return }
                session = LiveSession.current()
                offerProblem = nil
                offers = []
                notice = error.localizedDescription
            }
        }
    }
}

#endif

#if NEXTBUBBLE_REVENUECAT || NEXTBUBBLE_BETA_PREVIEW
import SwiftUI

private struct PlanChoice: View {
    let name, detail: String
    let annual, selected: Bool
    var planID: String? = nil
    var weeklyComparison: Bool = false
    let savings: Int?
    let pick: () -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        let copy = PlansCopy(locale: locale)
        return Button {
            pick()
        } label: {
            HStack(spacing: 12) {
                Circle().strokeBorder(selected ? Quiet.teal : Quiet.line, lineWidth: 2)
                    .frame(width: 22, height: 22)
                    .overlay { if selected { Circle().fill(Quiet.teal).frame(width: 10, height: 10) } }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(name).font(Quiet.headline)
                        if let n = savings {
                            Text(copy.text("Save \(n)%", "Ahorra un \(n) %", "\(n) % sparen",
                                           "Économisez \(n) %", "Risparmia il \(n)%", "Economize \(n)%"))
                                .font(Quiet.sans(12, .bold)).padding(.vertical, 3).padding(.horizontal, 8)
                                .foregroundStyle(Quiet.onTeal).background(Quiet.teal, in: Capsule())
                                .accessibilityHint(weeklyComparison
                                    ? copy.text("Compared with 52 weekly payments",
                                                "Frente a 52 pagos semanales", "Im Vergleich zu 52 Wochenzahlungen",
                                                "Par rapport à 52 paiements hebdomadaires",
                                                "Rispetto a 52 pagamenti settimanali",
                                                "Em relação a 52 pagamentos semanais")
                                    : copy.text("Compared with 12 monthly payments",
                                                "Frente a 12 pagos mensuales", "Im Vergleich zu 12 Monatszahlungen",
                                                "Par rapport à 12 paiements mensuels",
                                                "Rispetto a 12 pagamenti mensili",
                                                "Em relação a 12 pagamentos mensais"))
                        }
                    }
                    Text(detail).font(Quiet.sans(14.5)).lineSpacing(2).foregroundStyle(Quiet.muted)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 12).padding(.horizontal, 16).frame(minHeight: 64)
            .background(selected ? Quiet.mint : Quiet.card, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(selected ? Quiet.teal : Quiet.divider,
                                                                    lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier(planID ?? (annual ? "plan.year" : "plan.month"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

}

private struct PlansCopy {
    let locale: Locale

    func text(_ en: String, _ es: String, _ de: String,
              _ fr: String, _ it: String, _ pt: String) -> String {
        switch locale.language.languageCode?.identifier {
        case "es": return es
        case "de": return de
        case "fr": return fr
        case "it": return it
        case "pt": return pt
        default: return en
        }
    }

    var seePlans: String { text("See Pro plans", "Ver planes Pro", "Pro-Tarife ansehen",
                                "Voir les offres Pro", "Vedi i piani Pro", "Ver planos Pro") }
    var checking: String { text("Checking plans…", "Consultando planes…", "Tarife werden geprüft…",
                                "Vérification des offres…", "Verifica dei piani…", "Verificando planos…") }
    var notNow: String { text("Not now", "Ahora no", "Jetzt nicht",
                              "Plus tard", "Non ora", "Agora não") }
    var title: String {
        text("Keep this going in every chat.", "Sigue así en todos tus chats.", "Mach in jedem Chat so weiter.",
             "Dans toutes tes conversations.",
             "Continua così in ogni chat.",
             "Continue assim em todas as conversas.")
    }
    var body: String {
        text("Pro brings AI help into your keyboard: say it your way in their language, get reply ideas and a second opinion. Typing never needs Pro.",
             "Pro lleva la ayuda de IA a tu teclado: dilo a tu manera en su idioma, recibe ideas de respuesta y una segunda opinión. Para escribir no necesitas Pro.",
             "Pro bringt KI-Hilfe in deine Tastatur: sag es auf deine Art in ihrer Sprache, mit Antwortideen und einer Zweitmeinung. Zum Tippen brauchst du kein Pro.",
             "Avec Pro, l’IA t’aide depuis ton clavier à écrire dans l’autre langue à ta façon. Tu peux aussi demander des idées de réponse ou un deuxième avis. Tu peux toujours taper sans Pro.",
             "Con Pro hai l’IA nella tastiera per scrivere a modo tuo nell’altra lingua, trovare idee per rispondere o chiedere un secondo parere. Per digitare non serve Pro.",
             "O Pro traz a IA para o teclado. Escreva do seu jeito no idioma da outra pessoa, receba ideias de resposta e peça uma segunda opinião. Você pode digitar sem o Pro.")
    }
    // Free accounts already have every feature. Sell only what Pro adds.
    var freeTitle: String {
        text("Don’t stop mid-conversation.", "No te quedes a media conversación.", "Hör nicht mitten im Chat auf.",
             "Ne t’arrête pas en pleine conversation.", "Non fermarti a metà conversazione.",
             "Não pare no meio da conversa.")
    }
    var freeBody: String {
        text("Pro raises your daily limits, so you can keep translating, getting reply ideas and asking for a second opinion. Every feature stays on Free.",
             "Pro aumenta tus límites diarios para que sigas traduciendo, recibiendo ideas de respuesta y pidiendo una segunda opinión. El plan gratis conserva todas las funciones.",
             "Pro erhöht deine Tageslimits, damit du weiter übersetzen, Antwortideen bekommen und Zweitmeinungen einholen kannst. Alle Funktionen bleiben kostenlos dabei.",
             "Pro augmente tes limites quotidiennes pour continuer à traduire, à recevoir des idées de réponse et à demander un deuxième avis. Toutes les fonctions restent dans l’offre gratuite.",
             "Pro aumenta i limiti giornalieri, così puoi continuare a tradurre, ricevere idee per rispondere e chiedere un secondo parere. Il piano gratuito mantiene tutte le funzioni.",
             "O Pro aumenta seus limites diários para você continuar traduzindo, recebendo ideias de resposta e pedindo uma segunda opinião. O plano grátis mantém todos os recursos.")
    }
    var freeName: String { text("Free", "Gratis", "Gratis", "Gratuit", "Gratis", "Grátis") }
    var previews: String {
        text("Language previews", "Vistas previas de idioma", "Sprachvorschauen",
             "Aperçus linguistiques", "Anteprime linguistiche", "Prévias de idioma")
    }
    var ideas: String {
        text("Sets of reply ideas", "Tandas de ideas", "Runden mit Antwortideen",
             "Séries d’idées de réponse", "Serie di idee per rispondere", "Conjuntos de ideias de resposta")
    }
    var opinions: String {
        text("Second opinions", "Segundas opiniones", "Zweitmeinungen",
             "Deuxièmes avis", "Secondi pareri", "Segundas opiniões")
    }
    func aboutWeekly(_ price: String) -> String {
        text("About \(price) a week, billed yearly", "Unos \(price) por semana, con pago anual",
             "Etwa \(price) pro Woche, jährlich abgerechnet", "Environ \(price) par semaine, facturé à l’année",
             "Circa \(price) a settimana, con addebito annuale", "Cerca de \(price) por semana, com cobrança anual")
    }
    var cancel: String {
        text("Cancel anytime in Settings › Apple Account › Subscriptions.",
             "Cancela cuando quieras en Ajustes › Cuenta de Apple › Suscripciones.",
             "Jederzeit kündbar unter Einstellungen › Apple-Account › Abonnements.",
             "Résilie à tout moment dans Réglages › Compte Apple › Abonnements.",
             "Puoi annullare quando vuoi in Impostazioni › Apple Account › Abbonamenti.",
             "Cancele quando quiser em Ajustes › Conta Apple › Assinaturas.")
    }
    func limits(_ reset: Date) -> String {
        let time = reset.formatted(.dateTime.hour().minute().locale(locale))
        return text("Translate and Rewrite share language previews. A bilingual copy can use a preview and a set of ideas. Swiping through ideas is free. Resets at \(time).",
                    "Traducir y Pulir comparten las vistas previas. Un texto bilingüe copiado puede usar una vista previa y una tanda de ideas. Deslizar entre ideas es gratis. Se reinicia a las \(time).",
                    "Übersetzen und Polieren teilen sich die Sprachvorschauen. Ein kopierter zweisprachiger Text kann eine Vorschau und eine Runde Ideen nutzen. Durch Ideen wischen ist kostenlos. Zurückgesetzt um \(time).",
                    "Traduire et Améliorer partagent le même quota. Un message copié peut utiliser une traduction et une série d’idées. Parcourir les idées est gratuit. Renouvellement à \(time).",
                    "Traduci e Migliora usano la stessa quota. Un messaggio copiato può usare una traduzione e una serie di idee. Scorrere le idee è gratis. La quota si rinnova alle \(time).",
                    "Traduzir e Revisar usam o mesmo limite. Uma mensagem copiada pode usar uma tradução e um conjunto de ideias. Deslizar pelas ideias é grátis. O limite é renovado às \(time).")
    }

    #if NEXTBUBBLE_REVENUECAT
    struct Terms {
        let name, row, due, after, action: String
    }

    // Only the period and zero price are derived; the recurring amount is the storefront string.
    func terms(_ offer: RevenueCatSandbox.Offer, now: Date) -> Terms? {
        let price = offer.localizedPrice
        let name: String
        let rate: String
        let frequency: String
        switch offer.plan {
        case .annual:
            name = text("Yearly", "Anual", "Jährlich", "Annuel", "Annuale", "Anual")
            rate = text("\(price) a year", "\(price) al año", "\(price) pro Jahr",
                        "\(price) par an", "\(price) all’anno", "\(price) por ano")
            frequency = text("year", "año", "jedes Jahr", "an", "anno", "ano")
        case .monthly:
            name = text("Monthly", "Mensual", "Monatlich", "Mensuel", "Mensile", "Mensal")
            rate = text("\(price) a month", "\(price) al mes", "\(price) pro Monat",
                        "\(price) par mois", "\(price) al mese", "\(price) por mês")
            frequency = text("month", "mes", "jeden Monat", "mois", "mese", "mês")
        case .weekly:
            name = text("Weekly", "Semanal", "Wöchentlich", "Hebdomadaire", "Settimanale", "Semanal")
            rate = text("\(price) a week", "\(price) a la semana", "\(price) pro Woche",
                        "\(price) par semaine", "\(price) a settimana", "\(price) por semana")
            frequency = text("week", "semana", "jede Woche", "semaine", "settimana", "semana")
        }
        let calendar = Calendar(identifier: .gregorian)
        func date(_ value: Date) -> String { value.formatted(.dateTime.day().month(.abbreviated).locale(locale)) }
        func due(_ amount: String) -> String {
            text("Due today: \(amount)", "Hoy pagas: \(amount)", "Heute fällig: \(amount)",
                 "À payer aujourd’hui : \(amount)", "Da pagare oggi: \(amount)", "Hoje você paga: \(amount)")
        }
        if offer.trialDuration != nil {
            guard let interval = offer.trialPeriod, let zero = offer.trialPrice,
                  let end = calendar.date(byAdding: interval, to: now),
                  let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                                     to: calendar.startOfDay(for: end)).day, days > 0 else { return nil }
            let day = date(end)
            let duration = days == 1 ? text("1 day", "1 día", "1 Tag", "1 jour", "1 giorno", "1 dia")
                                     : text("\(days) days", "\(days) días", "\(days) Tage",
                                            "\(days) jours", "\(days) giorni", "\(days) dias")
            let row = text("\(duration) free, then \(rate)", "\(duration) gratis, luego \(rate)", "\(duration) kostenlos, dann \(rate)",
                           "\(duration) d’essai gratuit, puis \(rate)", "\(duration) di prova gratuita, poi \(rate)",
                           "\(duration) grátis, depois \(rate)")
            let after = text("On \(day) Apple charges \(price), then every \(frequency) until you cancel.",
                             "El \(day) Apple te cobra \(price) y después cada \(frequency), hasta que canceles.",
                             "Am \(day) bucht Apple \(price) ab, danach \(frequency) bis zur Kündigung.",
                             "Apple prélèvera \(price) le \(day), puis chaque \(frequency) jusqu’à résiliation.",
                             "Primo addebito Apple di \(price): \(day). Poi ogni \(frequency) fino alla disdetta.",
                             "A Apple cobrará \(price) em \(day) e depois a cada \(frequency) até você cancelar.")
            return Terms(name: name, row: row, due: due(zero), after: after,
                         action: text("Start \(days)-day free trial", "Empezar prueba gratis de \(duration)", "\(duration) kostenlos testen",
                                      "Essayer gratuitement pendant \(duration)", "Prova gratis per \(duration)", "Teste grátis por \(duration)"))
        }
        let row = offer.plan == .annual ? rate : text("\(rate), starts today", "\(rate), desde hoy", "\(rate), ab heute",
                                       "\(rate) dès aujourd’hui", "\(rate) da oggi", "\(rate) a partir de hoje")
        let nextDate: Date? = switch offer.plan {
        case .annual: calendar.date(byAdding: .year, value: 1, to: now)
        case .monthly: calendar.date(byAdding: .month, value: 1, to: now)
        case .weekly: calendar.date(byAdding: .day, value: 7, to: now)
        }
        guard let next = nextDate else { return nil }
        let day = date(next)
        let after = text("Renews on \(day), then every \(frequency) until you cancel.",
                         "Se renueva el \(day) y después cada \(frequency), hasta que canceles.",
                         "Verlängert sich am \(day), danach \(frequency) bis zur Kündigung.",
                         "Renouvellement le \(day), puis chaque \(frequency) jusqu’à résiliation.",
                         "Prossimo rinnovo: \(day). Poi ogni \(frequency) fino alla disdetta.",
                         "Renovação em \(day) e depois a cada \(frequency) até você cancelar.")
        return Terms(name: name, row: row, due: due(price), after: after,
                     action: text("Subscribe for \(rate)", "Suscribirme por \(rate)", "Für \(rate) abonnieren",
                                  "S’abonner pour \(rate)", "Abbonati a \(rate)", "Assine por \(rate)"))
    }
    #endif
}
#endif

#if NEXTBUBBLE_REVENUECAT
private struct TrialOfferSheet: View {
    let offers: [RevenueCatSandbox.Offer]
    @Binding var selectedSKU: String?
    let cancelled, confirming, changed: Bool
    let reset: Date
    // Present only while the person still has a daily free allowance.
    let free: Allowance?
    let pick, close: () -> Void
    let purchase: (RevenueCatSandbox.Offer) -> Void
    let retry, restore: () -> Void
    @State private var expanded = false
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var copy: PlansCopy { PlansCopy(locale: locale) }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    heading
                    TimelineView(.everyMinute) { context in
                        if let offer = offers.first(where: { $0.sku == selectedSKU }),
                           let terms = copy.terms(offer, now: context.date) {
                            if let free { comparison(free, offer.daily) }
                            VStack(spacing: 10) {
                                ForEach(offers, id: \.sku) { choice in
                                    if let label = copy.terms(choice, now: context.date) {
                                        option(choice, label)
                                    }
                                }
                            }
                            .accessibilityElement(children: .contain)
                            .accessibilityLabel(copy.text("Plans", "Planes", "Tarife",
                                                          "Offres", "Piani", "Planos"))
                            billing(offer, terms)
                            if free == nil { dailyLimits(offer.daily) }
                            else {
                                Text(copy.limits(reset)).font(Quiet.sans(13, relativeTo: .footnote))
                                    .foregroundStyle(Quiet.muted).lineSpacing(2).padding(.top, 14)
                            }
                        } else {
                            missingPrices
                        }
                    }
                    Spacer(minLength: 14)
                    Button(copy.notNow, action: close)
                        .buttonStyle(FirstButton(secondary: true, height: 48, size: 16))
                        .accessibilityIdentifier("subscription.offer.decline")
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 4) { links }.fixedSize(horizontal: true, vertical: false)
                        VStack(spacing: 0) { links }
                    }
                    .font(Quiet.sans(14, .semibold)).foregroundStyle(Quiet.deep)
                    .frame(maxWidth: .infinity).padding(.top, 6)
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 18)
                .frame(minHeight: geo.size.height, alignment: .top)
            }
        }
        .background(Quiet.paper.ignoresSafeArea()).foregroundStyle(Quiet.ink).buttonStyle(.plain)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(verbatim: "NextBubble Pro").font(Quiet.sans(13, .bold)).foregroundStyle(Quiet.teal)
                if !RevenueCatSandbox.isProductionBuild {
                    Text(copy.text("Sandbox · test charges", "Sandbox · cobros de prueba", "Sandbox · Testbuchungen",
                                   "Sandbox · paiements simulés", "Sandbox · pagamenti simulati", "Sandbox · cobranças simuladas"))
                        .font(Quiet.sans(11, .semibold, relativeTo: .caption))
                        .foregroundStyle(Quiet.pair(0x5E4000, 0xF3D58A)).padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Quiet.amber, in: RoundedRectangle(cornerRadius: 8))
                }
                Spacer(minLength: 0)
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Quiet.muted)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(copy.text("Close", "Cerrar", "Schließen",
                                              "Fermer", "Chiudi", "Fechar")).padding(.trailing, -10)
            }
            Text(free == nil ? copy.title : copy.freeTitle).font(Quiet.sans(29, .semibold, relativeTo: .title)).tracking(-0.725)
                .accessibilityAddTraits(.isHeader).accessibilitySortPriority(2).padding(.top, 2)
            Text(free == nil ? copy.body : copy.freeBody).font(Quiet.sans(15.5)).foregroundStyle(Quiet.muted).lineSpacing(3)
                .accessibilitySortPriority(1).padding(.top, 10)
        }.padding(.bottom, 20)
    }

    private func option(_ offer: RevenueCatSandbox.Offer, _ terms: PlansCopy.Terms) -> some View {
        let comparison = offers.first { $0.plan == .monthly } ?? offers.first { $0.plan == .weekly }
        let id = offer.plan == .annual ? "plan.year" : (offer.plan == .weekly ? "plan.week" : "plan.month")
        let weekly = offer.weeklyEquivalent(locale: locale).map { "\n" + copy.aboutWeekly($0) } ?? ""
        return PlanChoice(name: terms.name, detail: terms.row + weekly, annual: offer.plan == .annual,
                          selected: offer.sku == selectedSKU,
                          planID: id,
                          weeklyComparison: comparison?.plan == .weekly,
                          savings: comparison.flatMap { offer.annualSavingsPercent(comparedWith: $0) }) {
            selectedSKU = offer.sku
            pick()
            if UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: terms.due + ". " + terms.after)
            }
        }
    }

    @ViewBuilder private func billing(_ offer: RevenueCatSandbox.Offer, _ terms: PlansCopy.Terms) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(terms.due).font(Quiet.action)
            Text(terms.after).font(Quiet.sans(14)).foregroundStyle(Quiet.muted).lineSpacing(2)
        }
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine).accessibilityIdentifier("subscription.offer.terms")
        .padding(.top, 16)
        if cancelled {
            Text(copy.text("Cancelled. Nothing was charged.", "Cancelado. No se ha cobrado nada.",
                           "Abgebrochen. Es wurde nichts abgebucht.",
                           "Annulé. Aucun débit.", "Annullato. Nessun addebito.", "Cancelado. Nenhuma cobrança."))
                .font(Quiet.sans(14)).foregroundStyle(Quiet.deep)
                .padding(.vertical, 6).padding(.horizontal, 10)
                .background(Quiet.mint, in: RoundedRectangle(cornerRadius: 10)).padding(.top, 12)
        }
        Button { purchase(offer) } label: {
            if confirming {
                HStack {
                    Text(copy.text("Confirming with Apple", "Confirmando con Apple", "Bestätigung durch Apple",
                                   "Confirmation avec Apple", "Conferma con Apple", "Confirmando com a Apple"))
                    Image(systemName: "ellipsis").symbolEffect(.pulse, isActive: !reduceMotion)
                }
            } else { Text(terms.action) }
        }
        .buttonStyle(FirstButton()).accessibilityIdentifier("subscription.offer.buy").padding(.top, 16)
        Text(copy.cancel).font(Quiet.sans(13, relativeTo: .footnote)).foregroundStyle(Quiet.muted)
            .multilineTextAlignment(.center).lineSpacing(2).frame(maxWidth: .infinity).padding(.top, 10)
    }

    private func comparison(_ free: Allowance, _ pro: Allowance) -> some View {
        Grid(horizontalSpacing: 18, verticalSpacing: 9) {
            GridRow {
                Text(copy.text("Each day", "Cada día", "Pro Tag", "Chaque jour", "Ogni giorno", "Por dia"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(copy.freeName).foregroundStyle(Quiet.muted)
                Text(verbatim: "Pro").foregroundStyle(Quiet.deep)
            }.font(Quiet.sans(14, .bold)).accessibilityHidden(true)
            row(copy.previews, free.translation, pro.translation)
            row(copy.ideas, free.reply, pro.reply)
            row(copy.opinions, free.guidance, pro.guidance)
        }
        .monospacedDigit().padding(.vertical, 14).padding(.horizontal, 16)
        .background(Quiet.card, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .contain).accessibilityIdentifier("subscription.offer.dailyLimits")
        .padding(.bottom, 14)
    }

    private func row(_ title: String, _ free: Int, _ pro: Int) -> some View {
        GridRow {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            Text(free.formatted()).foregroundStyle(Quiet.muted)
            Text(pro.formatted()).bold().foregroundStyle(Quiet.deep)
        }
        .font(Quiet.sans(15))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(copy.freeName) \(free), Pro \(pro)")
    }

    private func dailyLimits(_ limits: Allowance) -> some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 10) {
                limit(copy.previews, limits.translation)
                limit(copy.ideas, limits.reply)
                limit(copy.opinions, limits.guidance)
                Text(copy.limits(reset)).font(Quiet.sans(13, relativeTo: .footnote)).foregroundStyle(Quiet.muted)
            }.padding(.vertical, 14).padding(.horizontal, 16)
                .background(Quiet.card, in: RoundedRectangle(cornerRadius: 18))
        } label: {
            Text(copy.text("What Pro includes each day", "Qué incluye Pro cada día", "Was Pro pro Tag enthält",
                           "Ce que Pro inclut chaque jour", "Cosa include Pro ogni giorno", "O que o Pro inclui por dia"))
                .font(Quiet.action).frame(minHeight: 44)
        }
        .tint(Quiet.ink).padding(.top, 14).accessibilityIdentifier("subscription.offer.dailyLimits")
    }

    private func limit(_ title: String, _ amount: Int) -> some View {
        HStack(spacing: 12) {
            Text(title)
            Spacer(minLength: 0)
            Text(amount.formatted()).bold().monospacedDigit().foregroundStyle(Quiet.deep)
        }.font(Quiet.text).accessibilityElement(children: .combine)
    }

    private var missingPrices: some View {
        VStack(alignment: .leading, spacing: 8) {
            if changed {
                Text(copy.text("The offer changed.", "La oferta ha cambiado.", "Das Angebot hat sich geändert.",
                               "L’offre a changé.", "L’offerta è cambiata.", "A oferta mudou."))
                    .font(Quiet.sans(17, .semibold)).accessibilityIdentifier("subscription.offer.changed")
                Text(copy.text("Review the updated plans before continuing.",
                               "Revisa los planes actualizados antes de continuar.",
                               "Prüfe die aktualisierten Tarife, bevor du fortfährst.",
                               "Vérifie les nouvelles offres avant de continuer.",
                               "Controlla i piani aggiornati prima di continuare.",
                               "Confira os planos atualizados antes de continuar."))
                    .font(Quiet.sans(14.5)).foregroundStyle(Quiet.muted)
            } else {
                Text(copy.text("Prices aren’t available right now.", "Ahora mismo no podemos mostrar precios.",
                               "Preise sind gerade nicht verfügbar.",
                               "Les prix sont indisponibles pour le moment.",
                               "I prezzi non sono disponibili al momento.",
                               "Os preços estão indisponíveis no momento.")).font(Quiet.sans(17, .semibold))
                Text(copy.text("Check your connection and try again. Typing keeps working.",
                               "Revisa tu conexión y vuelve a intentarlo. Puedes seguir escribiendo.",
                               "Prüfe deine Verbindung und versuch es noch einmal. Tippen funktioniert weiter.",
                               "Vérifie ta connexion et réessaie. Tu peux toujours taper.",
                               "Controlla la connessione e riprova. Puoi continuare a scrivere.",
                               "Confira sua conexão e tente de novo. Você pode continuar digitando."))
                    .font(Quiet.sans(14.5)).foregroundStyle(Quiet.muted)
            }
            Button(copy.text("Try again", "Reintentar", "Erneut versuchen",
                             "Réessayer", "Riprova", "Tentar novamente"), action: retry)
                .buttonStyle(FirstButton(height: 52, size: 16)).padding(.top, 6)
                .accessibilityIdentifier("subscription.offer.reload")
        }.padding(18).background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder private var links: some View {
        Button(action: restore) { Text(copy.text("Restore", "Restaurar", "Wiederherstellen",
                                                 "Restaurer", "Ripristina", "Restaurar")).padding(.horizontal, 10).frame(minHeight: 44) }
        Link(destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!) {
            Text(copy.text("Terms", "Condiciones", "Bedingungen",
                           "Conditions", "Condizioni", "Termos")).padding(.horizontal, 10).frame(minHeight: 44)
        }
        if let privacy = LiveService.privacy {
            Link(destination: privacy) {
                Text(copy.text("Privacy", "Privacidad", "Datenschutz",
                               "Confidentialité", "Privacy", "Privacidade")).padding(.horizontal, 10).frame(minHeight: 44)
            }
        }
    }
}

#endif

#if NEXTBUBBLE_BETA_PREVIEW
#if NEXTBUBBLE_REVENUECAT || NEXTBUBBLE_SALES || !NEXTBUBBLE_HOSTED
#error("The TestFlight preview is exclusive to the hosted free beta.")
#endif

/// Illustrative Spain catalogue only. Selection never starts a transaction or changes access.
struct BetaPlansPreview: View {
    static let seenKey = FirstRun.key("beta.plans.v1")
    @AppStorage(BetaPlansPreview.seenKey) private var seen = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var annual = true
    private var copy: PlansCopy { PlansCopy(locale: locale) }

    var body: some View {
        let yearly = 3999, monthly = 499
        let saving = (monthly * 12 - yearly) * 100 / (monthly * 12)
        let eur = Decimal.FormatStyle.Currency(code: "EUR", locale: locale)
        let year = (Decimal(yearly) / 100).formatted(eur)
        let equivalent = (Decimal(yearly) / 1200).formatted(eur)
        let month = (Decimal(monthly) / 100).formatted(eur)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(verbatim: "NextBubble Pro").font(Quiet.sans(13, .bold)).foregroundStyle(Quiet.teal)
                    Text(copy.text("Preview · Spain", "Vista previa · España", "Vorschau · Spanien",
                                   "Aperçu · Espagne", "Anteprima · Spagna", "Prévia · Espanha"))
                        .font(Quiet.sans(12, .semibold)).padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Quiet.amber, in: Capsule())
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").frame(width: 44, height: 44)
                    }.accessibilityLabel(copy.text("Close", "Cerrar", "Schließen",
                                                   "Fermer", "Chiudi", "Fechar"))
                }
                Text(copy.title).font(Quiet.sans(29, .semibold, relativeTo: .title)).tracking(-0.725)
                    .accessibilityAddTraits(.isHeader).padding(.top, 8)
                Text(copy.body).font(Quiet.sans(15.5)).foregroundStyle(Quiet.muted).lineSpacing(3)
                    .padding(.top, 10).padding(.bottom, 22)
                PlanChoice(name: copy.text("Yearly", "Anual", "Jährlich",
                                           "Annuel", "Annuale", "Anual"),
                           detail: copy.text("7 days free, then \(year) a year", "7 días gratis, luego \(year) al año", "7 Tage kostenlos, dann \(year) jährlich",
                                             "7 jours gratuits, puis \(year) par an",
                                             "7 giorni gratis, poi \(year) all’anno",
                                             "7 dias grátis, depois \(year) por ano"),
                           annual: true, selected: annual, savings: saving) { annual = true }
                PlanChoice(name: copy.text("Monthly", "Mensual", "Monatlich",
                                           "Mensuel", "Mensile", "Mensal"),
                           detail: copy.text("7 days free, then \(month) a month", "7 días gratis, luego \(month) al mes", "7 Tage kostenlos, dann \(month) monatlich",
                                             "7 jours gratuits, puis \(month) par mois",
                                             "7 giorni gratis, poi \(month) al mese",
                                             "7 dias grátis, depois \(month) por mês"),
                           annual: false, selected: !annual, savings: nil) { annual = false }
                    .padding(.top, 10)
                Text(annual ? copy.text("About \(equivalent) a month, billed yearly.",
                                        "Unos \(equivalent) al mes, con pago anual.",
                                        "Etwa \(equivalent) pro Monat bei jährlicher Zahlung.",
                                        "Environ \(equivalent) par mois, facturé à l’année.",
                                        "Circa \(equivalent) al mese, con addebito annuale.",
                                        "Cerca de \(equivalent) por mês, com cobrança anual.")
                            : copy.text("Billed monthly.", "Pago mensual.", "Monatliche Zahlung.",
                                        "Facturation mensuelle.", "Addebito mensile.", "Cobrança mensal."))
                    .font(Quiet.label).foregroundStyle(Quiet.deep).padding(.top, 14)
            }.padding(.horizontal, 22).padding(.vertical, 16)
                .frame(maxWidth: 570).frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                Text(copy.text("Your beta access is free. No trial starts and you won’t be charged.",
                               "La beta es gratis. No se inicia ninguna prueba ni se te cobrará.",
                               "Die Beta ist kostenlos. Kein Probeabo und keine Kosten.",
                               "La bêta est gratuite. Aucun essai ne démarre et rien ne te sera facturé.",
                               "La beta è gratuita. Non parte nessuna prova e non ti verrà addebitato nulla.",
                               "A versão beta é grátis. Nenhum teste será iniciado e você não terá cobranças."))
                    .font(Quiet.sans(15)).multilineTextAlignment(.center).foregroundStyle(Quiet.muted)
                Button(copy.text("Continue free in TestFlight", "Seguir gratis en TestFlight", "Kostenlos in TestFlight weiter",
                                 "Continuer gratuitement dans TestFlight",
                                 "Continua gratis in TestFlight",
                                 "Continuar grátis no TestFlight")) { dismiss() }
                    .buttonStyle(FirstButton()).accessibilityIdentifier("beta.continueFree")
            }.padding(20).frame(maxWidth: 570).background(Quiet.paper)
        }
        .background(Quiet.paper.ignoresSafeArea()).foregroundStyle(Quiet.ink).buttonStyle(.plain)
        // A manual visit from Account also counts, even if a pending capture
        // deferred the automatic presentation or the app is closed mid-sheet.
        .onAppear { seen = true }
        .presentationCornerRadius(26)
    }
}
#endif
