# NextBubble · design the moment someone chooses Pro

Continue in the existing **Quiet companion, Version 2** Claude Design project. Add a separate, interactive **Plans** board and a compact implementation handoff. Preserve the existing boards. Design only the purchase journey and its immediate entry and return points. No code changes, publishing to a store, live connections or real transactions.

## Start here

Use the latest V2 phone as visual authority. Read docs/quiet-companion/README.md. The exported Plan.dc.html and System.dc.html are older explorations. Read App/QuietCompanion.swift for shipped tokens, App/CompanionHome.swift for the invitation, Hosted/App/AccountView.swift for access states, Hosted/App/SandboxPlans.swift and RevenueCatSandbox.swift for the purchase contract, and docs/subscriptions.md for the commercial hypothesis. The current QA screen is functional scaffolding. Reconsider its hierarchy and copy freely. Keep the existing product recognisable.

Choose the strongest design yourself. Compare two ideas privately, then give us **one** coherent working journey. Explain the decision in three sentences outside the phone. The user should never have to choose which flow to explore.

## Latest direction · prototype trial-only AI first

This section takes precedence over the free-tier assumptions below. We are testing a commercial idea, with no change to the actual beta. Design **one** customer journey with a trial required for ongoing AI. The current freemium build stays our comparison. Do not mix the two propositions on the customer’s screen.

- Before setup show a short, plain statement that ongoing AI requires Pro. Let people experience one useful, capped practice result in the companion before asking them to commit to a trial or change several iPhone settings. No scenario picker. A scripted example must be visibly a demo. If real AI is available, make data use clear before the first request.
- Pick up the same thought from practice. Show the annual offer with 14 days at no cost for eligible customers and the full annual charge and date afterwards. Monthly starts paid today in this prototype. People returning without trial eligibility must never see a free CTA. Use the actual storefront values in implementation.
- Make the way out clear. Dismissal returns to practice, setup help, restore and account controls. Ordinary typing stays available without an AI subscription. No perpetual cloud quota or “Stay on Free” promise in this version. Remove the Free/Pro comparison table, daily Free meters and later Home upsell. Keep Pro limits accessible. Do not insert any purchase prompt into a conversation.
- On acceptance, continue directly to the next unfinished setup action. Include a realistic recovery if setup fails after trial activation, with help and an easy way to manage the subscription. For cancellation, preserve access until verified expiry. After expiry keep typing usable and explain how to resume AI from the companion.
- Judge the design by whether someone wants to continue after one result, understands billing before tapping, and can actually use the keyboard before paying. Benchmark against the existing journey described below. Keep all design decisions outside the live beta.

## Existing freemium reference and shared requirements

Someone is writing to a person they care about, often across languages. They know what they want to say. NextBubble helps them say it naturally without leaving the chat. Other times they need ideas or a second opinion. They stay in control of Send. The value becomes obvious when the keyboard helps them keep a conversation going.

Free already does all of this. Pro gives people who use it more often **more daily capacity**. Show why that matters in a way that feels human. A useful message might be the one they need after several conversations on a busy day. A fictional example is fine. Never imply we read their entire chat, know who they are texting or know whether they sent something. Never use private text for marketing.

The feeling we want is “I use this enough that I want more.” If they leave, they should feel just as comfortable continuing for free. Avoid generic subscription art, artificial urgency, fake reviews, unsupported savings, AI model jargon, developer credits and dense feature lists. No unsupported claims about voice quality or unlimited usage.

## Prototype the actual journey

1. **First useful result.** The person has already tried the keyboard and signed in. Show a light, dismissible invitation once on their next eligible Home visit. They may have only translated something. Write copy that works for them too. Do not interrupt Maya, permissions, a pending capture, a conversation or the keyboard. Dismissing returns to the same Home. The offer remains reachable from Account.
2. **When a limit matters.** A second entry starts with one exhausted tool. In the keyboard show the neutral status and local reset time, preserve the draft and still-available actions. No selling or payment controls inside the extension. Show how the companion handles the same situation with the actual exhausted tool, the free reset and access to plans. Do not suggest the whole app has stopped working.
3. **Account → offer.** Make the plan easy to reach without hunting through settings. Before checking offers, briefly explain that RevenueCat verifies Apple purchases using an account identifier and device information, with no chat text. Make details accessible. The user actively requests offers. Do not fake the system purchase sheet or start a purchase when selecting a plan.
4. **Decide.** Let people understand the gain, the amount due and when, switch annual and monthly, decline, restore, read privacy and terms. Give the primary action one job. Do not hide the annual charge behind a monthly equivalent. Show the difference between someone eligible for a free trial and a returning customer who pays today. Keep an obvious, comfortable way back to Free. Aim for one uncluttered first viewport. Use disclosure for optional detail. Never hide price, billing interval, trial conversion, automatic renewal or how to cancel.
5. **Come back.** After verified success show a brief, graceful confirmation and the new balance. A cancelled purchase returns them safely without an error alarm. A pending purchase or delayed verification must never invite a duplicate charge. Demonstrate Restore and Manage subscription. In Account make plan, remaining usage, reset and the next relevant date legible at a glance. Cancellation can leave access until the period ends. A gifted tester must see no bill or renewal. Deleting the account does not cancel Apple billing.

## Real data and boundaries

Use simulated Spain prices of €4.99 monthly and €39.99 yearly. Eligible annual customers get 14 days free in this example. Monthly has no trial. Yearly may be suggested first when available. Clearly show what happens after the trial. Changing selection must update every related string and action together. For unknown annual eligibility omit that ambiguous offer and present a verified monthly option if available. If no verified price exists, show recovery without a buy button. Dates, currencies, eligibility, prices and periods are runtime values. Do not promise reminders.

Use an illustrative Free day of 40 language previews, 10 sets of replies and 2 second opinions. Pro gives 300, 100 and 10. A second example with Free at 20, 5 and 1 should work with no layout or copy changes. These are service values. Translation and Polish share a pool. A bilingual copy can use a preview and a set of replies. Swiping the returned ideas is free. Usage already spent today counts after upgrading. Never total these as messages. Keep the **free pilot** entirely free of purchase prompts. For purchase QA, include a compact sandbox disclosure. Keep it out of launch artwork.

RevenueCat supplies the offering, purchase and restore. Apple handles payment and subscription management. The backend verifies access, limits and gifts. Design for native SwiftUI. Mark which components depend on live account data and which could independently use RevenueCat’s remote paywall editor. No RevenueCat dashboard changes.

## Craft and delivery

Carry over Instrument Sans, warm paper, ink, green, dark mode and V2 motion. Choose composition and illustration based on what helps understanding. Reveal detail progressively. A small moment of delight after a useful result is welcome. Keep controls steady, no forced waiting. Respect Reduce Motion, VoiceOver reading order, large text and 44-point tap areas. Aim for a perceived complexity of 3/10.

Build an interactive default journey, then compact alternate states outside the phone for loading, unavailable offers, ineligible, pending approval, unverified, cancelled, trial, active, renewal off, grace, expired or refunded, gifted access and restore with no matching subscription. Make it possible to play the happy path and decline path without using board controls. No extra menus in the customer UI.

Show the key offer at 390 pt and 320 pt wide, English and natural Spanish, with a large-text stress case and a dark appearance. Check German expansion. Use fictional data only. Keep the handoff short with final copy, transitions, component tokens, dynamic fields, accessibility behavior and a map of what each tap does. Include screenshots and exportable source. Check that a stranger can tell in five seconds what stays free, what changes, what they owe next and how to leave.
