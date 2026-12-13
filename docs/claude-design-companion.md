# NextBubble · an open design brief

You have the project. Rethink NextBubble’s iPhone companion app from first principles, with particular attention to life after onboarding. You own the design decisions. Reconsider the entire design system if that helps, including the visual identity, typography, colour, density, language, navigation, interaction patterns, hierarchy, motion and how the different surfaces relate. Keep anything that earns its place. The existing screens, prototypes, labels and earlier suggestions about navigation are evidence of where we have been. None is a required solution.

I’m asking for your independent judgment. What should this product feel like to someone whose real attention belongs to another person? What, if anything, deserves to occupy their time inside the main app? Decide what to foreground, combine, move, remove or leave alone. Explain the tradeoffs using real moments from the product. Make your strongest answer tangible enough to experience and judge on a phone.

## What we’re trying to earn

Someone is in the middle of a conversation they care about. They know what they mean, but the language, tone or stakes make it hard to get across. They want to stay in the flow, sound natural and feel confident about what they are about to say. If they can use the keyboard without thinking about the software for most of the week, that can be a success.

The first audience we want to understand is people who text across languages regularly, initially English and Spanish in both directions. The founder often knows exactly what to write. The daily value is being understood, understanding the answer and keeping a natural voice. Some users can’t judge the language they’re sending. They need enough meaning in their own language to decide whether to trust the result. A beautiful translation that changes “maybe” to “yes” can damage a relationship.

The same product matters when everyone speaks the same language. Sometimes the problem is deciding what to say. A gentle refusal, repairing a misunderstanding or figuring out whether to push for plans can be much harder than spelling. Other days the best help is staying out of the way. A dating conversation is one real use case among family, friends, work and group chats. The personal prototype’s favourite apps, dialects and language settings are a poor guide to the breadth of the public audience.

## How we want people to feel

- **At first encounter** — “Oh, I’ve needed this.” They recognise a situation from their life before they have to learn product terminology, make an account or trust a keyboard.
- **While using it** — “I know what this means, what it’s answering and what will happen if I tap.” The user remains the author. A suggestion can be good enough to send even if they would have written a few characters differently.
- **When it gets something wrong** — “I caught that before it mattered and fixing it was easy.” Think about an incorrect speaker, an invented commitment, a private detail, a discarded draft or a message addressed to the wrong person.
- **After a few days** — “It has picked up something real about me.” There should be a believable reason to trust it a little more. Learning can be quiet. It must be possible to understand, correct, pause and forget.
- **When asked for permission or money** — “I understand why, what I get, what leaves my phone and what happens if I decline.” Trust matters more than a completed setup funnel.
- **On return to the companion** — “I know where to go, and I can get back to my conversation.” Finding a control again after a month matters as much as discovering it today.

The founder wants something warm, elegant, alive and personal. The current companion feels flat and administrative. Some of its work really is configuration, so decide where familiarity is useful and where distinctiveness or delight would actually help. We care about emotional quality, legibility and confidence under pressure. No prescribed look.

## What is confusing today

Even the developer finds the hierarchy hard to explain. Some controls are under a gear, others under “Make it yours”. “Your voice” and “Saved conversations” appear in several places. A general learning screen and the way you text one person share a title. Setup, permanent instructions, practice, real conversations, account controls and occasional troubleshooting compete for attention. Earlier versions centred translation settings and a single messaging app. The product has outgrown both. Decide whether repetition is helpful in context or evidence that the underlying structure is wrong.

People usually arrive with a job, not a feature name. They may have just shared a screenshot, want to stop one kind of automation, want to know what the app has learned, or be wondering why the keyboard stopped helping. Others may be returning out of curiosity. Consider how the right experience changes with that intent and how much you can reliably know about it.

## Product facts that affect design

- The public product is an iOS keyboard with a companion app and a share extension. People can type normally, switch keyboards, ask for help with their draft, or use ideas. The keyboard cannot read an arbitrary chat, identify the open conversation reliably or verify that a message was sent. It can insert text. The user decides whether to send it.
- A copied message is fast but can be ambiguous. A shared screenshot gives several visible turns. Text recognition happens on the phone. Captures expire after about ten minutes. People can check who said what, swap speakers, exclude text or discard a capture. Sharing a screenshot needs no blanket photo-library permission. A plain screenshot does not automatically arrive. Optional system shortcuts depend on device and configuration.
- A clear capture can make help faster when the person has allowed it. Ambiguous speakers and possible saved conversations need review. A saved history is used only after the person confirms the match. Two people can have the same name. Using something once, deliberately saving it and teaching a preference have different consequences. A private exchange used to prepare a group message deserves particular care.
- People may want a meaning, a translation of their own draft, a cleaner version, different decisions for a reply, or a second opinion. Alternatives are individual messages. A second opinion should distinguish evidence from uncertainty. Preserve the person speaking, negation, timing and commitments. Language is normally inferred. Casual spelling or code-switching can be intentional.
- Typing patterns, edits to suggestions, examples someone adds themselves, practice preferences and wording for one particular relationship have different lifetimes and scopes. Automatic learning is optional. No review queue. Local edit memory keeps up to 40 pairs for at most 90 days, including unsent edits. Typing habits are counts. Style hints and relevant manually supplied examples can accompany an AI request. Automatic edit pairs stay local. We have evidence for preferences and repeated corrections. We have not proved that three messages capture someone’s voice perfectly.
- The owner wants the easiest path to enable all the useful features together during an existing onboarding moment. This still requires a genuine choice before collection or sharing. People need to understand automatic copies, paused drafts, selections, shared screenshot text, local learning and optional diagnostics, with individual control. Signing in alone grants no sharing permission. System keyboard access and paste permission are separate iOS decisions. The app cannot always verify a system choice. The user’s existing decisions matter.
- The hosted app uses Sign in with Apple and a service that calls OpenAI. Saved chats and wording are scoped to a profile on the phone. Signing out hides them. Losing a session, going offline, an unconfirmed deletion and an exhausted allowance are different situations. The personal developer build’s API key is irrelevant to a public customer.
- The free pilot has separate daily limits for language previews, sets of replies and deeper guidance. Some testers can receive free temporary higher limits. The paid model, price, trial duration and billing provider are still being evaluated. Sales are disabled. The paid design needs to accommodate eligibility, the full renewal price and date, restoration, cancellation and deletion without obscuring ordinary tasks. Apple billing can continue after account deletion. Treat any proposed paywall as a separate design study and consider how it fits into the larger product.
- Readability on a small phone, larger text, assistive technology, reduced motion, dark appearance, one-handed use and privacy around bystanders matter. A visible private transcript can be a cost, even if it looks compelling.

