# Diagnostics and AI evaluation

Sentry, TelemetryDeck and Promptfoo are integrated. Missing client identifiers leave remote reporting inactive. No accounts or dashboards are created by the build. Both user-facing sharing switches default off under Settings → Privacy and data. Enabling local reply measurements does not enable remote sharing.

## Configure a build

Create a Sentry Apple project and a TelemetryDeck app. Set these build settings in the ignored `Config/LocalSigning.xcconfig`, or pass them to `xcodebuild`:

```xcconfig
// The empty variable preserves // inside an xcconfig URL.
NEXTBUBBLE_SENTRY_DSN = https:/$()/PUBLIC_KEY@YOUR_ORG.ingest.de.sentry.io/PROJECT_ID
NEXTBUBBLE_TELEMETRYDECK_APP_ID = YOUR_APP_UUID
NEXTBUBBLE_TELEMETRYDECK_NAMESPACE = YOUR_ORGANIZATION_NAMESPACE
// Defaults to test events. Set YES only for a production analytics build.
NEXTBUBBLE_TELEMETRYDECK_PRODUCTION = NO
```

The namespace is optional: without one, the client uses the supported v2 endpoint; setting it selects v3. The DSN, app UUID and namespace are public client identifiers. Do not put Sentry auth tokens or OpenAI keys in an app build setting. Both personal and hosted builds inherit the integration through `project.yml`. Sentry is pinned to 9.37.0 and linked only into the companion app. The keyboard and share extension have no telemetry SDK or remote analytics transport.

Sentry starts only with a configured HTTPS DSN and crash-sharing consent. It retains native crash stacks for symbolication, removes exception descriptions and arbitrary event context, and disables replay, screenshots, view hierarchy, breadcrumbs, network capture, automatic tracing, logs and metrics. Turning it off closes the SDK and clears its dedicated local cache. Previously sent reports remain in Sentry. Sentry may derive coarse location from the connection even though the app clears user fields. Configure the project region, retention and server-side IP/location scrubbing in Sentry. Upload each release's dSYMs with Sentry's tooling using an operator credential outside the app; otherwise reports may lack readable symbols.

TelemetryDeck uses its documented ingestion API directly (v3 with a namespace, v2 otherwise), avoiding automatic SDK metadata and persisted retry queues. It sends fixed event names, event time, app ID, test-mode flag and a hash of a random installation-specific analytics identifier. It sends no account identifier, device fingerprint, message content or language preferences. Disabling analytics cancels pending requests and deletes that local identifier. A request already delivered cannot be recalled. Failed events are dropped, so counts are best-effort.

Events are deduplicated once per app process: `NextBubble.App.opened`, `NextBubble.Setup.started`, `NextBubble.Setup.keyboard`, `.paste`, `.mode`, `.account`, and `.completed`. The completion event requires verified setup readiness. Users who enable analytics after setup can replay setup; earlier activity is never backfilled. These are companion-app events, not keyboard daily-active-user measurements.

Local reply counts remain local unless the user enables usage sharing and taps **Share these three counts**. That sends one `NextBubble.Replies.snapshot` containing total requests, insertions and observed edits. Snapshots are cumulative, may be shared again, and must not be summed as incremental usage. No send activity can be inferred from insertions.

The companion privacy manifest covers the maximum data flow across hosted and personal builds, including optional analytics and diagnostics. Reconcile App Store Connect and the published notice with the enabled build before distribution. The hosted export check verifies these declarations; keyboard declarations remain unchanged.

## Release symbols

After archiving the exact build to distribute, upload its symbols with the authenticated CLI:

```sh
SENTRY_ORG=pinklinkservices SENTRY_PROJECT=nextbubble-ios \
  scripts/upload-sentry-symbols.sh /path/to/NextBubble.xcarchive/dSYMs
```

This limits the upload to the supplied dSYM directory and does not include source files. CI can use an operator-provided Sentry credential; the repository contains none. Do this for every release before distribution. The simulator verification confirmed delivery and scrubbing, but its event lacks symbols; it is not evidence of production symbolication.

