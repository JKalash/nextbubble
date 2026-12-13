import Foundation

/// All conversations, replies and meanings in the tour are fictional and local.
struct LessonContent {
    enum Phase: String {
        case arrive, copy, menu, quiz, choose, typing, thinking, preview, used
        case ask, stuck, shot, share, review, guessed, opinion, browse, inserted, won

        var hasSheet: Bool { [.quiz, .share, .review, .opinion, .won].contains(self) }
    }

    struct Step {
        let percent: Int
        let headline: String
        let detail: String
        init(_ percent: Int, _ headline: String, _ detail: String = "") {
            self.percent = percent
            self.headline = headline
            self.detail = detail
        }
    }

    struct Line {
        let text: String
        let mine: Bool
        init(_ text: String, mine: Bool = false) {
            self.text = text
            self.mine = mine
        }
    }

    struct Idea {
        let text: String
        let tag: String
        let meaning: String
        init(_ text: String, tag: String = "", meaning: String = "") {
            self.text = text
            self.tag = tag
            self.meaning = meaning
        }
    }

    let title: String
    let name: String
    let context: String
    let avatar: UInt32
    let initialsInk: UInt32
    let messages: [Line]
    var meaning: String = ""
    var options: [String] = []
    var answer: Int?
    let ideas: [Idea]
    let steps: [Phase: Step]
    var afterAction: Step?
    let celebration: String
    let takeaway: String
    let advance: String

