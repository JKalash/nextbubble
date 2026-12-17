#if NEXTBUBBLE_REVENUECAT
import SwiftUI

struct PlansPractice: View {
    // Owned by the introduction, never serialized. Returning from checkout
    // must not replace the writer’s reply with the first sample.
    struct Result {
        let draft: String
        let option: Rehearsal.Option
        let example: Bool
        let primary: ChatLanguage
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
    @Environment(\.locale) private var locale
    @State private var primary = (try? Vault.load().primary) ?? Preferences().primary
    private var target: ChatLanguage { primary == .en ? .es : .en }
    @State private var sponsored = Rehearsal.Route.current() == .sponsored
    @State private var draft = ""
    @State private var usedPreset = false
    @State private var waiting = false
    @State private var started = false
    @State private var failed = false
    @State private var result: Rehearsal.Option?
    @State private var sample = false
    @State private var showingOffer = false
    @State private var offerSettled = false
    @State private var details = false
    @FocusState private var focused: Bool

    // Keep the exercise in the reader’s language even when the interface differs.
    private func t(_ en: String, _ es: String, _ de: String, _ fr: String, _ it: String, _ pt: String,
                   in language: ChatLanguage? = nil) -> String {
        switch language ?? ChatLanguage(rawValue: locale.language.languageCode?.identifier ?? "en") ?? .en {
        case .en: en
        case .es: es
        case .de: de
        case .fr: fr
        case .it: it
        case .pt: pt
        }
    }

    private var question: String {
        target == .es ? "¿Te vienes el sábado a cenar?" : "Are you coming to dinner on Saturday?"
    }
    private var meaning: String {
        t("Are you coming to dinner on Saturday?", "¿Te vienes el sábado a cenar?",
          "Kommst du am Samstag zum Abendessen?", "Tu viens dîner samedi ?",
          "Vieni a cena sabato?", "Você vem jantar no sábado?", in: primary)
    }
    private var examples: [(String, String)] {
        let english = ["can’t sat, maybe sunday?", "yes!! what time?", "who else is coming?"]
        let spanish = ["el sábado no puedo, quizá el domingo?", "sí!! a qué hora?", "quién más viene?"]
        let replies: [String]
        switch primary {
        case .en: return Array(zip(english, spanish))
        case .es: replies = spanish
        case .de: replies = ["samstag kann ich nicht, vllt sonntag?", "ja!! um wie viel uhr?", "wer kommt noch?"]
        case .fr: replies = ["samedi je peux pas, dimanche peut-être ?", "oui !! à quelle heure ?", "qui d’autre vient ?"]
        case .it: replies = ["sabato non posso, magari domenica?", "sì!! a che ora?", "chi altro viene?"]
        case .pt: replies = ["sábado não dá, pode ser domingo?", "sim!! que horas?", "quem mais vai?"]
        }
        return Array(zip(replies, english))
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
                                // The slide exposes final accessibility coordinates before
                                // the buttons arrive there. Keep focus on the result until settled.
                                offer.accessibilityHidden(!offerSettled)
                                    .transition(reduced ? .identity : .move(edge: .bottom))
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
                primary = previous.primary
                draft = previous.draft
                sample = previous.example
                result = previous.option
                offerSettled = true
                showingOffer = true
            } else if used { showExample() }
        }
        .task(id: waiting) { if waiting { await translate() } }
        .task(id: result != nil) {
            guard result != nil, !showingOffer else { return }
            if !reduced { try? await Task.sleep(for: .seconds(1)) }
            guard !Task.isCancelled else { return }
            withAnimation(animation, completionCriteria: .removed) {
                showingOffer = true
            } completion: {
                offerSettled = true
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(verbatim: "L").font(Quiet.sans(17, .bold)).foregroundStyle(.black)
                .frame(width: 36, height: 36).background(Tour.color(0xE8B4A0), in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(verbatim: "Lucía").font(Quiet.sans(17, .semibold))
                Text(t("Practice chat · Lucía isn’t real", "Chat de práctica · Lucía es ficticia",
                    "Übungschat · Lucía ist erfunden",
                    "Conversation fictive avec Lucía",
                    "Chat di prova · Lucía è inventata",
                    "Conversa de treino · Lucía é fictícia"))
                    .font(Quiet.sans(12.5)).foregroundStyle(Quiet.muted)
            }
            Spacer()
            Text(t("PRACTICE", "PRÁCTICA",
                    "ÜBUNG",
                    "ESSAI",
                    "PROVA",
                    "TREINO")).font(Quiet.kicker).foregroundStyle(Tour.ochre)
                .padding(.horizontal, 9).padding(.vertical, 4).background(Quiet.amber, in: RoundedRectangle(cornerRadius: 9))
        }.padding(.horizontal, 16).padding(.vertical, 10).background(Quiet.paper)
            .overlay(alignment: .bottom) { Divider() }
    }