## Situations to think with

These are tests of a concept, not a prescribed set of screens or routes. Use fictional material.

- “Me encantaría verte, pero todavía no sé si puedo el viernes.” I need the distinction between interest and a firm plan. I want to write my own reply. I can’t proofread the Spanish.
- “yeah 😅” makes no sense alone. The screenshot includes what came before, but one line was attributed to the wrong speaker. I also know two people with the same name.
- I want to say no without cooling things off. I wouldn’t write to my manager the way I write to someone I’ve just met. What can the product actually know?
- Yesterday I corrected something. Today I’m curious whether it learned anything. One example is too personal to keep.
- I like automatic translation but I don’t want highlighted text processed anymore. I’ve forgotten where I enabled it.
- I’ve just changed phones, the keyboard has stopped helping and I’m unsure whether I lost my plan. Another person has never signed in and just wants to understand the product.

## Onboarding belongs to this project too

Treat first launch, learning the keyboard, enabling it, making a first real request and returning a week later as one product. The earlier tour took considerable work. That gives you useful material, not an obligation to retain its structure. Decide independently what belongs before first use, what is better understood in context later, what should remain available for replay and what can disappear. You may change the tour, its order, interaction model, copy and visual language in your new design. Give each proposed change a user reason. Consistency alone does not require redrawing a working lesson.

Judge it on whether a novice can get value, understand what they have allowed, leave for iOS Settings, return without losing their place, and recognise the same actions in the actual keyboard. Consider an impatient expert, someone who skips permissions, someone with no connection and a returning user who needs to fix one broken setting. We want them to feel capable, never tested on how well they speak a foreign language. The optional fictional lessons, interactive practice, real setup checks and a subscription offer serve different purposes. A convincing rehearsal cannot prove a real permission or a successful purchase.

You have three complementary sources in this checkout. No prior chat history is required.

1. **Original Claude Design project.** Read docs/onboarding-prototype/canvas.json for the order of the 13 boards. Main.dc.html, Lesson1–5, Recap, Setup1–5 and Ready describe layout, copy and the scripted phase transitions. Read them as design source if the Claude Design runtime is unavailable. docs/onboarding-brief.md describes the earlier intent.
2. **How it has looked on a phone.** Open showcase/index.html or inspect showcase/screens directly. Compare TourWelcome.webp, TourNoor.webp, TourDraft.webp, PracticeScene.webp, PracticeTranslation.webp, SetupMode.webp, SetupSignIn.webp, SetupReady.webp, Home.webp, Voice.webp and Account.webp. Also look at the keyboard captures. This gallery uses fictional scenarios and can lag the source.
3. **What it actually does.** Trace App/QuickSetupView.swift, App/TourLesson.swift, App/LessonContent.swift, App/TourStyle.swift, App/VoiceStudio.swift, App/PracticeChat.swift, App/SetupFlow.swift, App/SetupDetection.swift and the hosted account code. When the old prototype simulates success or conflicts with current app behavior, trust the working code for capabilities. Flag any new assumptions.

Show the continuity of the experience in the prototype, including what happens if someone skips or returns halfway. Start by demonstrating how the first-use promise connects to a useful real task and a later visit. Use that to decide how much of the earlier tour needs redesigning. Keep the original project available for comparison.

## Where to look

Start with the actual running structure in App/NextBubbleApp.swift, App/SettingsView.swift, App/ConversationCaptureView.swift, App/VoiceStudio.swift, App/SetupFlow.swift and Hosted/App/AccountView.swift. Read related files as needed, including Shared/VoiceLearning.swift, Shared/Vault.swift and Hosted/App/AccountPrivacy.swift. See the fictional screenshots in showcase/screens, the earlier design project in docs/onboarding-prototype, and the product context in Product-Spec.md, docs/next-steps.md, docs/pilot-privacy.md and docs/subscriptions.md. Earlier documents can conflict. Distinguish current implementation, proposed changes and your own ideas. No need to access secrets or personal data.

## What to bring back

Show the reasoning behind your choices briefly. Then let me use your preferred design in a linked, editable Claude Design prototype. Demonstrate enough different states to tell whether the structure still works after the first visit and when something goes wrong. Make clear how it fits the keyboard, onboarding and future purchase experience. Include a compact handoff mapping existing capabilities to your decisions, with any technical assumptions or new functionality flagged. Use a new design project so we can compare. Leave the code and existing design files intact.
