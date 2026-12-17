#if NEXTBUBBLE_REVENUECAT
import SwiftUI

struct PlansPractice: View {
    // Owned by the introduction, never serialized. Returning from checkout
    // must not replace the writer’s reply with the first sample.
    struct Result {
        let draft: String
        let option: Rehearsal.Option
        let example: Bool
        let spanish: Bool
        // Short-lived only. Never transfer text, AI output or a preset into learning.
        var style: DraftStyle? = nil
        var author: Vault.CaptureContext? = nil
    }
    @Binding var previous: Result?
    // Freeze the identity before typing. Polling alone leaves a gap between
    // an extension invalidating the session and the next setup refresh.
    @State private var composerOwner = try? Vault.captureContext()
    let plans: () -> Void
    let setup: () -> Void
    let restore: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage(FirstRun.key("qa.plans.practiceUsed")) private var used = false
    @State private var spanish = ((try? Vault.load().primary) ?? Preferences().primary) == .es
    @State private var sponsored = Rehearsal.Route.current() == .sponsored
    @State private var draft = ""
    @State private var usedPreset = false
    @State private var waiting = false
    @State private var started = false
    @State private var failed = false
    @State private var result: Rehearsal.Option?
    @State private var sample = false
    @State private var showingOffer = false
    @State private var details = false
    @FocusState private var focused: Bool

