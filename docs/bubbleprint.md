# Bubbleprint v1

A Bubbleprint is an editable writing profile. It does not fine-tune a model. OpenAI proposes observations, their context and a signature without a trait catalogue. An observation needs an exact excerpt from the submitted writing. The app can show a before and after example. Both outputs are generated and can be wrong.

## Learning

- The [sponsored introduction](../Service/practice.md) can generate a first impression from three eligible practice replies before login. The user can correct the demonstration. A saved guest profile stays separate unless the user chooses to carry that practice across sign-in.
- OpenAI learning requires a signed-in profile and explicit permission. Local learning alone keeps its existing counters and edit history. Old counts cannot reconstruct old messages.
- The keyboard only observes eligible fields. Verified edits to suggestions keep both versions. Unchanged generated text is excluded. Sensitive content filters are imperfect. The next batch is visible and can be cleared.
- The first analysis requires three distinct eligible lines. Later updates use eight to twelve recent lines, at most once per day on opening Home or My Bubbleprint. Only samples up to seven days old are eligible. A successful update consumes a guidance request. A manual preference takes priority over an inferred one. Deleting a topic suppresses that identifier. A future model could describe a similar observation under a different identifier.
- There is no fixed lifetime count of observations. The phone ranks the stored profile using manual preference, word overlap and recency. An update sees up to 20 relevant observations. Writing requests can use 12 matching observations, including applicable context. The model decides what fits the exchange. No example evidence field is sent in that working set, though an observation may mention a distinctive word. Incoming glosses omit it.

## Portability

The readable UTF-8 JSON file uses the extension `.bubbleprint` and type `com.jkalash.nextbubble.bubbleprint`. Version 1 has a `format` of `nextbubble.bubbleprint`, integer `version`, random UUID `mark`, optional `signature` and an array of `patterns`. Each pattern has a unique `topic` and a `pattern` description. Optional fields are `custom`, `language`, `scope` and `evidence`. The graphic is derived from the mark, not a biometric.

Export excludes pending drafts, permissions, chat history and account identifiers. It preserves suppressed topic identifiers without their original descriptions or evidence. Approve each quote separately to include it. Review text before sharing. A backup is unencrypted. Restore accepts up to 8 MiB, checks the format, previews the file, requires confirmation that the backup is yours, then replaces this profile with learning paused. Ownership is self-declared. Restore does not authenticate the creator. A shared card and the portable writing prompt are summaries, not backups.

## Design proposals

The implemented backup uses the format identifier above. A separate proposal using `format: "bubbleprint"` is not interoperable with this file. Keep the two identifiers distinct until a migration is tested. Evidence archives, automatic rewriting of examples for sharing, QR transfer, encrypted hosted links and verification of authorship are outside this version. Never describe a shared example as anonymous just because a model rewrote it.

## Before release

Run the [matched fidelity comparison](../Evaluation/README.md#bubbleprint-fidelity-and-blind-preference). More observations are not proof of better translation. Check speaker, negation, commitments and tone with fluent reviewers. Validate App Attest on a signed allowed build, test real profile retention after sign-in, and compare the reconstruction of App Store slide 6 with the actual shipping UI. Keep service, privacy disclosures and clients in sync.
