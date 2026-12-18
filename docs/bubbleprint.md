# Bubbleprint v1

A Bubbleprint is an editable writing profile. It does not fine-tune a model. OpenAI proposes observations, their context and a signature without a trait catalogue. An observation needs an exact excerpt from the submitted writing. The app can show a before and after example. Both outputs are generated and can be wrong.

## Learning

- The [sponsored introduction](../Service/practice.md) can generate a first impression from three eligible practice replies before login. The user can correct the demonstration. A saved guest profile stays separate unless the user chooses to carry that practice across sign-in.
- OpenAI learning requires a signed-in profile and explicit permission. Local learning alone keeps its existing counters and edit history. Old counts cannot reconstruct old messages.
- The keyboard only observes eligible fields. Verified edits to suggestions keep both versions. Unchanged generated text is excluded. Sensitive content filters are imperfect. The next batch is visible and can be cleared.
- With separate consent, the phone retains eligible evidence in a protected per-profile file in the shared App Group, excluded from backup. Pausing stops new reviews. Clearing evidence removes the history and its local citations. Rebuilding reuses saved evidence while keeping protected preferences. Migration from earlier storage requires fresh consent.
- The first automatic review needs three distinct eligible lines. Later reviews need 20 and wait at least a day. Each review uses one guidance request. It can send up to 200 eligible entries, including unsent writing and both sides of edits, up to 200 relevant observations and forgotten topic identifiers. The preview uses the same selection as the upload. Corrections come first. Unchanged choices can rank existing patterns but cannot create a trait.
- The model proposes observations. The device checks citations. Five observations across three days can establish a habit. Manual changes and locks take priority. Removing an inferred topic suppresses its identifier. A model could later describe a similar observation under another identifier.
- The stored trait list has no fixed count limit. A writing request can use up to 20 relevant observations, 24 vocabulary hints and eight synthetic examples within a shared 6,000 UTF-16 unit budget. Language and selected audience restrict the set. Incoming glosses omit it.

## Portability

The [Swift model](../Shared/Bubbleprint.swift) exports readable UTF-8 JSON with the extension `.bubbleprint`, format `bubbleprint` and version 1. It also reads the earlier `nextbubble.bubbleprint` format. Unknown top-level and trait fields survive a full round trip. The mark is a graphic derived from a profile identifier.

A full export can contain vocabulary, preferences, synthetic examples and correction patterns. It excludes pending drafts, evidence history and account identifiers. Real quotes need individual approval. Check the content even when no quotes are included. A rewritten example can still be identifying.

- A card and a copied prompt are summaries. An offline QR carries the signature and up to ten traits, dropping traits to fit 1,800 bytes. It omits the lexicon and examples. Anyone with the code can save it.
- A personal backup is readable. Its authentication code protects integrity only. Restore requires the creating account, separate recovery code and confirmation. It replaces the profile with OpenAI learning paused. Other imports are for preview and Try. Files are limited to 8 MiB.
- A hosted link uses on-device AES-GCM encryption. The URL fragment holds the key. Anyone with the full link can read the export. Revocation prevents future downloads after the service accepts it. It cannot remove downloaded copies. Links expire after seven days by default and at most 30 days.

## Before release

Run the [matched fidelity comparison](../Evaluation/README.md#bubbleprint-fidelity-and-blind-preference). More observations are not proof of better translation. Check speaker, negation, commitments and tone with fluent reviewers. Validate App Attest on a signed allowed build, test real profile retention after sign-in, and compare the reconstruction of App Store slide 6 with the actual shipping UI. Keep service, privacy disclosures and clients in sync.
