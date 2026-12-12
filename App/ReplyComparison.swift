#if !NEXTBUBBLE_HOSTED
import Foundation

enum ReplyComparison {
    enum Mode: String, CaseIterable {
        case quick = "Quick reply"
        case thinkFirst = "Think first"
    }

    struct Scenario: Identifiable {
        let id: String
        let title: String
        let review: String
        let thread: ChatThread

        init(_ id: String, _ title: String, review: String, turns: [(Turn.Speaker, String)]) {
            self.id = id
            self.title = title
            self.review = review
            var history = ChatThread()
            for (speaker, text) in turns {
                history.add(speaker, text, language: .es, deduplicate: false)
            }
            thread = history
        }
    }

    struct Drafts {
        let mode: Mode
        let coaching: Coaching
        let seconds: Double
    }

    struct Result {
        let a: Drafts
        let b: Drafts
    }

    static let scenarios: [Scenario] = [
        .init("casual", "Casual reply", review: "Look for an easy answer that fits the tone and stays short.", turns: [
            (.them, "holaa q tal"), (.me, "bien y tu"), (.them, "bien saliendo del curro por fin jaja")
        ]),
        .init("changed-plans", "Changed plans", review: "Saturday after nine is the new plan. The place is still open.", turns: [
            (.them, "¿El viernes a las ocho?"), (.me, "me va bien"),
            (.them, "al final el viernes imposible"), (.them, "el sábado a partir de las nueve sí"),
            (.me, "sabado me cuadra"), (.them, "va, por dónde quedamos?")
        ]),
        .init("boundary", "A clear boundary", review: "They are happy to chat and have declined meeting today.", turns: [
            (.me, "te apetece tomar algo hoy"), (.them, "hoy prefiero no quedar"),
            (.them, "pero sí me apetece seguir hablando por aquí")
        ]),
        .init("earlier-detail", "A detail from earlier", review: "They agreed to meet at the station’s main exit on Sunday. The latest message refers back to that.", turns: [
            (.them, "el domingo en la salida principal de la estación?"), (.me, "vale ahi"),
            (.them, "qué tal la semana"), (.me, "larga pero ya acaba"),
            (.them, "igual jaja"), (.me, "tienes planes mañana"), (.them, "comer con amigos"),
            (.me, "bien eso"), (.them, "probamos un sitio nuevo"), (.me, "de que"),
            (.them, "japonés"), (.me, "me encanta"), (.them, "también hacen ramen"),
            (.me, "entonces acierto seguro"), (.them, "si sale bien te digo"), (.me, "va"),
            (.them, "qué tal el curro hoy"), (.me, "bastante tranquilo"), (.them, "ya era hora"),
            (.me, "total"), (.them, "pude salir a caminar un rato"), (.me, "se estaba bien fuera"),
            (.them, "sí, sin viento por fin"), (.me, "mejor"), (.them, "el finde pinta igual"),
            (.me, "a ver si aguanta"), (.them, "eso espero"), (.me, "yo ya terminé por hoy"),
            (.them, "disfruta entonces"), (.me, "tu tambien"), (.them, "entonces nos vemos en el sitio que dijimos, no?")
        ])
    ]

    static func run(_ scenario: Scenario, with preferences: Preferences, first: Mode,
                    makeClient: (Preferences) -> AIClient = { AIClient(settings: $0, voice: nil, learned: []) }) async throws -> Result {
        // Keep the comparison isolated from saved chats, the voice bank, and personal prompt fields.
        var fixtureSettings = Preferences()
        fixtureSettings.apiKey = preferences.apiKey
        fixtureSettings.model = preferences.modelName
        fixtureSettings.plannerModel = preferences.plannerModelName
        let client = makeClient(fixtureSettings)
        let a = try await draft(first, scenario: scenario, client: client)
        let b = try await draft(first == .quick ? .thinkFirst : .quick, scenario: scenario, client: client)
        return Result(a: a, b: b)
    }

    private static func draft(_ mode: Mode, scenario: Scenario, client: AIClient) async throws -> Drafts {
        try Task.checkCancellation()
        let start = ContinuousClock.now
        let coaching = try await client.coaching(for: scenario.thread, language: .es, thinkFirst: mode == .thinkFirst)
        try Task.checkCancellation()
        let elapsed = start.duration(to: .now).components
        return Drafts(mode: mode, coaching: coaching,
                      seconds: Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18)
    }
}
#endif