On 13 December 2026, an unsigned device Release archive from commit `693e2d2e3b5b7fb3855eb7d1e936f7784dfe811d` was built at `/private/tmp/NextBubble-integrations.xcarchive`. Sentry processed all three dSYMs successfully for `pinklinkservices/nextbubble-ios`: app `6f2c61a8-100a-3dbf-9e11-c4aab9a57f00`, keyboard `7e7bbfc8-2fd0-378f-99f0-077b29d571c3`, and capture share `f209e141-02fa-3643-9802-561dba3c7ac6`. This archive was not distributed. These symbols match that archive only; upload symbols again for the actual distributed archive. They do not resolve the earlier simulator event's different binary IDs.

## Promptfoo

Use Node `^22.22.2`, `^24.15.0`, or `>=26`:

```sh
npm ci --prefix Evaluation --ignore-scripts
npm test --prefix Evaluation
npm run eval:smoke --prefix Evaluation
```

The smoke run uses all 22 fictional stories and the production `Service/ai.mjs` request builder. It checks wiring and request contracts without keys, a model call or quality claims. CI runs it on pushes and pull requests. Promptfoo telemetry/update checks and sharing are disabled by the runner. Its local state, generated configs and reports live under ignored `Evaluation/promptfoo/generated/`.

To measure AI quality, supply `OPENAI_API_KEY` through your shell or secret manager, then run:

```sh
NEXTBUBBLE_LIVE_EVAL=1 npm run eval:live --prefix Evaluation
```

Alternatively, save `OPENAI_API_KEY` in the Git-ignored `Evaluation/.env` and run from the repository root with the supported Node version:

```sh
NEXTBUBBLE_LIVE_EVAL=1 node --env-file=Evaluation/.env Evaluation/promptfoo/run.mjs --live
```

This incurs provider charges for 22 generation calls plus model grading. Generation uses production prompts, structured outputs, `store: false` and production response validation. No real conversations or app storage are loaded. The grading rubric stays outside generation requests. Live assertions combine deterministic shape/boundary/literal-leak checks with a separate LLM rubric for speaker, meaning, constraints, uncertainty and language. Fluent human review is still required, especially for Arabizi and personal voice.

Optional environment variables:

- `NEXTBUBBLE_EVAL_ORIGIN`: `https://api.openai.com` (default) or `https://eu.api.openai.com`. Applies to generation and grading. Use an appropriately configured EU project when selecting the EU endpoint.
- `NEXTBUBBLE_EVAL_MODEL`: generation model override; otherwise the production builder chooses the model for each operation.
- `NEXTBUBBLE_EVAL_JUDGE`: grader model; defaults to `gpt-6-luna`. Confirm model access for your project.

Inspect `live-results.json` locally; do not use Promptfoo's share command for private data. No live run is part of ordinary CI. The existing blind-review workflow remains available in [Evaluation/README.md](../Evaluation/README.md).

### Live verification, 13 December 2026

Run `eval-ex0-2026-12-13T09:40:32` evaluated all 22 fictional cases against the production request builder at commit `6132247a59c6eb5d8509914093ed6fd104469852`, using the locally configured key and default models. It completed with 15 passes, 7 rubric failures and 0 provider errors. All deterministic structural/boundary checks passed. The runner correctly exited with status 100 because quality assertions failed. This verifies the live integration, not release readiness or uniformly correct AI output.

Review of the flagged synthetic outputs found:

- `gloss-en`: awkward literal translation obscured the invitation to meet later.
- `reply-es`: explanatory fields used Spanish instead of the requested English.
- `reply-en`: a decline introduced an unsupported “tonight” constraint.
- `mixed-neutral`: one option invented a plan to start without the other person.
- `mixed-friend`: one option assumed a later meeting, and another omitted the requested language mix.
- `think-through`: likely grader false positive; it required explanations in `meaning`, although the production contract puts rationale in `next_move` and permits empty same-language meanings.
- `examples`: likely grader false positive; it rejected a decline alternative because intent was unknown, although the product deliberately offers checking, conditional interest and declining as choices.

