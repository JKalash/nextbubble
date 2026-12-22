# NextBubble development

Read CONTRIBUTING.md and SECURITY.md before changes. Use docs/testing.md for
test selection and docs/ai-workflow.md for reviewer commands.

- Whoever Joe assigns owns it, one writer at a time.
- Start from current origin/main on a task branch. Preserve existing work.
  Agree on the observable result and what must stay unchanged.
- Use only synthetic conversations. Leave PrivateData, data_request-*,
  credentials, signing files and production data out of agent context.
- Require an independent second review only for changes to payments,
  privacy, login or typed text. Other reviews are optional. Share only
  inspected material with explicit permission for external review.
- Verify findings against the actual code. Add a regression test when possible.
  Report checks run, unresolved risks and any skipped reviews.
- Keep publishing, production changes, paid transactions and releases separate
  from implementation. Wait for explicit user direction for those actions.
