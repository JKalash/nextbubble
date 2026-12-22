# NextBubble development

Read CONTRIBUTING.md and SECURITY.md before changes. Use docs/testing.md for
test selection and docs/ai-workflow.md for reviewer commands.

- Codex owns implementation, tests and integration by default. Keep one writer
  per task. If the user assigns another writer, switch roles explicitly.
- Start from current origin/main on a task branch. Preserve existing work.
  Agree on the observable result and what must stay unchanged.
- Use only synthetic conversations. Leave PrivateData, data_request-*,
  credentials, signing files and production data out of agent context.
- When the user requests team review, use Opus for correctness and add
  Neon for significant user-visible changes. Share only inspected, authorized
  material. Do not send code externally without permission.
- Verify findings against the actual code. Add a regression test when possible.
  Report checks run, unresolved risks and any skipped reviews.
- Keep publishing, production changes, paid transactions and releases separate
  from implementation. Wait for explicit user direction for those actions.
