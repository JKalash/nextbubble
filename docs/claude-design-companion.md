# Claude Design brief · NextBubble after onboarding

Design a clickable iPhone prototype for the main NextBubble app after onboarding. You have the repo. Review the current experience first, then make the prototype. Leave Swift, the keyboard extension, the existing tour and the paywall project untouched. Save this as a separate Claude Design project with editable components and a developer handoff.

## The problem to solve

I type my own messages. Sometimes I want my words to land naturally in another language. Sometimes I need help deciding what to say. Most days I do that in the keyboard. Give me a reason to open the companion when I need more context, want to teach it something or need to fix a problem.

Right now it feels like three copies of iOS Settings. Home has capture instructions, a replay button and “Make it yours”. The gear repeats Your voice, Saved conversations and Replay the tour. A person's style editor and the general learning screen both say “Your voice”. Even the developer gets lost. Fix the structure before styling it.

## Read the product

- Start with App/NextBubbleApp.swift, App/ConversationCaptureView.swift, App/SettingsView.swift and Hosted/App/AccountView.swift. Trace both empty and returning states. Look at App/SetupFlow.swift, App/VoiceStudio.swift and App/SetupDetection.swift for handoffs.
- Look at the fictional screenshots in showcase/screens, the tour in docs/onboarding-prototype, docs/next-steps.md and docs/subscriptions.md. Treat this brief as the direction for the redesign. Use the hosted public product for copy. No API keys, app-specific integrations or real user conversations.
- First give me a small map of current destinations → new home, including what disappears or merges. Then actually build one opinionated, linked prototype. Challenge this structure if you can demonstrate a simpler path on the phone.

## A structure to try

Use two primary places, **Conversations** and **Voice**, and a single gear for **Settings**. Test whether a native tab bar earns its space with only two destinations. Pick the best navigation and show it consistently. Each feature has one owner. Contextual shortcuts must open the exact same destination and return to the originating screen.

**Conversations is Home.** Lead with what needs attention now. If a capture is waiting, make the actual review the hero. If setup is unfinished, one compact “Finish setup” action returns to the first missing step. If ready with no capture, let me choose a screenshot and show saved conversations below. With no saved chats, show a beautiful, tappable fictional example. Move permanent instructions and Replay into Help. Never invent unread counts or surface a private transcript on Home by default. A complete, happy user should see no checklist.

**Voice is the one place for personalisation.** Make me feel what has changed. Build the first-use state around trying a conversation. For a returning user, show an interactive example of a real supported habit, an edit they taught it or a manually added example. Tap to inspect, forget or pause. Use fictional data and honest empty states. Avoid personality scores, percentages and “we know you” claims. Put typing and edit learning here. Put “How I text Maya” inside Maya’s conversation with her form of address, examples and delete actions. Keep the distinction between forgetting a phrase and deleting a chat obvious.

**Settings handles configuration.** Group by task. Keyboard behaviour owns copies, paused drafts, selections and clear shared screenshots. Account & plan owns Sign in with Apple, live AI access, daily limits, reset time, sign out, deletion and, where available, renewal, manage and restore. Privacy & data explains what leaves the device, local counts, diagnostics and erasure. Help & setup owns keyboard troubleshooting, paste permission, optional capture shortcuts when available and replaying the tour. Remove “Make it yours”. Avoid duplicate switches. A short status with a link to the owner is enough when another screen needs it.

## Make the important journeys work

1. **A screenshot arrives before setup finishes.** Review the message sequence, tap to fix a wrong speaker, exclude a line, then use once or deliberately save. Handle expiry, discard, uncertain names and two people named Maya. Never attach a saved history without confirmation. No Photos library permission to share a screenshot. No claim to read a chat in another app. Show how to get back to the keyboard.
2. **I want to change how it writes.** Start from Voice, try a short exchange and inspect what was kept. Then open Maya from Conversations and change only how I text her. Show what happens for a brand-new user, someone with actual learning, and someone who pauses or deletes it. A useful fictional example is “I’d love to see you but I can’t promise Friday yet”. Preserve that uncertainty.
3. **I want automatic help without hunting for switches.** Show one compact variation of the existing setup permission step, keeping the rest of the tour intact. Make “Allow all” easy to choose. Explain what can go to OpenAI, what stays on the phone and which optional diagnostic providers are configured. Offer individual choices and tap-only use. Nothing starts from simply viewing the screen. Show the later path to disable just selected-text help. iOS controls Full Access and paste.
4. **I run out or lose access.** Show a low balance once, the relevant reset time, a free tester grant with end date, a signed-out state and account recovery. In a separate paid variant show subscription management and the entry point to the existing paywall project. Leave price, trial eligibility and renewal dates dynamic. The free pilot has no sales controls. Show the warning about ongoing Apple billing before deletion.

## Art direction

Make it feel like opening a conversation. Warm paper, ink, confident teal, restrained peach italic for meanings. Take the energy of the tour's Fraunces headings and Plus Jakarta Sans into the main product selectively. Keep native controls for utilitarian settings. Show me a memorable, generous first screen with an actual interaction above the fold. Use typography, space and an expressive miniature conversation to give the app character. Avoid a wall of equally weighted white cards, oversized decorative gradients, badges, fake activity charts and generic AI sparkles.

Prototype the motion too. Let the incoming bubble settle, let the user tap a speaker to see a correction move across the conversation, let an example change when I teach it a preference. Keep animations interruptible. Give Reduce Motion a simple alternative. Check small phones, large text, dark appearance, VoiceOver order and comfortable tap areas.

## Done

Deliver the linked prototype, a screen map, the removed/merged controls, exact microcopy, components and states, and a short SwiftUI handoff. Include back, cancel, error, empty, offline and returning states where meaningful. Identify new backend requirements separately. Check whether a new user can find a screenshot, teach a preference, find a saved person, disable one automation and check the plan without guessing which of several menus to open. Make it usable with one thumb.
