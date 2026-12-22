# NextBubble AI workflow

Handle routine work solo. Pair for tricky bugs or substantial features. Bring all
three in for consequential decisions. The agent Joe contacted runs the workflow.
Use `codex`, `claude` or `gemini` as lead. Each peer needs its signed-in CLI
(`codex`, `claude` or `agy`). Report any missing teammate and the work left open.

## Shared board

From the repository root, pick a fresh task name. Omit `--peer` for all three.
The board lives in Git's common directory so worktrees share it. Give Joe the link.

```sh
team=./scripts/ai-team.py
$team retry start 'Retry keeps the original until Replace. Preserve Undo.' --lead codex --peer claude
$team retry status
$team retry turn  # preview the next peer prompt
$team retry turn 'Try a second failure before success.'  # on the lead’s turn
```

Follow Next until each person has proposed an experiment and challenged a teammate.
Keep turns short. Reframe the question if a counterexample changes the goal.
Record disagreements and one example that tests the pieces together.

```sh
$team retry decide 'Retry previews. Check the original after retry and undo.' --own claude=Keyboard/KeyboardViewController.swift --own codex=Tests/KeyboardUI/KeyboardUI.swift
$team retry build claude --include Shared/Conversation.swift
$team retry note 'The selection path must still offer Replace selection.'
$team retry check -- bash scripts/check-keyboard-ui.sh "$UDID" testDraftRetryKeepsOriginalAndReview
```

The lead edits locally. Peers edit copies of owned files from HEAD. Inspect each
patch, run `git apply --check PATH`, then `git apply PATH`. Share findings via `note`
and commit before passing changed files via `--include`. Rebuild if needed. Run
`check` on a clean integrated commit. Later edits make the result stale in `status`.

## Independent review and sharing

Require a fresh independent review for payments, privacy, login or typed text.
Other reviews are optional. Review locally when external sharing is unsafe.

```sh
./scripts/ai-review.py opus 'Retry preserves the draft' Keyboard/KeyboardViewController.swift
git fetch origin main && ./scripts/ai-review.py neon 'Explain retry clearly' --branch --include CONTRIBUTING.md
```

Review staged paths or the committed branch diff with 60 lines of context per side.
Repeat `--include` for whole files. Keep prompts within 200 KB. For any external
turn, build or review, inspect the preview and warnings. With Joe's permission
repeat the same command with `--send PREVIEW_ID`. A new note changes build previews.
Filters can miss secrets and CLIs may retain data. Only use synthetic examples.
Keep private data, credentials and signing files out. Follow [testing](testing.md).
Publishing and production changes require separate authorization.
