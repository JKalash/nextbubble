# NextBubble Pro · commercial proposal

**Decision for testing, 13 December 2026.** Keep sales closed. No store prices, entitlements, live login credentials or distribution settings changed. Build 284 is the personal app. The hosted pilot, paid sandbox and paid release are distinct.

## Purchase UI decision · 17 December

Use RevenueCat for offerings, purchasing, restoring and subscription events. Keep the existing server as authority for verified access, quotas and time-limited tester grants. Keep the companion’s SwiftUI offer for the first comparison so real account limits, checkout recovery and service verification remain visible. Apple controls the payment sheet and subscription management. The [Plans design brief](claude-design-paywall.md) describes the next design pass. If a hosted RevenueCat paywall is evaluated later, require the same verified offer, cancellation, restore and delayed-access behavior before replacing this screen.

## Trial-only hypothesis · 17 December

Compare requiring Pro for ongoing AI against a daily free allowance. Give both groups the same practice opportunity and the same verified offer terms. The proposed annual trial is 14 days for eligible users. Monthly starts paid. Returning users can have neither trial nor introductory price. Preserve ordinary typing, setup help, sign-out, deletion and restore even without an entitlement. The [design brief](claude-design-paywall.md) proposes testing the offer after one useful result, before asking for keyboard permissions. The current [QA switch](revenuecat-sandbox.md#optional-subscription-only-rehearsal) tests access and the Account offer only. It does not change the order of onboarding or activate a trial.

Decide using day-60 net proceeds less variable service costs per install. Keep a day-35 paid conversion read and compare setup completion, week-one repeat use, refunds, and support complaints about unintended charges. Include people who leave before checkout in the denominator. A high trial conversion rate among a small self-selected group can disguise lower overall revenue. Use comparable cohorts and storefronts. No text collection, new analytics opt-ins, or pricing changes are part of this rehearsal. Keep the free pilot intact while deciding.

## Daily free allowance comparison

1. Let the person try a fictional chat before installing the keyboard. Explain what live practice shares before the first request. Use the capped sponsored route only when proof and budget are configured. Keep offline practice and skipping available.
2. Finish keyboard setup and one useful action. Show the sign-in explanation when the person wants ongoing live help. Suggested copy — “Sign in with Apple to use live replies and translations. Your account keeps your daily allowance and purchases in sync. Your saved conversations stay on this iPhone.” Keep the permission to send selected text a separate choice. No subscription for typing.
3. At the end of setup, after a usable result, show one dismissible invitation in the companion. If setup is skipped or the first result fails, defer to a later companion visit after success. No surprise purchase sheet. No claim that the model has learned someone's voice in three messages. Let people start free without authorizing future charges.
4. When a particular allowance runs out, keep the draft, typing, Undo and other available tools. Show only a neutral limit and reset time when known in the keyboard. No plan, offer or purchase controls there. Offer plan choices in **Account & plan** only in the separate purchase build. See [Apple’s extension restrictions](https://developer.apple.com/support/terms/apple-developer-program-license-agreement/).
5. In **Account & plan** show signed-in status, access source, remaining counts and reset time, and the verified trial end, renewal, grace or expiry date when applicable. Distinguish cancellation with time remaining from expiry. Offer Restore, Manage subscription, privacy, terms, sign-out and deletion. Before deletion explain that Apple billing continues until cancelled, with a shortcut to manage it. Never make cancellation a prerequisite for deletion.

## First offer to test

| Plan | Proposed Spain price | Access |
| --- | --- | --- |
| Free | €0 | Daily 20 language previews, 5 sets of ideas and 1 second opinion. Keep voice learning optional and available. |
| Pro monthly | €4.99 per month | Paid immediately. Higher daily limits. |
| Pro annual | €39.99 per year | Eligible accounts get two weeks free. Otherwise display the current full offer. Higher daily limits. |

Keep both products at the same entitlement level in one group. No Family Sharing for the initial experiment. Use the current Pro defaults of 300 previews, 100 reply sets and 10 deeper reads as an initial ceiling. Measure usage before finalizing. One bilingual copy may use both a preview and a set of replies. Swiping the returned options costs nothing extra. Track the first constraint people hit and accidental consumption from auto-preview. The free **pilot** keeps its existing 40, 10 and 2. Never display “unlimited.”

The annual price saves 33.2% against 12 monthly payments. At €34.99 it saves 41.6% and needs 14.3% more annual buyers to match gross receipts. [iTranslate Keyboard in Spain](https://apps.apple.com/es/app/itranslate-teclado/id1496786122) lists €4.99 monthly and €39.99 annually among multiple products. Listed products do not establish willingness to pay.

## Why this test

The [2026 RevenueCat report](https://www.revenuecat.com/state-of-subscription-apps) gives a median day-35 download-to-paid rate of 10.7% under hard paywalls and 2.1% for freemium. For trials lasting 5–9 days the median trial-to-paid rate is 37.4%, compared with 42.5% for 17–32 days. These are different denominators and observational cohorts. Neither estimates a 14-day NextBubble trial. [RevenueCat’s trial analysis](https://www.revenuecat.com/blog/growth/7-day-trial-subscription-app) includes a 14-day test that attracted more starts but produced fewer buyers.

We want the calendar to include two weekends after setup while keeping the first charge close enough to assess early demand. The first experiment should compare the optional trial with requiring that same trial or payment to continue live AI after the successful sample. Hold timing, prices, trial length and acquisition channels constant. Keep the keyboard and offline tools available. Test duration separately after choosing access. Set cohort size and the smallest worthwhile change from a baseline before testing. Do not select a winner from a handful of friends.

Use [the trial calculator](../Evaluation/trials.html) for sensitivity only. Measure total 60-day proceeds after refunds and service costs per assigned new user, including people who never start. Report installation-to-first-use, repeated voluntary use, cancellation, refund, and support problems beside the result. Compare both price plans together. Exclude sandbox, staff and gifted accounts. Use voluntary feedback or approved aggregate instrumentation. Never use keyboard text or inferred sends. Use [the cost calculator](../Evaluation/pilot.html) with real net proceeds, including free traffic and acquisition cost. Keep taxes, fees, provider costs and support in consistent currencies.

## Billing ownership and delivery

The [separate purchase QA build](revenuecat-sandbox.md) now implements the sandbox path locally. Real store acceptance is outstanding.

- Existing [StoreKit](../Hosted/App/Billing.swift) accepts one product, suppresses introductory offers and finishes verified transactions. [Server](../Service/Apple.md) verifies with Apple. Keep this isolated until a replacement is validated. Adding a free trial in App Store Connect alone would hide the current offer.
- For a RevenueCat release use a mutually exclusive build configuration in the companion and a matching server mode. Use its SDK as the sole purchaser, restorer and transaction finisher there. Do not start the existing StoreKit listener or run its verification route in that mode. Keep the keyboard and share extension free of billing SDKs. Wait for Claude Design for the visuals. Bind the approved design to localized offering data and eligibility. Use the [full billed price, trial duration, automatic renewal, cancellation, privacy and terms](https://developer.apple.com/app-store/subscriptions/). Never infer eligibility from a local flag. Only the owner approves prices and changes them in App Store Connect.
- Preserve existing Apple identity, session checks, allowance reservation and refund logic. Use a server-issued opaque billing identifier, separate from email, Apple subject and local profile ID. Bind it after login, clear access on account switch and refresh on purchase, restore and foreground. Check ownership after every asynchronous operation. Never trust a client-supplied paid boolean. A recreated account must prove ownership again. Keep existing subscribers recoverable before retiring the legacy path.
- Have the backend authenticate [webhooks](https://www.revenuecat.com/docs/integrations/webhooks), deduplicate them, fetch current verified state and apply it in order. Refresh directly after a purchase without waiting for webhook delivery. Handle delayed delivery, cancellation, grace, billing retry, expiration, refunds, transfer, account changes and outages. Reject unknown app IDs, products and environments. A webhook needs separately approved ingress. Do not expose the private inference API to receive it.
- **Free TestFlight cohort:** keep sales compiled out and explicitly grant selected testers expiring free pilot access using a separate server grant. Do not enable a product or ask a tester to buy to get access. **Purchase QA:** use an isolated [TestFlight sandbox](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testing-subscriptions-and-in-app-purchases-in-testflight/) cohort and database. Verify actual storefront prices, one introductory offer per group, renewals, failures and restores on device. Sandbox transactions never unlock paid production. **Friends in production:** use revocable, time-bounded [promotional entitlements](https://www.revenuecat.com/docs/dashboard-and-metrics/customers-group/promotionals). RevenueCat labels grants as production events even in sandbox. Isolate tester identities and environments. Promo expiry must not revoke a separate paid entitlement.
- Before enabling purchases review provider disclosures, deletion and retention, separate keys, sandbox isolation and App Store terms. Check [RevenueCat pricing](https://www.revenuecat.com/pricing) and [Apple Small Business Program eligibility](https://developer.apple.com/app-store/small-business-program/) with the account holder. No enrollment, infrastructure or sale is authorized by this proposal.

## Granting free private pilot access

The hosted pilot grants higher daily allowances without billing. The server requires private EU ingress and sales off. Apply [schema.sql](../Service/schema.sql) followed by [runtime.sql](../Deployment/runtime.sql) before rolling out the service. The runtime can only read grants. Wait for old workers to drain before issuing access.

1. Ask the signed-in tester for **Account & plan → Tester ID** privately. It identifies this profile. Keep it out of tickets, Git, screenshots and command history.
2. Connect as owner to the verified private pilot writer using the approved operator host and TLS settings. From the repository root run `psql -X -f Deployment/pilot-access.sql` with that database selected. Enter the profile ID and 1–90 days at the prompts. This replaces any previous end time. Use 0 to revoke. An unknown profile or invalid duration leaves existing access unchanged.
3. Refresh the allowance on either device. Confirm the date and counts. The server rechecks each reservation. Prior usage, in-flight work, burst limits and global budget still count. Expiry returns the account to free limits without a charge. An administrator can remove expired rows with `DELETE FROM pilot_access WHERE expires_at <= now()`. Deleting the account removes the grant. Recovery requires fresh approval.

No public grant endpoint, purchase token, trial eligibility change or learning consent accompanies this access.
