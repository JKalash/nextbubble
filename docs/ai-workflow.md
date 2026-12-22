# NextBubble review workflow

Whoever Joe assigns owns the task, one writer at a time. Agree on the
expected result and what must stay unchanged. For a handoff, share the
branch, changes, tests and remaining questions before the next writer starts.

Require a second review only for **payments, privacy, login or typed text**.
Other reviews are optional. Choose an independent reviewer, such as Opus for
correctness or Neon for UX. A teammate can review locally if sharing is unsafe.

## Preview from the repository root

Stage selected hunks with `git add -p`. Pass exact filenames, including deletions.

```sh
./scripts/ai-review.py opus 'Retry preserves the draft' Keyboard/KeyboardViewController.swift
```

For committed branch changes, refresh the remote reference and preview from
the merge base with origin/main to HEAD. Omit paths to review the whole branch.

```sh
git fetch origin main
./scripts/ai-review.py neon 'Explain retry clearly' --branch --include CONTRIBUTING.md
```

Each hunk includes up to 60 lines on either side. Repeat `--include PATH` for
whole files from the index (staged mode) or HEAD (branch mode). Unstaged edits
stay out. Use smaller selections if the combined text exceeds 200 KB.

## Approve and verify

Inspect warnings at the top, context and deletions. The ID covers warnings too.
Detection is heuristic. Never share real chats, credentials or production data.
With Joe's permission, repeat the command with `--send PREVIEW_ID` using the
printed ID. A changed payload requires a new preview. External CLIs may retain data.

Verify findings against the code, add regression tests where practical and
follow [testing](testing.md). Report unresolved risks and failed reviews.
Publishing and production changes require separate authorization.
