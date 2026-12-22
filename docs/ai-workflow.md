# Working on NextBubble with three assistants

Start in Codex. Give it a user outcome, one behavior to preserve and a way to
tell when the task is done. One assistant owns the patch until handoff.
Choose the second opinion by the failure you care about.

| Work | Lead | Second opinion or evidence |
| --- | --- | --- |
| Small mechanical change | Current writer | Focused test and diff inspection |
| Swift bug, keyboard, share extension | Codex, or Opus if starting in Claude Code | Other coding assistant reviews the regression test and patch |
| SwiftUI layout, motion, onboarding | Codex | Inspect synthetic before/after captures. Ask Neon about wording, error recovery and Spanish expansion |
| Prompts, OCR, speaker attribution | Codex | Neon proposes fictional EN/ES counterexamples. Opus checks contract changes. Use blinded human scoring for quality claims |
| Service, account deletion, entitlements, migrations | Codex | Opus checks retries, concurrency, data exposure and rollback before integration |
| Competitors, pricing hypotheses, store copy, email drafts | Neon | Verify dated primary sources, region, trial terms and product claims. Owner approves publication |

Use all three for a change like the daily limit paywall. Codex reproduces the
limit with fixtures. Opus checks whether a retry can double charge or grant
access incorrectly. Neon walks through decline, restore, offline and Spanish
copy. Give reviewers the same expected behavior independently. Reproduce
findings before fixing them. Resolve disagreements with tests or a product
decision. Skip repeat reviews unless the relevant behavior changed.

## Start a task

After the workflow is integrated, start from a clean checkout.

```sh
git fetch origin main
git switch -c codex/keyboard-retry --no-track origin/main
```

Example request to Codex

> Fix translation retry without losing the draft. Reproduce it first. Keep
> tap-only mode manual. Run the keyboard check. Show me the review preview
> for Opus before sending anything. Stop before publishing.

To start with Opus instead, run this in the task branch and give it the same
acceptance criteria. Start at medium effort and raise it for a specific
unresolved failure.

```sh
claude --model claude-opus-5-6 --effort medium
```

For a handoff, stop the writer, inspect the diff and record the branch,
commit or staged files, expected behavior, tests run, remaining failure and
next owner in the receiving chat. For parallel unrelated work use separate
Git worktrees and disposable simulators. Coordinate changes to Shared,
project.yml, the Xcode project, service contracts and release configuration.
Never let two agents regenerate the same project or use the same test device.

## Ask for a second opinion

Stage only relevant hunks with `git add -p`. Stage new tests explicitly.
Run from the root with exact staged filenames. Example after changing the
keyboard controller

```sh
./scripts/ai-review.py opus 'Retry preserves the draft and requires a tap' Keyboard/KeyboardViewController.swift
```

Read the entire preview. With authorization, repeat the command appending
`--send` and the printed ID. Substitute `neon` for UX review. Each run
reviews staged text against HEAD, so review before committing. The ID
changes with the goal, model, role or patch. It detects changes and does
not establish permission. A changed or empty patch requires a new preview.

The helper uses Claude Code with built-in tools disabled or Antigravity in
sandboxed plan mode in a temporary directory. The latter reads a temporary
review file. These are local CLI sessions with external providers. Local
settings, provider retention and CLI history may apply. Filename checks
cannot detect secrets inside code. Inspect removed lines too. Never share
real conversations, account details, screenshots with personal data,
credentials, production logs or untrusted patches. Review locally if unsure.
Reviewers only see the selected context by design. Check their assumptions
against unchanged code. Ask for severity, file, evidence, impact and a
verification step. A timeout or CLI error means review is incomplete.

Override the models with NB_OPUS_MODEL or NB_NEON_MODEL. Check availability
with `agy models` and Claude Code's model picker. Keep native sign-ins.
There is no proxy, shared API key, automatic fan-out or new app dependency.

## Research and copy

Run Neon outside the source tree. Paste a public brief, for example

```sh
(mkdir -p "$HOME/NextBubble-growth" && cd "$HOME/NextBubble-growth" && agy --model gemini-4-neon-high --mode plan -i 'Draft three English and Spanish daily-limit messages. Preserve the draft, offer a clear exit and avoid implying an automatic purchase. Flag claims that need evidence. Return text only.')
```

For pricing research, specify storefront and date. Require URLs, currency,
billing interval, introductory terms and unknowns. Keep guesses separate.
Bring only approved wording into the product branch. No live price changes.

## Verify the result

- Run `./scripts/check.sh` and build the NextBubble scheme in
  NextBubble.xcodeproj for iOS changes. Keep project.yml and target
  membership in sync. The app and keyboard use SwiftUI and UIKit.
- List devices with `xcrun simctl list devices available`. Use a known
  disposable booted iPhone UDID. Never choose the first booted device.
  Run `bash scripts/check-critical-ui.sh "$UDID" keyboard` for retry
  and undo. Other choices are first-run, account and all.
- For visual changes, capture the same fictional state before and after
  with `xcrun simctl io "$UDID" screenshot /tmp/nb-after.png` using distinct
  names. For motion use `xcrun simctl io "$UDID" recordVideo /tmp/nb-flow.mov`
  and stop with Ctrl-C. Inspect large text, Spanish, Reduce Motion and
  missing Full Access. A patch reviewer cannot see an unprovided recording.
- Use `npm --prefix Evaluation test` for evaluation tooling and
  `bash Service/check.sh` with local test infrastructure for service changes.
  See [testing](testing.md) and [evaluation](../Evaluation/README.md).
- Report the result, evidence, findings accepted or dismissed and device
  checks still pending. Keep signing, deployments, App Store submissions
  and production writes under explicit owner control.

Xcode MCP is optional. If an Opus implementation session needs editor
diagnostics and Xcode has granted access, launch only that session with
`claude --model claude-opus-5-6 --mcp-config '{"mcpServers":{"xcode":{"command":"xcrun","args":["mcpbridge"]}}}'`.
The review helper does not require editor access.
