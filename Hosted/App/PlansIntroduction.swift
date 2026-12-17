#if NEXTBUBBLE_REVENUECAT
import SwiftUI
import StoreKit

/// Only exposed by an explicit internal archive. The service decides access.
struct PlansIntroduction: View {
    static var enabled: Bool {
        #if ONBOARDING_TESTS && targetEnvironment(simulator)
        return ProcessInfo.processInfo.environment["FIXTURE_TRIAL_FIRST"] == "1"
        #else
        return Bundle.main.object(forInfoDictionaryKey: "NBTrialFirst") as? String == "YES"
        #endif
    }

    let finish: () -> Void
    private enum Stage: String { case welcome, practice, signIn, plans, keyboard, verify, consent }
    @AppStorage(FirstRun.key("qa.plans.stage")) private var checkpoint = Stage.welcome
    // An interrupted checkout loses its requesting account and action. Never
    // infer a request to load offers from a stored screen (including old builds).
    @State private var checkout: Stage?
    @State private var checkoutID = UUID()

    // Old purchase tasks can finish after their view has been dismissed.
    private func duringCheckout<Value>(_ binding: Binding<Value>, _ id: UUID) -> Binding<Value> {
        Binding(get: { binding.wrappedValue }, set: { value in
            if stage == .plans, checkoutID == id { binding.wrappedValue = value }
        })
    }
    private var stage: Stage {
        get {
            if let checkout { return checkout }
            return checkpoint == .plans || checkpoint == .signIn ? .welcome : checkpoint
        }
        nonmutating set {
            if newValue == .plans || newValue == .signIn {
                checkout = newValue
            } else {
                checkout = nil
                checkpoint = newValue
            }
        }
    }
    @State private var session = LiveSession.current()
    @State private var previous: PlansPractice.Result?
    @State private var learn = false
    @State private var learningOwner: Vault.CaptureContext?
    @State private var learningIssue = false
    @State private var restore = false
    @State private var fromWelcome = false
    @State private var explainRestore = false
    @State private var busy = false
    @State private var manage = false
    @State private var successOffer: RevenueCatSandbox.Offer?
    @State private var checks = SetupDetection.current()
    @State private var opened: Date?
    @State private var example = ""
    @State private var pictures = false
    @State private var checked = false
    @State private var issue: String?
    @Environment(\.scenePhase) private var phase
    @Environment(\.locale) private var locale

    private func t(_ en: String, _ es: String) -> String {
        locale.language.languageCode?.identifier == "es" ? es : en
    }

    private func complete() {
        stage = .welcome
        finish()
    }

    private func resetForAccountChange(_ fresh: SetupDetection) {
        checkoutID = UUID()
        previous = nil
        learningOwner = nil
        learn = false
        learningIssue = false
        successOffer = nil
        example = ""
        issue = nil
        busy = false
        checked = false
        restore = false
        manage = false
        explainRestore = false
        session = LiveSession.current()
        checks = fresh
        stage = .welcome
    }

    private func verifiedLogin(_ guest: Vault.CaptureContext, _ owner: Vault.CaptureContext) {
        guard stage == .signIn, guest == checks.owner, !guest.hasLogin, owner.hasLogin,
              owner == (try? Vault.captureContext()) else { return }
        if previous?.author == guest { previous?.author = owner }
        checks = SetupDetection.current()
    }

    private func enter(_ restoring: Bool) {
        let fresh = SetupDetection.current()
        guard fresh.owner != nil, fresh.owner == checks.owner else {
            resetForAccountChange(fresh)
            return
        }
        issue = nil
        checkoutID = UUID()
        busy = false
        fromWelcome = stage == .welcome
        restore = restoring
        checked = false
        session = LiveSession.current()
        stage = session == nil ? .signIn : .plans
    }