    private func t(_ en: String, _ es: String) -> String { spanish ? es : en }
    private var question: String { t("¿Te vienes el sábado a cenar?", "Are you coming to dinner on Saturday?") }
    private var meaning: String { t("Are you coming to dinner on Saturday?", "¿Te vienes el sábado a cenar?") }
    private var examples: [(String, String)] {
        spanish ? [("el sábado no puedo, el domingo?", "can’t sat, maybe sunday?"),
                   ("sí!! a qué hora?", "yes!! what time?"), ("quién más viene?", "who else is coming?")]
                : [("can’t sat, maybe sunday?", "No puedo el sábado, ¿quizá el domingo?"),
                   ("yes!! what time?", "¡Sí! ¿A qué hora?"), ("who else is coming?", "¿Quién más viene?")]
    }
    private var animation: Animation? { reduced ? nil : .easeOut(duration: 0.45) }

    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { area in
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            Spacer(minLength: 0)
                            conversation.padding(14)
                            if failed {
                                recovery
                            } else if result == nil && !waiting {
                                composer
                            } else if showingOffer {
                                offer.transition(reduced ? .identity : .move(edge: .bottom))
                            }
                            Color.clear.frame(height: 1).id("end")
                        }.frame(minHeight: area.size.height)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: showingOffer) {
                        if showingOffer { withAnimation(animation) { reader.scrollTo("end", anchor: .bottom) } }
                    }
                }
            }
        }
        .background(Quiet.chat.ignoresSafeArea())
        .font(Quiet.sans(16)).foregroundStyle(Quiet.ink).buttonStyle(.plain)
        .onAppear {
            guard result == nil, !waiting, !failed else { return }
            if let previous, previous.example || (previous.author != nil && previous.author == (try? Vault.captureContext())) {
                spanish = previous.spanish
                draft = previous.draft
                sample = previous.example
                result = previous.option
                showingOffer = true
            } else if used { showExample() }
        }
        .task(id: waiting) { if waiting { await translate() } }
        .task(id: result != nil) {
            guard result != nil, !showingOffer else { return }
            if !reduced { try? await Task.sleep(for: .seconds(1)) }
            guard !Task.isCancelled else { return }
            withAnimation(animation) { showingOffer = true }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(verbatim: "L").font(Quiet.sans(17, .bold)).foregroundStyle(.black)
                .frame(width: 36, height: 36).background(Tour.color(0xE8B4A0), in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(verbatim: "Lucía").font(Quiet.sans(17, .semibold))
                Text(t("Practice chat · Lucía isn’t real", "Chat de práctica · Lucía es ficticia"))
                    .font(Quiet.sans(12.5)).foregroundStyle(Quiet.muted)
            }
            Spacer()
            Text(t("PRACTICE", "PRÁCTICA")).font(Quiet.kicker).foregroundStyle(Tour.ochre)
                .padding(.horizontal, 9).padding(.vertical, 4).background(Quiet.amber, in: RoundedRectangle(cornerRadius: 9))
        }.padding(.horizontal, 16).padding(.vertical, 10).background(Quiet.paper)
            .overlay(alignment: .bottom) { Divider() }
    }

    private var conversation: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question).padding(.horizontal, 13).padding(.vertical, 9)
                .background(Quiet.bubble, in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 4, bottomTrailingRadius: 18, topTrailingRadius: 18))
            VStack(alignment: .leading, spacing: 1) {
                Text(t("MEANS", "SIGNIFICA")).font(Quiet.kicker)
                Text(meaning).font(Tour.meaning(16))
            }.foregroundStyle(Quiet.clay).padding(.horizontal, 12).padding(.vertical, 8)
                .background(Quiet.peach, in: RoundedRectangle(cornerRadius: 14))
                .padding(.trailing, 48)
            if waiting || failed || result != nil {
                Text(verbatim: draft).padding(.horizontal, 13).padding(.vertical, 9)
                    .background(Quiet.stone, in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18, bottomTrailingRadius: 4, topTrailingRadius: 18))
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 48)
            }
            if waiting { ProgressView().frame(maxWidth: .infinity, alignment: .trailing) }
            if let result {
                VStack(alignment: .leading, spacing: 6) {
                    Text(sample ? t("OFFLINE EXAMPLE", "EJEMPLO SIN CONEXIÓN") : t("IN SPANISH, YOUR WAY", "EN INGLÉS, A TU MANERA"))
                        .font(Quiet.kicker).foregroundStyle(Quiet.deep)
                    Text(verbatim: result.text).font(Quiet.sans(18, .medium))
                    if let gloss = result.meaning {
                        Text(t("Means: ", "Significa: ") + gloss).font(Tour.meaning(15)).foregroundStyle(Quiet.clay)
                    }
                }.padding(.horizontal, 14).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Quiet.card, in: RoundedRectangle(cornerRadius: 18))
                    .overlay { RoundedRectangle(cornerRadius: 18).stroke(Quiet.teal, lineWidth: 1.5) }
                    .padding(.leading, 58).transition(reduced ? .identity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(sponsored ? t("Reply in English, however you’d say it.", "Responde en español, a tu manera.")
                 : t("Choose a sample reply.", "Elige un ejemplo de respuesta.")).font(Quiet.action)
            ForEach(examples.indices, id: \.self) { i in
                let line = examples[i].0
                Button {
                    usedPreset = true
                    draft = line
                } label: {
                    Text(line).font(Quiet.text).padding(.horizontal, 12).padding(.vertical, 7)
                        .background(line == draft ? Quiet.mint : Quiet.card, in: Capsule())
                        .frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityAddTraits(line == draft ? .isSelected : [])
            }
            Text(sponsored
                 ? t("One free practice. Tap ↑ to send your reply once to our AI service for Spanish. NextBubble doesn’t save it.",
                     "Una práctica gratis. Toca ↑ para enviar tu respuesta una vez a nuestra IA y traducirla al inglés. NextBubble no la guarda.")
                 : t("Offline example. Nothing is sent.", "Ejemplo sin conexión. No se envía nada."))
                .font(Quiet.sans(12.5)).foregroundStyle(Quiet.muted)
            HStack(spacing: 8) {
                Group {
                    if sponsored {
                        TextField(t("Your reply", "Tu respuesta"), text: $draft, axis: .vertical)
                            .accessibilityIdentifier("plans.practice.reply")
                            .focused($focused).lineLimit(1...4).onChange(of: draft) { draft = String(draft.prefix(400)) }
                    } else {
                        Text(draft.isEmpty ? t("Your reply", "Tu respuesta") : draft)
                    }
                }.padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(Quiet.card, in: RoundedRectangle(cornerRadius: 22))
                Button {
                    guard !used, let composerOwner,
                          composerOwner == (try? Vault.captureContext()) else { return }
                    focused = false
                    used = true
                    if sponsored { waiting = true } else { showExample() }
                } label: {
                    Image(systemName: "arrow.up").font(.headline).frame(width: 44, height: 44)
                        .foregroundStyle(Quiet.onTeal).background(Quiet.teal, in: Circle())
                }.disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel(t("Write it in Spanish", "Escribir en inglés"))
            }
        }.padding(12).background(Quiet.paper)
    }

    private var recovery: some View {
        VStack(spacing: 12) {
            Text(t("We couldn’t translate your reply. It won’t be sent again.",
                   "No pudimos traducir tu respuesta. No se volverá a enviar."))
                .font(Quiet.text).accessibilityIdentifier("practice.unavailable")
            Button(t("Show an offline example", "Ver un ejemplo sin conexión")) { showExample() }
                .buttonStyle(FirstButton())
            Button(t("Set up without Pro", "Configurar sin Pro"), action: setup)
                .font(Quiet.action).frame(minHeight: 44)
        }.padding(16).background(Quiet.paper)
    }

    private func showExample() {
        failed = false
        let pair = examples.first { $0.0 == draft } ?? examples[0]
        withAnimation(animation) {
            waiting = false
            sample = true
            draft = pair.0
            let option = Rehearsal.Option(text: pair.1, meaning: pair.0)
            result = option
            previous = Result(draft: draft, option: option, example: true, spanish: spanish)
        }
    }

    private func translate() async {
        guard !started else { return }
        started = true
        defer { if result == nil { failed = true; waiting = false } }
        guard sponsored, Rehearsal.Route.current() == .sponsored,
              let author = composerOwner, author == (try? Vault.captureContext()) else { return }
        let options = try? await Rehearsal.generate(.translate, scene: "Dinner invitation from a friend",
            language: spanish ? .en : .es, base: spanish ? .es : .en,
            lines: [.init(mine: false, text: question)], draft: draft, cues: [],
            route: .sponsored, owner: author)
        guard !Task.isCancelled, let first = options?.first,
              (try? Vault.captureContext()) == author else { return }
        let canLearn = !usedPreset && !examples.contains { $0.0 == draft } &&
            ClipboardFilter.privateExampleIndices([draft]).isEmpty
        previous = Result(draft: draft, option: first, example: false, spanish: spanish,
                          style: canLearn ? DraftStyle.practice(draft) : nil, author: author)
        withAnimation(animation) { result = first; waiting = false }
    }

    private var offer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(t("Want this in every chat?", "¿Lo quieres en todos tus chats?"))
                .font(Quiet.sans(25, .semibold, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
            Text(t("To keep getting help like this in WhatsApp, Messages and other apps, you need Pro. Typing works without it.",
                   "Para recibir esta ayuda en WhatsApp, Mensajes y otras apps necesitas Pro. Puedes escribir sin Pro."))
                .font(Quiet.sans(15.5))
            Button { details.toggle() } label: {
                Text(t("Apple handles payment. RevenueCat checks purchases with an account ID and device details, never chat text.",
                       "Apple gestiona el pago. RevenueCat verifica las compras con un identificador de cuenta y datos del dispositivo, nunca con el texto del chat."))
                + Text(details ? t("  Hide details", "  Ocultar detalles") : t("  Details", "  Detalles")).bold()
            }.font(Quiet.caption).foregroundStyle(Quiet.muted).multilineTextAlignment(.leading).frame(minHeight: 44)
            if details {
                Text(t("Checking plans or restoring shares a random account ID linked to Apple purchases, device details, vendor ID when available, preferred languages, storefront and usage measurements. Updates can continue while the app runs after sign-out. Deletion flags your ID for separate cleanup. Records may remain.",
                       "Al consultar planes o restaurar compras se comparten un identificador aleatorio vinculado a tus compras de Apple, datos del dispositivo, el ID de proveedor si está disponible, idiomas preferidos, tienda y métricas de uso. Puede haber actualizaciones mientras la app se ejecuta tras cerrar sesión. Al borrar la cuenta, el identificador se marca para su eliminación por separado. Pueden quedar registros."))
                    .font(Quiet.caption).foregroundStyle(Quiet.muted).padding(10).background(Quiet.card, in: RoundedRectangle(cornerRadius: 14))
            }
            Button(t("See Pro plans", "Ver planes Pro"), action: plans).buttonStyle(FirstButton())
            ViewThatFits(in: .horizontal) {
                HStack { otherActions }
                VStack { otherActions }
            }
        }.padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 16)
            .background(Quiet.paper, in: UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26))
    }

    @ViewBuilder private var otherActions: some View {
        Button(t("Set up without Pro", "Configurar sin Pro"), action: setup).font(Quiet.action)
            .fixedSize(horizontal: true, vertical: false).frame(minHeight: 44)
        Spacer(minLength: 4)
        Button(t("Restore purchases", "Restaurar compras"), action: restore).font(Quiet.text)
            .foregroundStyle(Quiet.muted).fixedSize(horizontal: true, vertical: false).frame(minHeight: 44)
    }
}
#endif
