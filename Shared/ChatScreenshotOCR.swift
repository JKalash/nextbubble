import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision
#if canImport(UIKit)
import UIKit
#endif

enum ChatScreenshotOCR {
    static let maximumImageBytes = 15 * 1024 * 1024
    private static let maximumImageDimension = 1_900

    struct TextRow {
        var text: String
        var bounds: CGRect
        var confidence: Float

        var normalized: String {
            text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                .trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        }
    }

    static func capture(from provider: NSItemProvider, shared: Bool = false) async throws -> ChatCapture {
        let capturedAt = Date()
        let types = provider.registeredTypeIdentifiers.filter { UTType($0)?.conforms(to: .image) == true }
        guard let type = types.first(where: { $0 != UTType.image.identifier }) ?? types.first else {
            throw TranslateIssue("Choose one chat screenshot.")
        }
        let data: Data = try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                do {
                    guard let url else { throw error ?? TranslateIssue("Couldn’t open that screenshot.") }
                    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard size <= maximumImageBytes else { throw TranslateIssue("Choose a screenshot under 15 MB.") }
                    continuation.resume(returning: try Data(contentsOf: url, options: .mappedIfSafe))
                } catch { continuation.resume(throwing: error) }
            }
        }
        try Task.checkCancellation()
        #if canImport(UIKit)
        // The system share sheet can send a UIImage as a binary archive with
        // only public.image. ImageIO and loadObject cannot read that file.
        // Leave decoding to the provider and never unarchive foreign data here.
        if type == UTType.image.identifier, data.count <= maximumImageBytes, data.starts(with: "bplist00".utf8) {
            let thumbnail: CGImage = try await withCheckedThrowingContinuation { continuation in
                provider.loadItem(forTypeIdentifier: type, options: nil) { object, _ in
                    guard let image = object as? UIImage, let pixels = image.cgImage,
                          accepts(width: pixels.width, height: pixels.height) else {
                        continuation.resume(throwing: TranslateIssue("This screenshot couldn’t be opened."))
                        return
                    }
                    // Draw upright at OCR resolution without encoding another full-size PNG.
                    let scale = min(1, CGFloat(maximumImageDimension) / CGFloat(max(pixels.width, pixels.height)))
                    let size = CGSize(width: max(1, (image.size.width * image.scale * scale).rounded()),
                                      height: max(1, (image.size.height * image.scale * scale).rounded()))
                    let format = UIGraphicsImageRendererFormat()
                    format.scale = 1
                    format.preferredRange = .standard
                    let thumbnail = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                        image.draw(in: CGRect(origin: .zero, size: size))
                    }
                    guard let result = thumbnail.cgImage else {
                        continuation.resume(throwing: TranslateIssue("This screenshot couldn’t be opened."))
                        return
                    }
                    continuation.resume(returning: result)
                }
            }
            try Task.checkCancellation()
            return try recognize(thumbnail, capturedAt: capturedAt, shared: shared)
        }
        #endif
        return try capture(data: data, capturedAt: capturedAt, shared: shared)
    }

    private static func accepts(width: Int, height: Int) -> Bool {
        (1...6_000).contains(width) && (1...6_000).contains(height) && width * height <= 18_000_000
    }

    static func capture(data: Data, capturedAt: Date = Date(), shared: Bool = false) throws -> ChatCapture {
        guard !data.isEmpty, data.count <= maximumImageBytes else {
            throw TranslateIssue("Choose a chat screenshot under 15 MB.")
        }
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumImageDimension
        ] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
              let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
              accepts(width: width, height: height),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions) else {
            throw TranslateIssue("This screenshot couldn’t be opened.")
        }
        return try recognize(image, capturedAt: capturedAt, shared: shared)
    }

    private static func recognize(_ image: CGImage, capturedAt: Date, shared: Bool) throws -> ChatCapture {
        let aspect = Double(image.height) / Double(image.width)

        let recognition = VNRecognizeTextRequest()
        recognition.recognitionLevel = .accurate
        recognition.automaticallyDetectsLanguage = true
        recognition.usesLanguageCorrection = false
        recognition.minimumTextHeight = 0.007
        try VNImageRequestHandler(cgImage: image, orientation: .up).perform([recognition])

        // Convert Vision's bottom-left coordinates before sorting in display order.
        let rows: [TextRow] = (recognition.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            let box = observation.boundingBox
            guard !text.isEmpty else { return nil }
            return TextRow(text: text, bounds: CGRect(x: box.minX, y: 1 - box.maxY,
                                                       width: box.width, height: box.height),
                           confidence: candidate.confidence)
        }
        return try reconstruct(rows, aspect: aspect, capturedAt: capturedAt, shared: shared)
    }

    static func reconstruct(_ observations: [TextRow], aspect: Double, capturedAt: Date,
                            shared: Bool = false) throws -> ChatCapture {
        let rows = observations.sorted { ($0.bounds.midY, $0.bounds.minX) < ($1.bounds.midY, $1.bounds.minX) }
        if shared {
            switch ChatCapture.practiceMatch(rows.map(\.text)) {
            case .complete:
                let lines = ChatCapture.practiceMessages.enumerated().map { index, text in
                    ChatCapture.Line(speaker: index == 1 ? .me : .them, text: text)
                }
                return ChatCapture(title: "A practice chat", lines: lines, capturedAt: capturedAt)
            case .incomplete:
                throw TranslateIssue("I couldn’t read all four practice messages. Scroll to the top of the practice chat and share a new screenshot with the title and all four messages visible.")
            case .unrelated:
                break
            }
        }
        let looksLikeFullPhoneScreen = (1.65...2.7).contains(aspect)
        let bodyTop = looksLikeFullPhoneScreen ? (aspect >= 1.95 ? 0.145 : 0.126) : 0
        let bodyBottom = composerTop(in: rows, fullScreen: looksLikeFullPhoneScreen, aspect: aspect)
        let visible = rows.filter { row in
            row.bounds.minY >= bodyTop && row.bounds.maxY <= bodyBottom && !isChrome(row)
        }
        var bubbles: [(row: TextRow, speaker: ChatCapture.Speaker)] = []
        for row in visible {
            let speaker = speaker(for: row)
            if let previous = bubbles.last, previous.speaker == speaker, speaker != .unknown,
               row.text != previous.row.text,
               abs(row.bounds.minX - previous.row.bounds.minX) < 0.03,
               (0...0.0045).contains(row.bounds.minY - previous.row.bounds.maxY) {
                bubbles[bubbles.count - 1].row.text += "\n" + row.text
                bubbles[bubbles.count - 1].row.bounds = previous.row.bounds.union(row.bounds)
            } else {
                bubbles.append((row, speaker))
            }
        }
        guard !bubbles.isEmpty else { throw TranslateIssue("No readable chat messages found on this screen.") }
        let lines = bubbles.map { ChatCapture.Line(speaker: $0.speaker, text: $0.row.text) }
        guard looksLikeFullPhoneScreen else { return ChatCapture(title: nil, lines: lines, capturedAt: capturedAt) }

        let title = conversationTitle(in: rows, bodyTop: bodyTop)
        let clear = shared && (title?.confidence ?? 0) >= 0.9 && lines.last?.speaker == .them &&
            lines.contains { $0.speaker == .me } && hasClearLayout(rows, visible: visible, bodyBottom: bodyBottom)
        return ChatCapture(title: title?.text, lines: lines, capturedAt: capturedAt, clearSharedScreen: clear)
    }

    /// Header names can suggest a saved chat, so don't guess between several names
    /// or use a group label, member count or unknown-sender notice as a contact.
    private static func conversationTitle(in rows: [TextRow], bodyTop: CGFloat) -> TextRow? {
        let header = rows.filter {
            (0.057..<bodyTop).contains($0.bounds.midY) && $0.text.contains(where: \.isLetter) && !isChrome($0)
        }
        // An app or inbox label is UI, even if the host left-aligns it.
        // Leave the same words alone when they appear in a message.
        let appLabels: Set<String> = [
            "messages", "inbox", "chats", "whatsapp", "instagram", "grindr", "telegram", "signal", "messenger",
            "imessage", "discord", "snapchat", "mensajes", "bandeja de entrada", "discussions",
            "boite de reception", "messaggi", "posta in arrivo", "nachrichten", "posteingang",
            "mensagens", "conversas", "caixa de entrada"
        ]
        guard !header.contains(where: { appLabels.contains($0.normalized) }) else { return nil }
        let unknown: Set<String> = [
            "unknown", "unknown sender", "unknown number", "unknown contact", "private number",
            "desconocido", "remitente desconocido", "numero desconocido", "contacto desconocido",
            "inconnu", "expediteur inconnu", "numero inconnu", "contact inconnu", "numero prive",
            "sconosciuto", "mittente sconosciuto", "numero sconosciuto", "contatto sconosciuto", "numero privato",
            "desconhecido", "remetente desconhecido", "numero desconhecido", "contato desconhecido",
            "contacto desconhecido", "numero privado", "unbekannt", "unbekannter absender",
            "unbekannte nummer", "unbekannter kontakt", "private nummer"
        ]
        for row in header {
            let text = row.normalized
            if unknown.contains(text) ||
                text.range(of: #"[,;&+]|\b(?:group|grupo|groupe|gruppo|gruppe)\b|\b\d+\s*(?:members|participants|participantes|miembros|personas|membres|personnes|partecipanti|membri|persone|membros|pessoas|mitglieder|teilnehmer|personen)\b"#,
                           options: .regularExpression) != nil { return nil }
        }
        let names = header.filter { row in
            row.bounds.minX > 0.10 && row.bounds.maxX < 0.84 &&
                !presenceLabels.contains(row.normalized) &&
                row.normalized.range(of: #"^\d.*\b(?:km|mi|ft|m|meters|metres|feet|away|metros|meter|metri)\b"#,
                                     options: .regularExpression) == nil
        }
        return names.count == 1 ? names[0] : nil
    }

    private static let presenceLabels: Set<String> = [
        "online", "typing", "en linea", "escribiendo", "en ligne", "ecrit", "en train d'ecrire",
        "en train d’ecrire", "sta scrivendo", "schreibt", "tippt", "digitando", "a escrever"
    ]

    /// Require an empty composer and a conventional exchange on both sides.
    /// Crops, notices, one-sided chats and visible keyboards stay review-only.
    /// Test each Vision row before merging so a weak continuation cannot hide.
    private static func hasClearLayout(_ rows: [TextRow], visible: [TextRow], bodyBottom: CGFloat) -> Bool {
        guard bodyBottom > 0.77, rows.contains(where: {
            abs($0.bounds.minY - 0.008 - bodyBottom) < 0.001 && $0.confidence >= 0.9 &&
                isComposerLabel($0)
        }) else { return false }
        var previousBottom: CGFloat = 0
        for row in visible {
            let box = row.bounds
            guard !isComposerLabel(row), !isTime(row),
                  row.confidence >= 0.9, box.minY >= previousBottom, box.height >= 0.01,
                  // Validate other scripts separately before inferring sides from this layout.
                  row.text.range(of: #"[\p{L}&&[^\p{Latin}]]|[\u200E\u200F\u202A-\u202E\u2066-\u2069]"#,
                                 options: .regularExpression) == nil else { return false }
            let left = box.minX <= 0.18 && box.maxX <= 0.70
            let right = box.minX >= 0.30 && box.maxX >= 0.82
            guard left || right else { return false }
            previousBottom = box.maxY
        }
        return true
    }

    private static func speaker(for row: TextRow) -> ChatCapture.Speaker {
        let box = row.bounds
        // At an image edge, Vision can read a fragment with near-perfect confidence.
        // A sender prefix also breaks the assumption of a simple two-person layout.
        guard row.confidence >= 0.23, box.minX > 0.01, box.maxX < 0.99,
              box.minY > 0.003, box.maxY < 0.997,
              row.text.range(of: #"^\p{L}[\p{L}\p{M} .’'-]{0,40}[:：]"#, options: .regularExpression) == nil
        else { return .unknown }
        if box.minX <= 0.23 && box.maxX <= 0.82 { return .them }
        if box.maxX >= 0.77 && box.minX >= 0.25 { return .me }
        return .unknown
    }

    private static let bottomKeys: Set<String> = [
        "123", "abc", "space", "return", "espacio", "intro", "retorno", "espace", "retour",
        "entree", "spazio", "invio", "leerzeichen", "leertaste", "eingabe", "espaco", "enter"
    ]
    private static let keyboardLabels: Set<String> = bottomKeys.union([
        "context", "suggest reply", "screenshot ready", "paste",
        "contexto", "sugerir respuesta", "captura lista", "pegar",
        "contexte", "proposer une reponse", "capture prete", "coller",
        "contesto", "suggerisci risposta", "screenshot pronto", "incolla",
        "kontext", "antwort vorschlagen", "screenshot bereit", "einfugen",
        "sugerir resposta", "captura pronta", "colar"
    ])

    private static func composerTop(in rows: [TextRow], fullScreen: Bool, aspect: Double) -> CGFloat {
        let lowerRows = rows.filter { $0.bounds.midY > 0.49 }
        let bottom: CGFloat = fullScreen ? 0.955 : 1
        var limit = bottom
        // At portrait phone scale the first row is ~0.17 screen widths
        // below the keyboard top. Leave another 0.15 for the composer.
        // Vision can miss the first row, so work back from any known row.
        let rowPatterns = [["qwertyuiop", "azertyuiop", "qwertzuiopu"],
                           ["asdfghjkln", "asdfghjkloa", "asdfghjklc", "qsdfghjklm"],
                           ["zxcvbnm", "yxcvbnm", "wxcvbn"]]
        func cutAtKeyboard(_ center: CGFloat, row: Int) {
            let distance = 0.32 + 0.127 * CGFloat(row)
            let inset = fullScreen ? distance / CGFloat(aspect) : 0.092
            limit = min(limit, center - inset)
        }
        for row in lowerRows {
            let label = row.normalized
            let y = row.bounds.midY
            let keys = lowerRows.filter { abs($0.bounds.midY - y) < 0.013 && $0.text.count == 1 }
                .sorted { $0.bounds.midX < $1.bounds.midX }
            let spread = (keys.last?.bounds.midX ?? 0) - (keys.first?.bounds.midX ?? 0)
            let individual = keys.count >= 6 && spread >= 0.46
            if row.bounds.width > 0.38 || individual {
                let letters = individual ? keys.map(\.normalized).joined() : label.filter(\.isLetter)
                // Match a complete or partial key row, never a sentence mentioning QWERTY.
                if letters.count >= 5,
                   let index = rowPatterns.firstIndex(where: { $0.contains(where: { $0.contains(letters) }) }) {
                    cutAtKeyboard(y, row: index)
                } else if individual {
                    cutAtKeyboard(y, row: 0)
                }
            }
            if keyboardLabels.contains(label),
               lowerRows.contains(where: { abs($0.bounds.midY - y) < 0.012 && label != $0.normalized &&
                   keyboardLabels.contains($0.normalized) }) {
                if fullScreen && y > 0.76 && bottomKeys.contains(label) {
                    cutAtKeyboard(y, row: 3)
                } else {
                    limit = min(limit, row.bounds.minY - 0.045)
                }
            }
        }
        // A placeholder is a boundary only at the end of the chat. Matching
        // text inside a bubble must not conceal a later correction or refusal.
        let hasKeyboard = limit < bottom
        if let last = lowerRows.last(where: { $0.bounds.maxY <= limit && !isChrome($0) }),
           isComposerLabel(last), last.bounds.minX < 0.35,
           // A short label flush with the chat edge might be a one-word answer.
           last.bounds.minX >= 0.12 || last.normalized.contains(" ") || last.normalized == "imessage",
           hasKeyboard || (fullScreen && last.bounds.midY > 0.83) {
            limit = min(limit, last.bounds.minY - 0.008)
        }
        return limit
    }

    private static func isComposerLabel(_ row: TextRow) -> Bool {
        // OCR often adds an ellipsis to the placeholder. A question or
        // exclamation instead suggests a real message, even near the bottom.
        let text = row.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.rangeOfCharacter(from: CharacterSet(charactersIn: "?!¿¡")) == nil else { return false }
        return composerLabels.contains(row.normalized)
    }

    private static let composerLabels: Set<String> = [
        "type a message", "send a message", "enter a message", "write a message", "imessage", "text message",
        "message", "mensaje", "escribe un mensaje", "escribi un mensaje", "escribir un mensaje",
        "enviar mensaje", "enviar un mensaje", "mensaje de texto",
        "ecrire un message", "ecrivez un message", "envoyer un message", "saisir un message",
        "messaggio", "scrivi un messaggio", "invia un messaggio", "messaggio di testo",
        "nachricht", "nachricht schreiben", "schreibe eine nachricht", "schreib eine nachricht",
        "nachricht eingeben", "nachricht senden", "textnachricht",
        "mensagem", "digite uma mensagem", "escreva uma mensagem", "escreve uma mensagem",
        "escrever uma mensagem", "enviar mensagem", "mensagem de texto"
    ]

    private static func isTime(_ row: TextRow) -> Bool {
        row.normalized.range(of: #"^\d{1,2}:\d{2}\s*(?:am|pm)?$"#, options: .regularExpression) != nil
    }

    private static let deliveryLabels: Set<String> = [
        "delivered", "read", "sent", "entregado", "enviado", "leido", "visto",
        "distribue", "remis", "envoye", "lu", "vu", "consegnato", "inviato", "letto", "visualizzato",
        "zugestellt", "gesendet", "gelesen", "entregue", "visualizado"
    ]
    private static let dayLabels: Set<String> = [
        "today", "yesterday", "hoy", "ayer", "aujourd’hui", "aujourd'hui", "hier",
        "oggi", "ieri", "heute", "gestern", "hoje", "ontem"
    ]

    private static func isChrome(_ row: TextRow) -> Bool {
        let text = row.normalized
        // A normal-sized, side-aligned time can itself be the answer.
        if isTime(row) { return row.bounds.height < 0.014 || (0.38...0.62).contains(row.bounds.midX) }
        if row.bounds.height < 0.014 && deliveryLabels.contains(text) {
            return true
        }
        guard (0.38...0.62).contains(row.bounds.midX) else { return false }
        // Preserve side-aligned day answers, including wide message bubbles.
        if dayLabels.contains(text) {
            return abs(row.bounds.midX - 0.5) <= 0.05 && row.bounds.width <= 0.4 &&
                !row.text.contains("?") && !row.text.contains("!")
        }
        return text.range(of: #"^\d{1,2}[/.-]\d{1,2}(?:[/.-]\d{2,4})?$"#,
                                         options: .regularExpression) != nil
    }
}