    private var conversation: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question).padding(.horizontal, 13).padding(.vertical, 9)
                .background(Quiet.bubble, in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 4, bottomTrailingRadius: 18, topTrailingRadius: 18))
            VStack(alignment: .leading, spacing: 1) {
                Text(t("MEANS", "SIGNIFICA",
                    "BEDEUTUNG",
                    "SENS",
                    "SIGNIFICATO",
                    "SIGNIFICADO")).font(Quiet.kicker)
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
                    Text(sample ? t("OFFLINE EXAMPLE", "EJEMPLO SIN CONEXIÓN",
                    "OFFLINE-BEISPIEL",
                    "EXEMPLE HORS LIGNE",
                    "ESEMPIO OFFLINE",
                    "EXEMPLO OFFLINE") : t("IN SPANISH, YOUR WAY", "EN INGLÉS, A TU MANERA",
                    "AUF ENGLISCH, IN DEINEM STIL",
                    "EN ANGLAIS, À TA FAÇON",
                    "IN INGLESE, A MODO TUO",
                    "EM INGLÊS, DO SEU JEITO", in: primary))
                        .font(Quiet.kicker).foregroundStyle(Quiet.deep)
                    Text(verbatim: result.text).font(Quiet.sans(18, .medium))
                    if let gloss = result.meaning {
                        Text(t("Means: ", "Significa: ",
                    "Bedeutet: ",
                    "Sens : ",
                    "Significa: ",
                    "Significa: ") + gloss).font(Tour.meaning(15)).foregroundStyle(Quiet.clay)
                    }
                }.padding(.horizontal, 14).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Quiet.card, in: RoundedRectangle(cornerRadius: 18))
                    .overlay { RoundedRectangle(cornerRadius: 18).stroke(Quiet.teal, lineWidth: 1.5) }
                    .padding(.leading, 58).transition(reduced ? .identity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    // Match the service's Unicode-scalar limit. Keep the whole draft editable
    // and screen it before spending the single exercise or starting attestation.
    private var draftWarning: String? {
        guard sponsored else { return nil }
        if draft.unicodeScalars.prefix(401).count > 400 {
            return t("Shorten your reply to 400 characters.", "Acorta tu respuesta a 400 caracteres.",
                     "Kürze deine Antwort auf 400 Zeichen.", "Limite ta réponse à 400 caractères.",
                     "Riduci la risposta a 400 caratteri.", "Encurte a resposta para 400 caracteres.")
        }
        let plain = draft.precomposedStringWithCompatibilityMapping
        let scan = String(plain.unicodeScalars.filter { $0.properties.generalCategory != .format })
        guard ClipboardFilter.containsPrivateValue(scan) || VoiceLearning.scrub(scan) != scan else { return nil }
        return t("Remove private details, links or codes to practise.",
                 "Quita los datos privados, enlaces o códigos para practicar.",
                 "Entferne private Angaben, Links oder Codes zum Üben.",
                 "Retire les infos privées, les liens ou les codes pour continuer.",
                 "Rimuovi dati privati, link o codici per esercitarti.",
                 "Remova dados pessoais, links ou códigos para praticar.")
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(sponsored ? t("Reply in English, however you’d say it.", "Responde en español, a tu manera.",
                    "Antworte auf Deutsch, so wie du schreibst.",
                    "Réponds en français, à ta façon.",
                    "Rispondi in italiano, a modo tuo.",
                    "Responda em português, do seu jeito.", in: primary)
                 : t("Choose a sample reply.", "Elige un ejemplo de respuesta.",
                    "Wähle eine Beispielantwort.",
                    "Choisis un exemple de réponse.",
                    "Scegli una risposta di esempio.",
                    "Escolha uma resposta de exemplo.")).font(Quiet.action)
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
                 ? t("One free try. Tap ↑ to send this reply to OpenAI for translation. Use fictional details.",
                     "Una prueba gratis. Toca ↑ para enviar tu respuesta a OpenAI y traducirla. Usa datos ficticios.",
                     "Ein Versuch gratis. Tippe auf ↑, um deine Antwort zur Übersetzung an OpenAI zu senden. Nutze erfundene Angaben.",
                     "Un essai gratuit. Touche ↑ pour envoyer ta réponse à OpenAI pour traduction. Utilise des détails fictifs.",
                     "Una prova gratuita. Tocca ↑ per inviare la risposta a OpenAI per la traduzione. Usa dati inventati.",
                     "Um teste grátis. Toque em ↑ para enviar a resposta à OpenAI para tradução. Use dados fictícios.")
                 : t("Offline example. Nothing is sent.", "Ejemplo sin conexión. No se envía nada.",
                    "Offline-Beispiel. Es wird nichts gesendet.",
                    "Exemple hors ligne. Rien n’est envoyé.",
                    "Esempio offline. Non viene inviato nulla.",
                    "Exemplo offline. Nada é enviado."))
                .font(Quiet.sans(12.5)).foregroundStyle(Quiet.muted)
            if let warning = draftWarning {
                Text(warning).font(Quiet.caption).foregroundStyle(Quiet.clay)
                    .accessibilityIdentifier("plans.practice.warning")
            }
            HStack(spacing: 8) {
                Group {
                    if sponsored {
                        TextField(t("Your reply", "Tu respuesta",
                    "Deine Antwort",
                    "Ta réponse",
                    "La tua risposta",
                    "Sua resposta"), text: $draft, axis: .vertical)
                            .accessibilityIdentifier("plans.practice.reply")
                            .focused($focused).lineLimit(1...4).onChange(of: draft) { if draft.isEmpty { usedPreset = false } }
                    } else {
                        Text(draft.isEmpty ? t("Your reply", "Tu respuesta",
                    "Deine Antwort",
                    "Ta réponse",
                    "La tua risposta",
                    "Sua resposta") : draft)
                    }
                }.padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(Quiet.card, in: RoundedRectangle(cornerRadius: 22))
                Button {
                    guard !used, draft.hasVisibleText, draftWarning == nil, let composerOwner,
                          composerOwner == (try? Vault.captureContext()) else { return }
                    focused = false
                    used = true
                    if sponsored { waiting = true } else { showExample() }
                } label: {
                    Image(systemName: "arrow.up").font(.headline).frame(width: 44, height: 44)
                        .foregroundStyle(Quiet.onTeal).background(Quiet.teal, in: Circle())
                }.disabled(!draft.hasVisibleText || draftWarning != nil)
                    .accessibilityLabel(target == .es
                        ? t("Write it in Spanish", "Escribir en español", "Auf Spanisch schreiben",
                            "Écrire en espagnol", "Scrivi in spagnolo", "Escrever em espanhol")
                        : t("Write it in English", "Escribir en inglés", "Auf Englisch schreiben",
                            "Écrire en anglais", "Scrivi in inglese", "Escrever em inglês"))
            }
        }.padding(12).background(Quiet.paper)
    }

    private var recovery: some View {
        VStack(spacing: 12) {
            Text(t("We couldn’t translate your reply. It won’t be sent again.",
                   "No pudimos traducir tu respuesta. No se volverá a enviar.",
                    "Deine Antwort konnte nicht übersetzt werden. Sie wird nicht erneut gesendet.",
                    "Impossible de traduire ta réponse. Elle ne sera pas renvoyée.",
                    "Non è stato possibile tradurre la risposta. Non verrà inviata di nuovo.",
                    "Não foi possível traduzir sua resposta. Ela não será reenviada."))
                .font(Quiet.text).accessibilityIdentifier("practice.unavailable")
            Button(t("Show an offline example", "Ver un ejemplo sin conexión",
                    "Offline-Beispiel zeigen",
                    "Voir un exemple hors ligne",
                    "Mostra un esempio offline",
                    "Ver um exemplo offline")) { showExample() }
                .buttonStyle(FirstButton())
            Button(t("Set up without Pro", "Configurar sin Pro",
                    "Ohne Pro einrichten",
                    "Configurer sans Pro",
                    "Configura senza Pro",
                    "Configurar sem Pro"), action: setup)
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
            previous = Result(draft: draft, option: option, example: true, primary: primary)
        }
    }

    private func translate() async {
        guard !started else { return }
        started = true
        defer { if result == nil { failed = true; waiting = false } }
        guard sponsored, draftWarning == nil, draft.hasVisibleText, Rehearsal.Route.current() == .sponsored,
              let author = composerOwner, author == (try? Vault.captureContext()) else { return }
        let options = try? await Rehearsal.generate(.translate, scene: "Dinner invitation from a friend",
            language: target, base: primary,
            lines: [.init(mine: false, text: question)], draft: draft, cues: [],
            route: .sponsored, owner: author)
        guard !Task.isCancelled, let first = options?.first,
              (try? Vault.captureContext()) == author else { return }
        let canLearn = !usedPreset && !examples.contains { $0.0 == draft } &&
            ClipboardFilter.privateExampleIndices([draft]).isEmpty
        previous = Result(draft: draft, option: first, example: false, primary: primary,
                          style: canLearn ? DraftStyle.practice(draft) : nil, author: author)
        withAnimation(animation) { result = first; waiting = false }
    }

    private var offer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(t("Want this in every chat?", "¿Lo quieres en todos tus chats?",
                    "Möchtest du das in jedem Chat?",
                    "Tu veux ça dans toutes tes conversations ?",
                    "Vuoi farlo in ogni chat?",
                    "Quer isso em todas as conversas?"))
                .font(Quiet.sans(25, .semibold, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
            Text(t("To keep getting help like this in WhatsApp, Messages and other apps, you need Pro. Typing works without it.",
                   "Para recibir esta ayuda en WhatsApp, Mensajes y otras apps necesitas Pro. Puedes escribir sin Pro.",
                    "Für diese Hilfe in WhatsApp, Nachrichten und anderen Apps brauchst du Pro. Tippen geht auch ohne Pro.",
                    "Pour continuer à profiter de cette aide dans WhatsApp, Messages et d’autres apps, il te faut Pro. Tu peux toujours écrire sans Pro.",
                    "Per continuare a ricevere questo aiuto su WhatsApp, Messaggi e altre app serve Pro. Puoi scrivere anche senza Pro.",
                    "Para continuar com essa ajuda no WhatsApp, no Mensagens e em outros apps, você precisa do Pro. Dá para digitar sem ele."))
                .font(Quiet.sans(15.5))
            Button { details.toggle() } label: {
                Text(t("Apple handles payment. RevenueCat checks purchases with an account ID and device details, never chat text.",
                       "Apple gestiona el pago. RevenueCat verifica las compras con un identificador de cuenta y datos del dispositivo, nunca con el texto del chat.",
                    "Apple wickelt die Zahlung ab. RevenueCat prüft Käufe anhand einer Konto-ID und Gerätedaten, nie anhand von Chattexten.",
                    "Apple gère le paiement. RevenueCat vérifie les achats avec un identifiant de compte et des données de l’appareil, jamais le contenu des conversations.",
                    "Apple gestisce il pagamento. RevenueCat verifica gli acquisti con un ID account e dati del dispositivo, mai con il testo delle chat.",
                    "A Apple processa o pagamento. A RevenueCat verifica as compras com um ID de conta e dados do dispositivo, nunca com o texto das conversas."))
                + Text(details ? t("  Hide details", "  Ocultar detalles",
                    "  Details ausblenden",
                    "  Masquer les détails",
                    "  Nascondi dettagli",
                    "  Ocultar detalhes") : t("  Details", "  Detalles",
                    "  Details",
                    "  Détails",
                    "  Dettagli",
                    "  Detalhes")).bold()
            }.font(Quiet.caption).foregroundStyle(Quiet.muted).multilineTextAlignment(.leading).frame(minHeight: 44)
            if details {
                Text(t("Checking plans or restoring shares a random account ID linked to Apple purchases, device details, vendor ID when available, preferred languages, storefront and usage measurements. Updates can continue while the app runs after sign-out. Deletion flags your ID for separate cleanup. Records may remain.",
                       "Al consultar planes o restaurar compras se comparten un identificador aleatorio vinculado a tus compras de Apple, datos del dispositivo, el ID de proveedor si está disponible, idiomas preferidos, tienda y métricas de uso. Puede haber actualizaciones mientras la app se ejecuta tras cerrar sesión. Al borrar la cuenta, el identificador se marca para su eliminación por separado. Pueden quedar registros.",
                    "Beim Abrufen der Tarife oder Wiederherstellen von Käufen werden eine zufällige Konto-ID mit Bezug zu Apple-Käufen, Gerätedaten, die Anbieter-ID (falls verfügbar), bevorzugte Sprachen, Store-Region und Nutzungsdaten geteilt. Solange die App läuft, sind auch nach dem Abmelden Aktualisierungen möglich. Beim Löschen des Kontos wird die ID zur separaten Löschung vorgemerkt. Einträge können erhalten bleiben.",
                    "Consulter les offres ou restaurer les achats partage un identifiant de compte aléatoire lié aux achats Apple, des données de l’appareil, l’identifiant du fournisseur si disponible, les langues préférées, la région de la boutique et des mesures d’utilisation. Les mises à jour peuvent continuer après déconnexion tant que l’app tourne. La suppression du compte marque l’identifiant pour un effacement distinct. Des enregistrements peuvent subsister.",
                    "Consultando i piani o ripristinando gli acquisti condividi un ID account casuale collegato agli acquisti Apple, dati del dispositivo, ID fornitore se disponibile, lingue preferite, area dello store e metriche di utilizzo. Gli aggiornamenti possono continuare dopo la disconnessione mentre l’app è in esecuzione. Eliminando l’account, l’ID viene contrassegnato per una rimozione separata. Alcuni dati potrebbero rimanere.",
                    "Ao consultar planos ou restaurar compras, você compartilha um ID de conta aleatório vinculado às compras da Apple, dados do dispositivo, ID do fornecedor quando disponível, idiomas preferidos, região da loja e métricas de uso. As atualizações podem continuar após sair da conta enquanto o app estiver em execução. Ao excluir a conta, o ID é marcado para exclusão separada. Alguns registros podem permanecer."))
                    .font(Quiet.caption).foregroundStyle(Quiet.muted).padding(10).background(Quiet.card, in: RoundedRectangle(cornerRadius: 14))
            }
            Button(t("See Pro plans", "Ver planes Pro",
                    "Pro-Tarife ansehen",
                    "Voir les offres Pro",
                    "Vedi i piani Pro",
                    "Ver planos Pro"), action: plans).buttonStyle(FirstButton())
            ViewThatFits(in: .horizontal) {
                HStack { otherActions }
                VStack { otherActions }
            }
        }.padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 16)
            .background(Quiet.paper, in: UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26))
    }

    @ViewBuilder private var otherActions: some View {
        Button(t("Set up without Pro", "Configurar sin Pro",
                    "Ohne Pro einrichten",
                    "Configurer sans Pro",
                    "Configura senza Pro",
                    "Configurar sem Pro"), action: setup).font(Quiet.action)
            .fixedSize(horizontal: true, vertical: false).frame(minHeight: 44)
        Spacer(minLength: 4)
        Button(t("Restore purchases", "Restaurar compras",
                    "Käufe wiederherstellen",
                    "Restaurer les achats",
                    "Ripristina acquisti",
                    "Restaurar compras"), action: restore).font(Quiet.text)
            .foregroundStyle(Quiet.muted).fixedSize(horizontal: true, vertical: false).frame(minHeight: 44)
    }
}
#endif
