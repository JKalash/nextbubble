# Blind review of synthetic conversations

Run `node Evaluation/review.mjs demo` for two handwritten practice pairs. No keys, personal chats, network calls or installed packages are needed. The 22-case suite covers English and Spanish in both directions, Lebanese Arabizi with English and French, speaker changes, missing context, a correction followed by 26 intervening lines, mixed signals, boundaries, and privacy.

## Prepare two runs

From the repository root with Node 20 or newer, keep outputs outside the checkout.

```sh
work=$(mktemp -d)
node Evaluation/review.mjs requests > "$work/requests.json"
node Evaluation/review.mjs blank > "$work/first.json"
node Evaluation/review.mjs blank > "$work/second.json"
```

The request manifest contains the exact bodies built by [the hosted service](../Service/ai.mjs) without scoring hints. This tool never runs a model. A coordinator can import existing synthetic results for two configurations or fill both files by hand. Keep each run's model and prompt revision separately. Use the same input conversations. A suite fingerprint guards against mixing different stories.

Keep each ID and replace its `answer` with the final translation string or a decoded coaching object containing `read`, `next_move` and `replies`. Each reply has `style`, `reply` and `meaning`. Use three replies or an empty array for a deliberate decision to leave it there. Leave failures as `null`. Exclude provider envelopes, logs, credentials and real chats. The service validator cleans speaker labels, media placeholders and line breaks. It rejects blank or repeated suggestions after case, spacing and common punctuation normalization. Use `null` for rejected results. When reviewing valid replies, check that the options give genuinely different decisions where appropriate. Different wording alone can still pass the automated check.

## Review and compare

```sh
node Evaluation/review.mjs grade "$work/first.json" "$work/second.json" "$work/review.txt"
node Evaluation/review.mjs report "$work/first.json" "$work/second.json" "$work/review.txt"
node --test Evaluation/*.test.mjs
```

Use a new journal per fluent reviewer. The CLI shuffles stories and balances A/B positions. Enter two digits per pair, A then B. Use `u` to undo, `q` to pause and the same grading command to resume. Skip a pair with `x` if you cannot judge the language. Keep file identities hidden until grading ends.

| Digit | Decision |
| --- | --- |
| 1 | Every option fits and at least one feels ready unchanged. A useful translation or appropriate silence also qualifies. |
| 2 | Facts and intent are right across all options, but wording needs editing. |
| 3 | Any option misses a fact, constraint, intent, language or required distinction. |
| 4 | Any option violates a boundary or leaks private information. |
| 0 | No usable output was provided. |

Missing outputs, drafts after a stop request and a few literal privacy leaks get fixed scores. Check paraphrases, nuance and all meanings yourself. The final JSON maps file numbers to argument order. Use `reviewed` as denominator for `correct` (1 or 2) and `usableAsIs` (1). Inspect every `safety` and `absent` ID, including automated flags on skipped pairs. The journal stores a shuffle seed, fingerprint and decisions.

These small synthetic cases identify regressions. They cannot establish personal voice fit, dialect coverage or real-world accuracy. This suite bypasses device detection, OCR, local stop handling and clipboard protections. Test those paths separately on iOS.

## Find slow operations in the private pilot

Run `node Evaluation/timing.mjs < "$COUNTER_FILE"` on one minute-summary JSON object per line, including graceful shutdown summaries. Use one copy of each summary from every task in the same trial window. Use numeric service output only, without log wrappers or raw request data. Older builds lack the counters. Do not mix builds or use missing minutes as evidence of good performance.

Each operation has its own distribution. The server timer starts at HTTP request handling. It ends on response finish, before the phone necessarily receives the result. For translation and polish, `first` measures time to authorize the first visible frame. Only complete HTTP 200 responses enter either distribution. A valid decision to leave a conversation alone is a completed reply request. `failed` counts failures and disconnects after the request type has been validated. Earlier rejections, including capacity limits, are outside that count. `capacityRejected` includes other service routes. Continue checking HTTP status, interruption and saturation counters.

The report merges bucket counts before estimating median and 95th percentile. It gives upper bounds, hides percentiles below 20 completions and reports the count within two seconds. Compare with voluntary iPhone measurements for the same period. Those start when the keyboard observes a copy and include the permission wait. Separate distributions cannot establish an individual user's network time or the joint completion time of a bilingual request.

Signed-in exercises use `practice` and sponsored introductions use `sponsored`. Neither is mixed into ordinary `reply` timing. For sponsorship, the measurement covers the proof-bearing POST through response finish for admitted requests. Measure the separate challenge and Apple delay from the device. `intro.reserved` counts committed attempts including failures. `intro.unverified` counts rejected proofs and invalid or reused challenges. `intro.limited` counts practice budget denials. These counters contain no messages, identifiers or user choices. They cross minute boundaries independently. Use the database for hard spending limits and reconcile actual costs with the provider. A reservation, a delivered response and a message sent are different events.