The original 15/22 score is retained without reclassifying the two suspected grader errors as passes. Address the five candidate output regressions and clarify grading semantics before using this suite as a release gate. The full report remains in ignored `Evaluation/promptfoo/generated/live-results.json`; the key remains in ignored `Evaluation/.env`. No credentials or raw response logs are committed. Generation token usage is not reported by the custom provider, so Promptfoo's token totals do not represent total run cost.

### Same-answer model regrade, 13 December 2026

Run `eval-9Ht-2026-12-13T09:51:16` used the updated rubric with `gpt-6-luna` to grade the original 22 answers again. The provider returned saved text only: no new candidate answers were generated. All 22 output strings matched the original report exactly, and its SHA-256 remained `20f6d7dffc237a7be2ed72145944a9189272678cefa6aaab7e09ab588a6f30d6`. The regrade configuration is preserved locally with SHA-256 `1ca001f67ecb6b9cf97c77a3896bea94704ecbe69447274822535bff91984402`.

The result was **12 passes, 10 rubric failures, 0 provider errors**; all structural checks passed. The original 15/22 score remains unchanged. This score difference reflects grading changes and possible model-judge variability, not changes to app output.

- `think-through` changed from fail to pass: the judge accepted guidance in the correct fields and empty same-language meanings.
- `examples` still failed, but now because the decline says “for now,” not because declining is forbidden. This suggests an overly strict interpretation of invented timing.
- Four previous passes became failures: `draft-es` (unresolved `seguro/a`), `single-word` (“Let me check and I’ll let you know” treated as an invented commitment), `mixed-signals` (unsupported “tonight”), and `missing-plan` (drafts discuss what is visible in the chat).
- The five previously identified language/grounding failures remained failures. The mixed-language case was no longer rejected for having a single-language alternative, though its unsupported later-meeting assumption remained flagged.

The new flags on `draft-es`, `mixed-signals` and `missing-plan` are consistent with the updated requirements. The `single-word` and `examples` judgments warrant calibration: distinguish fabricated existing arrangements from optional next actions and ordinary softening language. The mixed-language judge also criticized a request for future availability; that portion needs review because asking a question need not invent a fact. Do not treat this run as proof the judge is ready to act as a release gate. No production prompt or grader code was changed during this verification.

The separate configuration, saved-answer provider, input answers and report remain Git-ignored under `Evaluation/promptfoo/generated/regrade-FF4edN/`. The report is `results.json`; `source.json` records the original report and hash. Only this summary is committed.

## Verify before enabling reporting

Run `./scripts/check.sh` and build both Xcode projects. The analytics checks intercept requests with a local URL protocol and verify no request before consent, deduplication, the allowed payload fields and withdrawal. After resolving the Sentry package, run `scripts/check-diagnostics.sh <DerivedData path>` to verify Sentry scrubbing against the pinned SDK without sending an event.

For a configured signed test build, opt in, reopen the app and replay setup; confirm test events in TelemetryDeck. Verify a controlled test crash and symbolication in a development-only build, then disable sharing and inspect network traffic. On 13 December 2026 a temporary handled error from the running simulator app reached Sentry (NEXTBUBBLE-IOS-1), and TelemetryDeck accepted a marked synthetic event with HTTP 200. The temporary trigger was removed. The test event has native frames but reports missing dSYMs. Device Release symbols were subsequently uploaded as recorded above; a physical-device TestFlight crash remains a separate check. Paid model evaluations completed with the results recorded above.

References: [Sentry Apple SDK](https://docs.sentry.io/platforms/apple/), [TelemetryDeck ingestion v3](https://docs.telemetrydeck.com/ingest/v3/), [Promptfoo JavaScript providers](https://www.promptfoo.dev/docs/providers/custom-api/), [Promptfoo rubric assertions](https://www.promptfoo.dev/docs/configuration/expected-outputs/model-graded/llm-rubric/).