    var body: some View {
        Group {
            switch stage {
            case .welcome: welcome
            case .practice:
                PlansPractice(previous: $previous, plans: { enter(false) }, setup: { stage = .keyboard }, restore: { enter(true) })
            case .signIn:
                FirstSignIn(checks: checks, agreement: nil, onVerifiedLogin: verifiedLogin) {
                    let fresh = SetupDetection.current()
                    guard stage == .signIn, fresh.owner != nil, fresh.owner == checks.owner else {
                        resetForAccountChange(fresh)
                        return
                    }
                    session = LiveSession.current()
                    stage = session == nil ? (fromWelcome ? .welcome : .practice) : .plans
                }
            case .plans: plans
            case .keyboard, .verify: keyboard
            case .consent:
                VStack {
                    Spacer()
                    LiveHelpPrompt(accept: enable, decline: complete)
                    if let issue { Text(issue).font(Quiet.caption) }
                }
            }
        }
        .font(Quiet.text).foregroundStyle(Quiet.ink).background(Quiet.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .manageSubscriptionsSheet(isPresented: $manage)
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                let fresh = SetupDetection.current(fieldOpened: opened)
                if fresh.owner != checks.owner {
                    resetForAccountChange(fresh)
                } else if checks != fresh { checks = fresh }
                if stage == .verify && fresh.access && fresh.switched { proceed() }
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
    }

    private var welcome: some View {
        FirstPage {
            Spacer()
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 17).fill(Color(red: 0.11, green: 0.106, blue: 0.125))
                Capsule().fill(.white).frame(width: 24, height: 15).offset(x: 13, y: 17)
                Capsule().fill(Color(red: 0.37, green: 0.76, blue: 0.66)).frame(width: 24, height: 15).offset(x: 24, y: 29)
            }.frame(width: 60, height: 60).accessibilityHidden(true).firstArrival()
            (Text(t("Say it your way.\nIn ", "Dilo a tu manera.\nEn ")) +
             Text(t("their", "su")).font(Tour.meaning(38)).foregroundColor(Quiet.teal) +
             Text(t(" language.", " idioma.")))
                .font(Quiet.sans(38, .semibold, relativeTo: .largeTitle)).tracking(-0.95)
                .padding(.vertical, 20).firstArrival(0.3)
            VStack(alignment: .leading, spacing: 6) {
                Text(t("Typing with NextBubble is free.", "Escribir con NextBubble es gratis."))
                Text(t("Ongoing AI help needs NextBubble Pro.", "Para seguir usando la IA necesitas NextBubble Pro."))
                Text(t("Try one reply first. No setup needed.", "Prueba una respuesta sin configurar nada.")).foregroundStyle(Quiet.muted)
            }.font(Quiet.sans(17)).firstArrival(0.7)
            Spacer(minLength: 30)
            Button(t("Try a reply", "Probar una respuesta")) { stage = .practice }.buttonStyle(FirstButton()).firstArrival(1.1)
            HStack {
                Button(accountText("Restore purchases")) { explainRestore = true }.frame(minHeight: 44)
                    .alert(accountText("Restore purchases"), isPresented: $explainRestore) {
                        Button(accountText("Restore purchases")) { enter(true) }
                        Button(accountText("Not now"), role: .cancel) {}
                    } message: {
                        Text(accountText("RevenueCat links Apple purchases to a random ID for your account to verify access and measure subscription activity. Checking offers or restoring also shares device details, your vendor ID when available, language preferences and storefront. No chat text is included."))
                    }
                Spacer()
                Button(t("Set up instead", "Configurar teclado")) { stage = .keyboard }.frame(minHeight: 44)
            }.font(Quiet.sans(14)).foregroundStyle(Quiet.muted).buttonStyle(.plain)
        }
    }

    @ViewBuilder private var plans: some View {
        if let current = session, current.pendingDeletion != true {
            if !checked {
                ProgressView().task { await refresh(current) }
            } else if current.account.paid && !current.account.needsPlanRefresh() {
                success(current.account)
            } else if current.account.proRequired == true && issue == nil {
                let id = checkoutID
                ScrollView {
                    SandboxPlans(current: current, session: duringCheckout($session, id),
                                 busy: duringCheckout($busy, id), manage: duringCheckout($manage, id),
                                 stale: current.account.needsPlanRefresh(), introduction: true,
                                 restoreOnEntry: restore, onDecline: {
                                     if checkoutID == id { stage = fromWelcome ? .welcome : .practice }
                                 }, onPurchased: {
                                     if stage == .plans, checkoutID == id { successOffer = $0 }
                                 })
                }.padding(22)
            } else {
                VStack(spacing: 18) {
                    Text(issue ?? t("Check your plan in Account.", "Consulta tu plan en Cuenta."))
                    if issue != nil { Button(accountText("Try again")) { checked = false } }
                    Button(t("Set up the keyboard", "Configurar teclado")) { stage = .keyboard }.buttonStyle(FirstButton())
                }.padding(24)
            }
        } else {
            Button(accountText("Not now")) { stage = .practice }
        }
    }

    private func refresh(_ current: LiveSession) async {
        issue = nil
        let response: Result<LiveSession, Error>
        do { response = .success(try await StoreAccess.refresh(current)) }
        catch { response = .failure(error) }
        guard !Task.isCancelled, stage == .plans, session?.token == current.token,
              let owner = checks.owner, owner == (try? Vault.captureContext()) else { return }
        switch response {
        case .success(let updated): session = updated
        case .failure(let error): issue = error.localizedDescription
        }
        checked = true
    }

    private func terms(_ plan: LivePlan) -> String {
        let date = plan.expiresAt.formatted(date: .abbreviated, time: .omitted)
        if plan.renews == false { return t("Ends \(date). It won’t renew.", "Finaliza el \(date). No se renovará.") }
        if plan.period == .grace { return accountText("Payment issue. Grace period ends %@.", date) }
        if plan.period == .trial {
            if let offer = successOffer, plan.renews == true, offer.plan == (plan.plan == .annual ? .annual : .monthly) {
                let rate = plan.plan == .annual ? t("a year", "al año") : t("a month", "al mes")
                return t("Free until \(date). Then Apple charges \(offer.localizedPrice) \(rate). Cancel at least 24 hours before the trial ends to avoid a charge.",
                         "Gratis hasta el \(date). Después Apple cobra \(offer.localizedPrice) \(rate). Cancela al menos 24 horas antes de que termine la prueba para evitar el cobro.")
            }
            return accountText("Trial ends %@", date)
        }
        return accountText(plan.renews == true ? "Renews %@" : "Current period ends %@", date)
    }

    private func success(_ account: LiveAccount) -> some View {
        FirstPage {
            Image(systemName: "checkmark").font(.title2.bold()).foregroundStyle(Quiet.deep)
                .frame(width: 64, height: 64).background(Quiet.mint, in: Circle()).padding(.top, 40).firstArrival()
            Text(t("Pro is on.", "Pro está activo.")).font(Quiet.title).padding(.vertical, 18)
            if let plan = account.revenueCat { Text(terms(plan)) }
            VStack(alignment: .leading, spacing: 12) {
                Text(accountText("Each day")).font(Quiet.label)
                limit(accountText("Language previews"), account.plus.translation)
                limit(t("Sets of reply ideas", "Grupos de respuestas"), account.plus.reply)
                limit(accountText("Second opinions"), account.plus.guidance)
            }.padding(16).background(Quiet.card, in: RoundedRectangle(cornerRadius: 20)).padding(.top, 20)
            if learningOwner != nil {
                Toggle(t("Learn how I text", "Aprender cómo escribo"), isOn: $learn)
                    .font(Quiet.action).tint(Quiet.teal).padding(.top, 16)
                    .accessibilityIdentifier("plans.learn")
                Text(t("Keep writing patterns and edits on this iPhone, even before sending. Style cues can guide AI. Change or erase them in How you text.",
                       "Guarda patrones de escritura y cambios en este iPhone, incluso antes de enviar. Las pistas de estilo pueden orientar a la IA. Puedes borrarlos en Cómo escribes."))
                    .font(Quiet.caption).foregroundStyle(Quiet.muted).padding(.top, 6)
                if learn, practiceSample != nil {
                    Text(t("Includes the style of your practice reply.", "Incluye el estilo de tu respuesta de práctica."))
                        .font(Quiet.caption).foregroundStyle(Quiet.deep).padding(.top, 4)
                }
                if learningIssue {
                    Text(t("Couldn’t save. Try again or turn learning off to continue.",
                           "No se pudo guardar. Vuelve a intentarlo o desactiva el aprendizaje para continuar."))
                        .font(Quiet.caption).padding(.top, 4)
                }
            }
            Spacer(minLength: 26)
            Button(t("Next: add the keyboard", "Siguiente: añadir el teclado"), action: advanceToKeyboard)
                .buttonStyle(FirstButton())
            management
        }
        .onAppear {
            guard let session, (try? StoreAccess.current(session)) != nil,
                  let owner = try? Vault.captureContext(), owner.hasLogin,
                  (try? owner.withCurrent({ try !TypingStyle.load().enabled && !EditMemory.load().enabled })) == true
            else { return }
            learningOwner = owner
        }
    }

    private var practiceSample: DraftStyle? {
        guard let previous, !previous.example, let author = previous.author,
              let learningOwner else { return nil }
        return author.hasLogin && author == learningOwner ? previous.style : nil
    }

    private func advanceToKeyboard() {
        if learn {
            guard let owner = learningOwner, let session,
                  let active = try? StoreAccess.current(session), active.account.paid,
                  !active.account.needsPlanRefresh(), active.pendingDeletion != true else {
                learningIssue = true
                return
            }
            do {
                try ActivityLearning.set(true, for: owner, samples: practiceSample.map { [$0] } ?? [])
            } catch {
                learningIssue = true
                return
            }
        }
        previous = nil
        stage = .keyboard
    }

    private func limit(_ title: String, _ value: Int) -> some View {
        HStack { Text(title); Spacer(); Text(value.formatted()).bold().foregroundStyle(Quiet.deep) }
    }

    private var management: some View {
        Button(accountText("Manage subscription")) { manage = true }
            .font(Quiet.label).frame(maxWidth: .infinity, minHeight: 44)
    }

    private func proceed() {
        if let live = LiveSession.current(), live.account.paid, !live.account.needsPlanRefresh(),
           !live.consent, live.pendingDeletion != true {
            session = live
            stage = .consent
        } else { complete() }
    }

    private func enable() {
        do {
            guard let session, let owner = checks.owner, owner.hasLogin,
                  let active = try? StoreAccess.current(session), active.account.paid,
                  !active.account.needsPlanRefresh(), active.pendingDeletion != true,
                  try Vault.captureContext() == owner else { throw TranslateIssue(LiveService.signIn) }
            try LiveHelpChoice.save(true, for: owner)
            complete()
        } catch { issue = error.localizedDescription }
    }

    private var keyboard: some View {
        FirstPage {
            VStack(alignment: .leading, spacing: 16) {
                if stage == .verify {
                    Text(t("Try the keyboard.", "Prueba el teclado.")).font(Quiet.title)
                    Text(t("Tap here, then hold 🌐 and choose NextBubble.", "Toca aquí, mantén pulsado 🌐 y elige NextBubble."))
                    TextField(t("Try typing", "Prueba a escribir"), text: $example)
                        .padding().background(Quiet.card, in: RoundedRectangle(cornerRadius: 16))
                        .background(SetupKeyboardAccess()).onAppear { opened = Date() }
                    Text(t("Can’t see it? Check both switches.", "¿No aparece? Comprueba los dos ajustes."))
                        .font(Quiet.label).padding(14).background(Quiet.amber, in: RoundedRectangle(cornerRadius: 14))
                } else {
                    Text("Add the keyboard.").font(Quiet.title)
                    Text(t("One visit to Settings. Turn on both.", "En Ajustes, activa las dos opciones."))
                }
                VStack(alignment: .leading, spacing: 18) {
                    Text(t("1   NextBubble in Keyboards", "1   NextBubble en Teclados"))
                    Text(t("2   Allow Full Access", "2   Permitir acceso total"))
                }.font(Quiet.headline).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18).background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
                Text(t("Full Access lets the keyboard paste and reach AI help.", "El acceso total permite pegar texto y usar la IA."))
                    .font(Quiet.caption).foregroundStyle(Quiet.muted)
                Button("Open Settings") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    example = ""
                    previous = nil
                    stage = .verify
                    UIApplication.shared.open(url)
                }.buttonStyle(FirstButton())
                if stage == .verify {
                    Button(t("Show me with pictures", "Ver instrucciones con imágenes")) { pictures.toggle() }
                        .buttonStyle(FirstButton(secondary: true, height: 48, size: 16))
                    if pictures {
                        SwitchExample(label: "NextBubble", delay: 0)
                        SwitchExample(label: "Allow Full Access", delay: 0.4)
                    }
                }
                if let account = session?.account, let plan = account.revenueCat, !account.needsPlanRefresh() {
                    VStack(alignment: .leading) { Text(terms(plan)); management }
                        .padding(14).background(Quiet.card, in: RoundedRectangle(cornerRadius: 20))
                }
                Button(t("Finish later", "Terminar más tarde"), action: complete)
                    .frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(Quiet.muted)
            }.padding(.top, 26)
        }
    }
}
#endif