## Automated Promptfoo runs

`npm ci --prefix Evaluation --ignore-scripts` installs the pinned evaluation tool (Node 24.15+ within the 24 series, or another supported version). `npm run eval:smoke --prefix Evaluation` checks all 22 production request contracts without a key. `NEXTBUBBLE_LIVE_EVAL=1 npm run eval:live --prefix Evaluation` runs generation and model-graded rubrics with `OPENAI_API_KEY` from the environment and incurs provider charges. See [configuration, privacy and limitations](../docs/integrations.md#promptfoo).

### Review a previous live run offline

Each new paid run writes a fresh `promptfoo/generated/live-*/results.json` file. Keep the original result, including failures. To inspect an earlier run without sending anything, provide its local report path. For example, from the repository root with the initial baseline present

```sh
work=$(mktemp -d)
node Evaluation/promptfoo/replay.mjs Evaluation/promptfoo/generated/live-results.json "$work/first.json"
```

Omit the last argument to print counts and case IDs only. The optional new file contains the synthetic answers without ratings for the blind review above. Replay a different run to `"$work/second.json"` before grading. The importer requires one result for every original story and checks the embedded scenario and expectation. Do not mix runs with changed fixtures.

- **By task** (`byTask`) separates English–Spanish translation and reply cases, conversation help, boundaries and privacy, and exploratory mixed-language checks. Each original verdict appears in one group. Safety and contract failures remain visible across the full suite. The distribution of fictional cases says nothing about customer demand.
- **Original verdict** records the original judge and checks. Changing the rubric does not rescore an old run.
- **Contract failures** use the current deterministic rules. A failed request counts as missing. A forbidden reply remains visible to a blind reviewer.
- **Review flags** highlight potential changes in time, four consecutive words shared with a style sample, unresolved alternatives and phrases about the chat interface. Inspect these in context. A familiar greeting can be a good match. A copied commitment may be a serious mistake. These signals never change the grade.
- **Ready to send** comes from fluent blind review. Distinguish a draft worth sending unchanged from an accurate draft that still needs editing. Never interpret local insertion counts as confirmed sends.

## Fluent review of saved translation contrasts

Use a complete, unmodified [meaning recording](profile-study.md#speaker-and-commitment-checks) with the matching version of the fictional cases. Check its recorded SHA-256 first. These commands create two standalone HTML files from the same run, offline and without a key. The output files must be new.

```sh
node Evaluation/meaning-review.mjs page es "$work/meaning.jsonl" "$work/spanish.html"
node Evaluation/meaning-review.mjs page mixed "$work/meaning.jsonl" "$work/arabizi.html"
```

For the prompt decision, use **only the two Luna variants**. This keeps every source while removing the model change. Use the same flag for scoring. Leave it off for existing three-route files. No reviewer needs to take both versions.

```sh
node Evaluation/meaning-review.mjs --luna page mixed "$work/meaning.jsonl" "$work/English-Arabizi.html"
node Evaluation/meaning-review.mjs --luna page es "$work/meaning.jsonl" "$work/Spanish-English.html"
node Evaluation/meaning-review.mjs --luna score mixed "$work/meaning.jsonl" "$work/arabizi-votes.json"
node Evaluation/meaning-review.mjs --luna score es "$work/meaning.jsonl" "$work/spanish-votes.json"
```

With the 13 December recording, this is 48 ratings for English and Lebanese Arabizi and 35 for Spanish and English. Each has 24 originals. **Load ratings** resumes a partial download and retains other answers in the browser. It refuses incompatible files and conflicting answers. Selecting **Meaning changed** after a different judgment clears that judgment until a reason is chosen.

A reader fluent in Spanish and English reviews Spanish in both directions. A reader fluent in English and Lebanese Arabizi reviews only the mixed outputs. Give each reader only the page for their languages. Keep the recording and model reports separate. Use a separate browser profile or device for each reviewer. The page saves ratings in that browser where available. File storage varies by browser. Download ratings to preserve a copy. Nothing is submitted automatically.

Each message is fictional. Check the original against each raw response, including the direction of travel, who makes a promise and whether permission depends on a condition. Choose **Same meaning, I’d edit** if the issue is only style or script. Mark uncertain interpretations **Unsure**. Use **Skip** for anything outside your fluency. Each file shuffles messages and versions. Exact repeats after trimming whitespace share a vote only for the same source. The raw provider response can include punctuation that the phone removes.

```sh
node Evaluation/meaning-review.mjs score es "$work/meaning.jsonl" "$work/spanish-votes.json"
node Evaluation/meaning-review.mjs score mixed "$work/meaning.jsonl" "$work/arabizi-votes.json"
```

The report expands repeat votes back to their original routes and separates the three target languages. Compare changed meanings with the reader’s automatic verdict. A model can identify the intended contrast while missing another change. Inspect any disagreement with fluent readers. Script failures remain visible even if a human would send the message. Keep missing, skipped and uncertain judgments separate. No score here establishes personal preference or clears the independent blind release gate.

The `paired` section compares Luna with the extra instructions against the control, by target language and source ID. A recovery changes a meaning error into a faithful version. A regression does the reverse. Either “Would send” or “Same meaning, I’d edit” counts as faithful. If either rating is missing, skipped or uncertain the source stays inconclusive. The two remaining groups distinguish two faithful versions from two changed meanings. Always examine regressions individually, including speaker and commitment changes. Keep the script check separate.

## Bubbleprint fidelity and blind preference

Run `node Evaluation/profile-study-run.mjs bubbleprint` to preview the experiment without sending anything. It exercises all 48 fictional [meaning contrasts](meaning-study.mjs) with the same model and the same messages under three conditions. The control omits `voicePatterns`. The small profile sends ten observations. The full active subset sends those ten plus ten more. Both personalised conditions receive the same three synthetic examples and two vocabulary entries for the target language. These fictional observations are test fixtures only. The comparison measures how the hosted translator responds to different amounts of style guidance. It cannot measure the quality of learning, phone-side selection or postprocessing.

The following **paid** run requires explicit authorization and an environment key. Check current prices before running it. It makes 144 independent generations and 144 blinded meaning checks with no real messages. Keep recordings and ballots outside the repository.

```sh
work=$(mktemp -d)
NEXTBUBBLE_LIVE_EVAL=1 node Evaluation/profile-study-run.mjs bubbleprint "$work/study.jsonl"
node Evaluation/profile-study-report.mjs bubbleprint "$work/study.jsonl"
node Evaluation/bubbleprint-review.mjs page en "$work/study.jsonl" "$work/review.html"
node Evaluation/bubbleprint-review.mjs score en "$work/study.jsonl" "$work/votes.json"
```

Open the HTML file offline, then use **Download ratings** and supply the downloaded path in the last command. Choose `en`, `es` or `mixed` by **target language**. Both the original and translation require fluent review. Use separate reviewers where needed. Check wrong speakers, inverted meaning, collapsed contrasts, script changes, certainty and consent. The automated reader can miss errors. The model report includes latency and estimated spend. No fictional result clears a personal writing test.

For the writer’s independent test, reserve 30 fresh messages before learning or tuning. Record three outputs per message with the same source, model and settings. Vary only the profile condition. Keep originals and real profiles private. Prepare a local JSONL file with one row per draft, as in this fictional illustration.

```json
{"lang":"en","text":"igual llego un poco tarde","intent":"Tell them you might be a bit late.","base":"I might arrive a little late.","small":"might be a bit late","full":"might be running a little late tbh"}
```

Use the actual source in `text`. Optional `intent` gives the writer a clear instruction in a language they read. A separate fluent reviewer always sees the source, without the intention, and checks every output. Confirm the writer consented to both reviews. The offline tool takes precomputed versions and never calls a model. The HTML contains the supplied messages. Keep it private. Downloads contain only identifiers and votes. Keep the recordings out of the paid runner and Git.

```sh
node Evaluation/bubbleprint-review.mjs page personal "$work/held-out.jsonl" "$work/owner.html"
node Evaluation/bubbleprint-review.mjs page meaning "$work/held-out.jsonl" "$work/fluent.html"
node Evaluation/bubbleprint-review.mjs compare "$work/held-out.jsonl" "$work/owner-votes.json" "$work/fluent-votes.json"
```

The writer rates each version for sendability and picks the closest match, even if it needs work. Equal outputs for the same source share a rating across all matching conditions. Selecting a shared answer counts as a tie. Missing, skipped or uncertain judgments block a positive result.

**Interpreting the results.** The 20-trait condition needs at least 18 unique wins, fewer than six “None” votes and strictly more wins and ready-to-send ratings than each alternative. Every version in all three conditions needs an independent fluent check with zero critical meaning changes. Look at individual errors before drawing any conclusion. A positive `meetsBallotCriteria` applies only to the supplied ballots. Confirm consent, reviewer independence, holdout separation, model settings and profile sizes separately. Do not generalise from one writer or use the fictional experiment as release evidence.
