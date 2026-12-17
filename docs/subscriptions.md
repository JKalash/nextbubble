# NextBubble Pro · commercial proposal

**Updated 17 December 2026.** Spain prices and both introductory offers are saved as described below. Keep sales closed. Build 284 is the personal app. The hosted pilot, paid sandbox and paid release are distinct.

## Subscription review handoff

On 17 December 2026 both [Monthly](https://appstoreconnect.apple.com/apps/6846670555/distribution/subscriptions/6846723865) and [Yearly](https://appstoreconnect.apple.com/apps/6846670555/distribution/subscriptions/6846724022) showed Prepare for Submission. Both had English (US) and Spanish (Spain) product names and descriptions. Both still showed Set Up Availability. Leave territories unselected pending launch approval.

1. With a trial-eligible account, open the paid offer using actual store data. Capture Monthly and Yearly separately before confirming a purchase. Check the selected period, trial, renewal price and any annual savings against the storefront.
2. On each product, use Review Information → Screenshot. Both slots were empty. The optional product image and the App Store marketing galleries are separate. Never upload QAOnly attachments or the free TestFlight preview.
3. Recheck status, subscription levels and group localization before requesting approval to open availability and submit. Review notes are optional. Confirm the instructions below on the actual release candidate before using them.

Build 298 predates the fix for clipped renewal terms. On a 402pt simulator the full accessibility label masked a 38.7pt text block ending in an ellipsis. The new height check failed before the fix and passed for both plans afterwards. The French practice-to-offer check passed too. Use a newer paid build for visual sign-off and verify the full renewal sentence above the action button with real store prices.

A changed offer removes the old purchase button. Retrying refreshes the account and requests current terms without replaying checkout. Simulator checks passed for a lost trial with Monthly still selected, cancellation followed by switching plans, a paid account discovered on reload, and a purchase discovered on another device during checkout. These use simulated transport. Confirm cancellation, restore and actual Apple eligibility separately in the signed sandbox.

Draft reviewer note for each product, substituting Monthly or Yearly for PLAN

> Complete the introductory practice, sign in with Apple and select PLAN on the Pro offer. Monthly and Yearly unlock the same AI features, including translation and reply suggestions. Eligible subscribers can try either plan free for seven days, once across the subscription group. The selected plan renews at the displayed price unless cancelled.

## Purchase UI decision · 17 December

Use RevenueCat for offerings, purchasing, restoring and subscription events. Keep the existing server as authority for verified access, quotas and time-limited tester grants. Keep the companion’s SwiftUI offer for the first comparison so real account limits, checkout recovery and service verification remain visible. Apple controls the payment sheet and subscription management. The [Plans design brief](claude-design-paywall.md) describes the next design pass. If a hosted RevenueCat paywall is evaluated later, require the same verified offer, cancellation, restore and delayed-access behavior before replacing this screen.

## Trial-only hypothesis · 17 December

Compare requiring Pro for ongoing AI against a daily free allowance. Give both groups the same practice opportunity and the same verified offer terms. Offer a 7-day introductory trial on both plans, redeemable once across the group. Verify eligibility on each package. Highlight annual savings against 12 monthly payments only when both current prices are comparable. Round down to the nearest whole percentage. Preserve ordinary typing, setup help, sign-out, deletion and restore even without an entitlement. The [design brief](claude-design-paywall.md) proposes testing the offer after one useful result, before asking for keyboard permissions. The [internal purchase rehearsal](revenuecat-sandbox.md#optional-subscription-only-rehearsal) has three independent controls. The signed client’s `NBTrialFirst` puts the offer after practice and Apple sign-in, before keyboard setup. The sandbox server’s `NB_QA_PRO_REQUIRED=1` requires verified access for ongoing AI. The storefront and the customer’s eligibility determine whether the trial appears. The public TestFlight preview has no checkout.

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
| Pro monthly | €4.99 per month | Eligible accounts get one week free. Otherwise display the current full offer. Higher daily limits. |
| Pro annual | €39.99 per year | Eligible accounts get one week free. Otherwise display the current full offer. Higher daily limits. |

Keep both products at the same entitlement level in one group. No Family Sharing for the initial experiment. Use the current Pro defaults of 300 previews, 100 reply sets and 10 deeper reads as an initial ceiling. Measure usage before finalizing. One bilingual copy may use both a preview and a set of replies. Swiping the returned options costs nothing extra. Track the first constraint people hit and accidental consumption from auto-preview. The free **pilot** keeps its existing 40, 10 and 2. Never display “unlimited.”

The annual price saves 33.2% against 12 monthly payments. At €34.99 it saves 41.6% and needs 14.3% more annual buyers to match gross receipts. [iTranslate Keyboard in Spain](https://apps.apple.com/es/app/itranslate-teclado/id1496786122) lists €4.99 monthly and €39.99 annually among multiple products. Listed products do not establish willingness to pay.

## Why this test

The [2026 RevenueCat report](https://www.revenuecat.com/state-of-subscription-apps) gives a median day-35 download-to-paid rate of 10.7% under hard paywalls and 2.1% for freemium. For trials lasting 5–9 days the median trial-to-paid rate is 37.4%, compared with 42.5% for 17–32 days. These are different denominators and observational cohorts. Neither estimates a 7-day NextBubble trial. [RevenueCat’s trial analysis](https://www.revenuecat.com/blog/growth/7-day-trial-subscription-app) includes a 7-day test that attracted more starts but produced fewer buyers.

One week gives a daily user a weekday and weekend opportunity to try the keyboard. This is a hypothesis pending real conversion and retention data. The first experiment should compare the optional trial with requiring that same trial or payment to continue live AI after the successful sample. Hold timing, prices, trial length and acquisition channels constant. Keep the keyboard and offline tools available. Test duration separately after choosing access. Set cohort size and the smallest worthwhile change from a baseline before testing. Do not select a winner from a handful of friends.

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

## Spain unit economics · 17 December 2026

At [21% VAT](https://sede.agenciatributaria.gob.es/Sede/iva/calculo-iva-repercutido-clientes/tipos-impositivos-iva.html) and [Apple’s standard first-year 70% proceeds](https://developer.apple.com/app-store/subscriptions/), estimate monthly proceeds as price / 1.21 × 0.70, divided by 12 for yearly. That gives €2.89 monthly or €1.93 per month on yearly. At 85% the estimates are €3.51 and €2.34. Use actual Apple financial reports and exchange rates before budgeting.

| Daily previews / reply sets / guidance | Short messages, USD per 30 days | Longer context, USD per 30 days |
|---|---:|---:|
| 30 / 5 / 1 | 0.12 | 0.24 |
| 100 / 20 / 3 | 0.39 | 0.80 |
| 300 / 100 / 10 | 1.42 | 2.82 |

Short estimates use the [fictional profile test](../Evaluation/profile-study.md) at $0.055 per thousand previews and the [earlier route comparison](release-readiness.md#why-the-pilot-uses-one-reasoning-request) at $0.179 per thousand reply sets and $1.301 per thousand Terra generations. The latter is a proxy for guidance. Longer-context assumptions are 850 input and 50 output tokens per preview, 1600 and 200 per reply set, 2000 and 300 per guidance request. [Standard rates](https://developers.openai.com/api/docs/pricing/) in USD per million input/output tokens are 0.10/0.50 for Luna and 1/5 for Terra. Include reasoning in output. The scenarios exclude cached discounts and regional premiums. They are neither observed user averages nor worst cases.

At 100/20/3 short requests per day, seven days costs $0.091 per trial or $909 for 10,000 trials. At 25% conversion this adds about $0.36 per first payment across the cohort. Hosting, payment tooling, support, refunds, sponsored practice and failed or repeated requests are additional. Track total provider spend including failed work per paid user and per trial cohort without message content. Do not promise unlimited use.