    static let tour = [
        LessonContent(
            title: "The basic move", name: "Noor",
            context: "Lina's birthday is tonight. You're exhausted.",
            avatar: 0xDCEBFA, initialsInk: 0x1F4F86,
            messages: [.init("are you still coming tonight??"), .init("lina thinks you’re bailing 😭"),
                       .init("be honest 👀")],
            ideas: [
                .init("still coming!! might be a little late but I’ll be there 🎂", tag: "Go, a bit late"),
                .init("honestly I’m wiped… one drink with lina and then I sneak off?", tag: "Meet halfway"),
                .init("not tonight, I’m so sorry 😩 I’ll take lina out this week to make it up", tag: "Kind no")
            ],
            steps: [
                .arrive: .init(8, "Noor is texting…", "Watch the conversation come in."),
                .copy: .init(15, "Step 1.", "Tap Noor’s last message, then tap Copy. That’s how you ask NextBubble for help."),
                .menu: .init(25, "Now tap Copy.", "In a real chat you press and hold the bubble."),
                .thinking: .init(40, "Reading the conversation…", "This takes about two seconds."),
                .browse: .init(55, "Three practice replies.", "Tap › to compare three ways to handle tonight. These examples don’t know your voice yet."),
                .inserted: .init(80, "It’s in your draft.", "You could edit it with the keys. Happy with it? Tap send."),
                .won: .init(100, "Nicely done.")
            ],
            afterAction: .init(55, "What would you do?", "Pick the closest idea. The exact words can change."),
            celebration: "That's the whole trick.",
            takeaway: "Your pick stays in this demo. Want replies that sound like you? After setup, open Your voice and answer Noor in your own words.",
            advance: "Next: another language"
        ),
        LessonContent(
            title: "When it’s not your language", name: "Marta",
            context: "Your flatmate Dani’s mum. You met her once.",
            avatar: 0xFCE7C8, initialsInk: 0x87561A,
            messages: [.init("¡Hola! Soy Marta, la madre de Dani 😊"), .init("Dani está de viaje hasta el martes."),
                       .init("¿Podrías regar sus plantas el sábado? Le dejo las llaves al portero 🌿")],
            meaning: "Could you water Dani’s plants on Saturday? I’ll leave the keys with the doorman.",
            options: ["Can you feed Dani’s cat on Tuesday?", "Can you water Dani’s plants on Saturday?",
                      "Can you pick up Dani’s keys from the airport?"],
            answer: 1,
            ideas: [
                .init("¡Claro, Marta! El sábado por la mañana las riego 🌿", meaning: "Of course! I’ll water them Saturday morning"),
                .init("¡Sí! ¿Cuánta agua necesitan?", meaning: "Yes! How much water do they need?"),
                .init("Este sábado no puedo, lo siento. ¿Te vale el domingo?", meaning: "I can’t this Saturday, sorry. Would Sunday work?")
            ],
            steps: [
                .arrive: .init(10, "A message in Spanish…", "Imagine you only half understand it."),
                .quiz: .init(25, "Take a guess.", "Most people get this wrong without help."),
                .copy: .init(40, "Same move as before.", "Tap Marta’s last message, then Copy."),
                .menu: .init(45, "Tap Copy."),
                .thinking: .init(55, "Translating and thinking…", "The meaning arrives first."),
                .browse: .init(70, "Read the peach line: that’s the meaning.", "Each idea shows the Spanish and what it says. Tap › to compare, then tap one."),
                .inserted: .init(90, "Only the Spanish went in.", "Tap send."),
                .won: .init(100, "Lovely.")
            ],
            celebration: "You just replied in Spanish.",
            takeaway: "The peach italic line is always what something means. Only the Spanish goes into the chat.",
            advance: "Next: say it your way"
        ),
        LessonContent(
            title: "Say it your way", name: "Marta",
            context: "Still chatting about Dani’s plants",
            avatar: 0xFCE7C8, initialsInk: 0x87561A,
            messages: [.init("¡Claro, Marta! El sábado por la mañana las riego 🌿", mine: true),
                       .init("¡Mil gracias! Eres un sol ☀️")],
            meaning: "Thanks a million! You’re a gem.",
            ideas: [
                .init("¿La grande de la ventana también necesita agua?", meaning: "does the big one by the window need water too?"),
                .init("¡Te mando una foto cuando termine!", meaning: "i’ll send you a photo when they’re done!"),
                .init("Dile a Dani que me debe un café 😄", meaning: "tell dani he owes me a coffee 😄")
            ],
            steps: [
                .choose: .init(15, "Now say something it didn’t suggest.", "Pick what you want to tell Marta. I’ll type it in English for you."),
                .typing: .init(35, "Typing in English…", "Just write normally."),
                .thinking: .init(55, "You paused.", "That’s the signal. NextBubble offers a Spanish version."),
                .preview: .init(70, "Your call.", "Use replaces your English with the Spanish. Keep mine leaves it alone."),
                .used: .init(90, "Done. And reversible.", "Try Undo if you like, or tap send."),
                .won: .init(100, "Lovely.")
            ],
            celebration: "Your words, their language.",
            takeaway: "Type in English, pause, and a Spanish version appears. Nothing changes until you tap Use, and Undo always brings yours back.",
            advance: "Next: give it context"
        ),
        LessonContent(
            title: "When one message isn’t enough", name: "Sam",
            context: "Planning a hike this weekend",
            avatar: 0xE3E0F7, initialsInk: 0x43378A,
            messages: [.init("hike saturday or sunday?", mine: true), .init("sunday’s better"),
                       .init("should I invite jake?", mine: true), .init("yeah 😅")],
            options: ["It doesn’t know what “yeah” answers", "Sam’s message is too short to read", "It only works in Spanish"],
            answer: 0,
            ideas: [.init("nice, I’ll ask him tonight 🙌"), .init("perfect, sunday + jake it is. I’ll sort the route"),
                    .init("cool! I’ll see if he can drive us")],
            steps: [
                .arrive: .init(8, "Sam replies…"),
                .copy: .init(15, "Copy Sam’s reply.", "Tap “yeah 😅”."),
                .ask: .init(25, "Hmm. Why can’t NextBubble help yet?"),
                .stuck: .init(35, "Close, but no.", "A lone “yeah” has no context. Share a screenshot so it sees the whole exchange."),
                .shot: .init(45, "Screenshot taken.", "Tap the little preview in the corner."),
                .share: .init(55, "Share → NextBubble.", "Works from any app."),
                .review: .init(65, "Quick check.", "Text is read on your phone, so mistakes can happen."),
                .browse: .init(80, "Now it knows the plan.", "Sunday, and inviting Jake. Tap an idea."),
                .inserted: .init(90, "Tap send."),
                .won: .init(100, "Brilliant.")
            ],
            afterAction: .init(35, "Exactly.", "A lone “yeah” has no context. Share a screenshot so it sees the whole exchange."),
            celebration: "More context, better replies.",
            takeaway: "One message? Copy it. A whole exchange? Screenshot, then Share → NextBubble. The screenshot is read on your phone. The image never leaves it.",
            advance: "Last one: a second opinion"
        ),
        LessonContent(
            title: "Reading between the lines", name: "Alex",
            context: "You met at a friend’s party. You asked them out.",
            avatar: 0xD9EEDC, initialsInk: 0x2E6B3A,
            messages: [.init("dinner thursday? there’s that new ramen place 🍜", mine: true),
                       .init("haha maybe!"), .init("work is insane this month tbh")],
            options: ["It’s a no", "Not now, maybe later", "It’s a yes"],
            ideas: [.init("no stress at all! ping me when things calm down 🍜"),
                    .init("totally get it. quick lunch near your office one day instead?"),
                    .init("all good! good luck with the crazy month")],
            steps: [
                .arrive: .init(10, "Alex finally replies…"),
                .ask: .init(25, "Gut check: what does Alex mean?"),
                .guessed: .init(35, "Honestly? Hard to tell.", "Any of those could be true. Let’s ask for ideas first."),
                .thinking: .init(45, "Copied. Thinking…"),
                .browse: .init(60, "Unsure which way to go?", "Tap the lightbulb for a second opinion before you choose."),
                .opinion: .init(75, "Here’s the honest read."),
                .inserted: .init(90, "Tap send."),
                .won: .init(100, "Lovely.")
            ],
            afterAction: .init(60, "Better.", "Every idea now keeps it light and leaves the door open. Pick one."),
            celebration: "A calm second opinion.",
            takeaway: "Tap the lightbulb when a message leaves you unsure. It separates what was said from what you can’t know, without guessing feelings.",
            advance: "See what you learned"
        )
    ]
}
