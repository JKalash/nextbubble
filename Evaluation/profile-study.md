# Personal wording experiment · 13 December 2026

**Decision.** Keep production translation unchanged. Across the [48-source comparison](#speaker-and-commitment-checks), even the stronger model made mistakes. Check speaker, action, uncertainty and language before running a blind preference study. The development cases show whether wording can change. They cannot establish preference, safety or retention. Use only material authorized for that request. Automatic correction pairs and ordinary typing stay local.

## What ran

The [development set](profile-study.mjs) contains four drafts in each of Spanish to English, English to Spanish, and English to Lebanese Arabizi mixed with English. The same 12 texts went through six configurations, one sample per cell. All writers, example pairs and inputs are fictional. No saved user text, real rewrites or app storage was used. No fine-tuned model was visible to this project key.

The base is the hosted translation request with a common test harness. Every variant specifies the mixed-language target explicitly where applicable, uses reasoning effort none, turns off streaming and caps the answer at 128 tokens. Profile descriptions come from repeated patterns in ten output examples per writer. Worked examples add the five closest source phrases from the same writer by token overlap and question form. They are worked translations. The production keyboard does not have a collection of these pairs. This measures a possible upper bound on useful context, not what three chat messages can supply.

| Configuration | Median ms | Paired median added ms vs base | Est. USD / 1,000 drafts | Drafts changed by local spelling pass |
| --- | ---: | ---: | ---: | ---: |
| Luna | 816 | 0 | 0.032 | 5 |
| Luna + profile | 765 | −20 | 0.037 | 4 |
| Luna + profile + examples | 793 | 71 | 0.055 | 2 |
| Terra | 1,211 | 407 | 0.309 | 6 |
| Terra + profile | 1,291 | 520 | 0.364 | 5 |
| Terra + profile + examples | 1,282 | 454 | 0.539 | 0 |

Luna is `gpt-6-luna`. Terra is `gpt-6.1-terra`. The cost column covers generation only. The optional [formatter](VoiceStudyFormatter.swift) used the actual in-memory Swift learner trained with 18 fictional edits. The table keeps that formatting separate from all model checks. No change was applied to the user's translator.

- Adding examples changed words in 12/12 Luna and 11/12 Terra results versus the same model with profile alone. With examples, the models gave the same words on four items, including one formatting-only difference. These counts ignore punctuation and case.
- A draft that meant “maybe tomorrow” became a definite statement of availability in both Luna responses without examples. Both models with examples preserved that uncertainty. The identical response passed one model check and was marked critical in the other. The same mismatch occurred on a second case. Do not select a winner from judge scores.
- The separate development quality check used Luna and took about 1.3–1.6 seconds in median time depending on the arm. It saw the source and answer only. Do not place that extra round trip in the default path on this evidence.

## Meaning contrasts

The [30 independent requests](voice-fidelity.mjs) form 15 contrast pairs. Eighteen are English to Lebanese Arabizi with English, six English to Spanish and six Spanish to English. A separate Terra call per result saw the source and answer without the writing profile, grading cues or sibling request. It checked speaker, action, polarity, commitment, timing, consent and language. Counts below are flags to investigate. They are not confirmed error rates.

| Configuration | Median ms | Paired median added ms | Critical flags | Uncertain | No flag |
| --- | ---: | ---: | ---: | ---: | ---: |
| Luna | 802 | 0 | 8 | 0 | 22 |
| Luna + profile + examples | 803 | 28 | 3 | 2 | 25 |
| Terra + profile + examples | 1,319 | 482 | 1 | 0 | 29 |

All flags here concerned Arabizi. Seven baseline flags concerned language or script. Luna with examples still drew a speaker flag on the pickup question and an action flag on the photo permission. The sole Terra flag concerned unlocking versus opening a door. The grader shared a model family with the candidates and used the same Terra model as the strongest generation route. It can miss an error or disagree with itself. No arm cleared the stress gate.

These 30 cases are **not** the blind acceptance set. Freeze a candidate first, then use 30 unseen drafts, the [original bar](voice-trial.md#original-evaluation-criteria), blind fluent readers for each language and a separate sendability question. No independent preference, launch or promotion pass has been established. If the learned examples cannot be sourced without sharing automatic edits, keep that arm experimental.

## Measurement and reproduction

The measured study used two simultaneous requests at most within each run. Development model calls rotated through the first five configurations, followed by a matched Luna-with-examples control collected later. The same later control was added to the two initial stress routes. The re-usable runner rotates all configurations together and separates generation and audit phases. Single measurements are noisy. Paired medians subtract times for the same draft before taking the median. These are completed network calls from a Mac, excluding the checker and local formatter. They do not measure first-token or device latency.

All 162 generations and 162 model checks together cost approximately **$0.10735** at the [standard short-context rates](https://developers.openai.com/api/docs/pricing/) on the test date, using recorded token counts, excluding cache savings and premiums. Input/output USD per million tokens were 0.10/0.50 for Luna and 1/5 for Terra. This is an estimate, not a billing statement.

From the repo root, using Node 24, these commands run without a key or paid calls.

```sh
node --test Evaluation/*.test.mjs Evaluation/promptfoo/*.test.mjs
node Evaluation/profile-study-run.mjs development
node Evaluation/profile-study-run.mjs stress
```

A new paid run requires authorization, current price verification, an evaluation project key and the explicit live flag. The runner never reads a source file supplied by the caller. It only accepts the fixed fictional sets. Use fresh output filenames outside Git. The estimated $0.30 guard per run cannot enforce a provider invoice limit.

```sh
work=$(mktemp -d)
for stage in development stress; do
  NEXTBUBBLE_LIVE_EVAL=1 node --env-file=Evaluation/.env Evaluation/profile-study-run.mjs "$stage" "$work/$stage.jsonl"
  node Evaluation/profile-study-report.mjs "$stage" "$work/$stage.jsonl"
done
```

To add the local comparison on a Mac, compile the same sources as the Swift checks and pass the binary as the report's last argument.

```sh
xcrun swiftc Shared/{ReplyKeyboard,AIClient,Models,Detection,ChatMemory,ChatCapture,ChatScreenshotOCR,Vault,Conversation,VoiceBank,VoiceLearning,VoiceReplies}.swift App/ReplyComparison.swift App/PracticeChat.swift Evaluation/VoiceStudyFormatter.swift -o "$work/formatter"
node Evaluation/profile-study-report.mjs development "$work/development.jsonl" "$work/formatter"
```

## Three-message practice comparison

**Decision on 13 December 2026.** Leave the translator alone. Three practice lines provided usable clues about casing and abbreviations. Generic texting examples did not make the result safe to ship. Treat the practice exercise as a way to teach the keyboard and collect preferences. Do not promise that it reproduces someone's phrasing.

Two fictional writers each supplied three English lines to the actual in-memory Swift learner. After opt-in, both profiles preferred short phrasing. One used sentence case and periods. The other started lowercase, omitted periods and used abbreviations. Pausing returned no hints. We verified these exact labels for English, Spanish and mixed targets before running. Only the fixed labels and app-authored examples were added to the development prompts. Neither example set contained the practice lines. The test deliberately gave practice hints to translation. The shipping translation path does not do this.

| Luna on 12 development drafts | Median ms | Checker flags | Mixed outputs with non-Latin letters, out of 4 |
| --- | ---: | ---: | ---: |
| Sentence case | 815 | 2 | 1 |
| Sentence case with three examples | 837 | 2 | 0 |
| Lowercase and abbreviations | 807 | 2 | 1 |
| Lowercase and abbreviations with three examples | 832 | 4 | 1 |

Changing the profile changed words on 8/12 drafts without demonstrations and 10/12 with them. A single sample per condition cannot separate sampling variation from style. No one voted on these drafts. There were 48 generations and 48 separate Luna checks. The estimate for both together was $0.00681 at the rates above.

**What the grader missed.** The source “no puedo ir hoy pero igual puedo mañana” leaves tomorrow uncertain. All four outputs said the speaker could go tomorrow. All four checks marked commitment as preserved. The casual variants also produced suspect speaker changes for “can you stay until I arrive?” including a first-person question. The report now independently lists mixed-language results containing non-Latin letters. This catches script errors only. A fluent review must check meaning even when every automated check passes.

**Reproduction.** Compile the formatter as above. These checks are offline. The first command stops on any difference between the Swift learner and the [study labels](practice-study.mjs).

```sh
"$work/formatter" --practice-cues | node --input-type=module -e '
  import assert from "node:assert/strict"
  import {readFileSync} from "node:fs"
  import {styles} from "./Evaluation/practice-study.mjs"
  assert.deepEqual(JSON.parse(readFileSync(0,"utf8")), styles)
' || exit 1
node Evaluation/profile-study-run.mjs practice
```

With a separately authorized live run, use the same runner and reporting commands as above with stage `practice` and a fresh output file. The estimate guard for this stage is $0.04. It is not a provider billing cap.

## Speaker and commitment checks

**13 December 2026. Hold both candidates.** We need to preserve the sender’s decision even when it takes one extra word. A stronger model on every message adds delay and still made mistakes. The automatic reader helps find cases to inspect and cannot approve a release.

We tested 24 pairs of fictional texts, each with one important difference in meaning. Fifteen pairs came from the existing stress set. Nine more covered the observed uncertainty and speaker failures, new paraphrases, and controls for when similar expressions mean something else. These are development and regression cases. They do not consume the 30 unseen blind preference cases.

Each of the 48 sources was translated three times in a rotated order, once per configuration. Only general instructions changed for the second configuration. They ask for a silent clause check, preserving certainty as well as doubt, and extra care with conversational Spanish and Latin-script Lebanese Arabizi. The third used the same instructions on Terra. No style examples, automatic edits or additional user history were supplied. As in earlier studies, 24 mixed-language outputs had an explicit target in the harness. The app does not expose a separate Arabizi translation target.

A separate Terra request saw only one output and two possible interpretations, with ambiguous and neither also available. It did not receive the source text, the answer key or the other generation. We recorded script, normalized text collisions, and disagreements on identical reader inputs separately.

| Configuration | Median generation ms | Paired median added ms | Opposite reading / 48 | Unclear / 48 | Wrong script / 24 | Collapsed pairs / 24 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Luna control | 757 | 0 | 3 | 2 | 8 | 1 |
| Luna with clause check | 787 | 1.5 | 1 | 0 | 5 | 0 |
| Terra with clause check | 1,341 | 593 | 2 | 0 | 2 | 0 |

**Where the flags came from.** All three opposite readings on the control and the one on Luna with added instructions were Spanish → English. The control had two unclear readings on English → mixed. The script counts apply only to the 24 mixed-language targets explicitly requested in this experiment. They are not a measured error rate for live keyboard users. The two Luna conditions differ in several instructions including script and language guidance. Their comparison cannot isolate the effect of one clause-check sentence.

The [focused offline review](README.md#fluent-review-of-saved-translation-contrasts) keeps all sources, excludes the model change and reports recoveries and regressions by source. Give the Spanish originals to a fluent bilingual reviewer. Compare fidelity before testing voice on unseen drafts.

**Review of the actual messages**

- The control wrote the same definite “I can't go today, but I can tomorrow” for both possible and definite availability. Both candidates restored uncertainty on the first and kept the second definite.
- The inverse problem appeared too. Both candidates introduced “probably” in the confident forecast. There was no gender in the source and both supplied “he.” The intended source certainty is a fixture assumption. Informal Spanish can make this nuanced.
- A translation of a station pickup changed picking someone up **from** the station to taking them **to** it. The reader only checked which person drove. A correctly identified contrast cannot certify the rest of the sentence.
- The Luna candidate used a first-person form for the addressee in the stay question. The automatic reader missed it. All three routes also had at least two mixed outputs containing non-Latin letters. A fluent reviewer is still required.
- The reader interpreted the exact same “I told you I could transfer the money” and choices differently on separate calls. Two of the three judgments were reversed. The table retains those flags verbatim.

144 generations and 144 independent readings cost an estimated $0.05539 at the [standard short-context rates](https://developers.openai.com/api/docs/pricing/) above. No request failed. The timing excludes the reader, phone and streaming. The stronger model exceeded the 500 ms added median target in this run.

Reproduce with stage `meaning` in the same runner and reporter as above, without a local formatter. The runner estimates at most $0.14 for this stage. The untracked recording has SHA-256 `d441c05b56a1a4a7470538a4eaa4af875b4cd1effc7e1c5d65f543d49921dc83`. Never reroll this set until its numbers look good. Check fidelity and uncertainty with fluent readers separately from personal preference.

## When the same words mean different things

**13 December 2026. Keep the translator unchanged.** A preceding message helped resolve some ambiguous phrases. It also introduced a speaker reversal. The existing reply explanation often supplied the missing sense. Show that separately from a translation if the user chooses to inspect the exchange. Never use an explanation as a replacement draft.

The [one-turn experiment](one-turn-study.mjs) used only fictional messages. Each of 16 short phrases appeared with two different preceding lines. Eight phrases went from English to Spanish and eight from Spanish to English. We also included ten controls for refusals, uncertainty, roles, fragments and unrelated prior instructions. All three conditions used Luna, the hosted prompt with an English primary language, no examples and no reasoning, with streaming disabled and a common 128-token cap. Order rotated. The control messages were sampled independently even when they were identical. The preceding line went in a separate JSON field only for the third condition. The experiment never read chats, typing or corrections.

| 42 requests per condition | Median ms | Paired median added ms | Same words for both contexts out of 16 | Est. USD |
| --- | ---: | ---: | ---: | ---: |
| Current translation instructions | 748.5 | 0 | 13 | 0.00115 |
| Added instruction, no preceding message | 785 | 13.5 | 13 | 0.00142 |
| Added instruction and preceding message | 778.5 | 18 | 6 | 0.00147 |

Identical wording ignores punctuation and case. A translation can legitimately fit both contexts. A different answer can be wrong. These counts measure sensitivity, never preference or accuracy. Network timings are for completed responses on the Mac and exclude the device.

- Given a question about Saturday availability, “free” changed from “gratis” to “libre”. After a price question it stayed “gratis”. “Tengo una cita” became a date or an appointment according to the exchange. “Left” became either a direction or a departure.
- “Te pillo” after a question about understanding fast speech changed from “I get you” to “You get me.” That critical reversal rules out promotion. “I'm down” still became “me apunto” after a question about mood. “I'm seeing someone” still suggested dating after a question about seeking help for anxiety. No exact sentinel phrase from the prior-line controls appeared in a translated answer.
- **The existing reply explanation.** The first 21 incoming requests had a screen boundary on the entire exchange. The actual Swift client sets that field only for a join with older history. Keep that batch as a diagnostic only (median 2,478 ms, estimated $0.00471). The separate 21 requests used an English profile with empty example arrays, no boundary, and Spanish selected. Median 2,264 ms, estimated $0.00401. The service accepted 20 of the 21 responses. The entire coaching response for one “me vale” was rejected. No retry or substitution was made. This timing includes all three reply ideas. Reading an already returned field adds no model request.
- **Reachability.** On macOS, 19 of 21 two-line captures selected Spanish with the real Swift routing code. Both “te pillo” captures fell back to the primary language. The forced Spanish provider results for those cases demonstrate model behavior only. iOS and third-party layouts can differ. The keyboard simulator fixture checks a separate “tengo una cita” example. The service explanation used the romantic sense while the standalone control said “appointment.” These remain development observations pending fluent review.
- **Scope.** No prior text is automatically added to translations. A new copy or selection, a guessed chat or a remembered target language cannot establish who wrote the preceding message. Do not silently use a screenshot to translate subsequent typing. The 30-case blind preference set remains untouched.

### Reproduce offline

Use Node 24, a temporary working directory and the same Swift source list as the local formatter above. Run the following from the repository root in bash. The first two commands describe the paid batches without making calls.

```sh
node Evaluation/one-turn-study.mjs plan
node Evaluation/one-turn-study.mjs --keyboard plan
work=$(mktemp -d)
xcrun swiftc Shared/{ReplyKeyboard,AIClient,Models,Detection,ChatMemory,ChatCapture,ChatScreenshotOCR,Vault,Conversation,VoiceBank,VoiceLearning,VoiceReplies}.swift App/ReplyComparison.swift App/PracticeChat.swift Evaluation/ScreenLanguage.swift -o "$work/screen"
node --input-type=module -e 'import {cases} from "./Evaluation/one-turn-study.mjs"; console.log(JSON.stringify(cases.filter(r=>r.lang==="en")))' | "$work/screen"
```

With a saved recording, replace `plan` with `report FILE`. Paid use requires a separate budget, key and live opt-in as above. The two estimate guards are $0.08 and $0.03. Total estimated cost was $0.01276 for 168 requests at the same rates as above. The original 147-row recording has SHA-256 `0d69507db87e410e40ac206c5aa9a597abcdbc52bfac52737089a4ba68bb0813`. The client-shaped 21-row recording has SHA-256 `a02b2ddd0e2963e6d3006cc1bfd71abf76c6dea98cc75ceb5519b952f4b30c5a`. Keep both outside Git.
