# NextBubble development

Read CONTRIBUTING.md and SECURITY.md before changes. Use docs/testing.md for
test selection and docs/ai-workflow.md for collaboration and review.

- Whoever Joe assigns owns it, one writer per file at a time.
- Choose the smallest useful team yourself. Handle routine and well-specified
  work solo. Pair on ambiguous bugs or substantial features. Bring Codex,
  Claude and Gemini together for consequential architecture, product, AI,
  onboarding or pricing decisions. Follow Joe's explicit choice of scope.
- For a pair or trio, run scripts/ai-team.py before choosing a solution.
  The agent Joe contacted leads this task and runs the turns. Never ask Joe
  to relay prompts. Share the board link and actual contributions. Have peers
  challenge assumptions, then implement distinct pieces or experiments.
  Exchange evidence during the work, integrate and test before requesting review.
  If a peer is unavailable, report it and keep working on independent pieces.
- When authorized to open or update a team PR, include who built each part,
  what changed after discussion, checks and unresolved disagreements. Keep the
  private board local. Never represent a model contribution as a GitHub approval.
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
