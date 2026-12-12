# Contributing to NextBubble

Open the checked-in Xcode project on macOS. The [setup guide](README.md#set-up-the-development-build) covers signing for a device. Keep team IDs and provisioning changes local.

| Directory | Responsibility |
| --- | --- |
| App | Setup, practice chat, conversation review and settings |
| Keyboard | Typing, suggestion controls and insertion |
| CaptureShare | Screenshot share extension |
| Shared | OCR, context selection, Keychain storage and model requests |
| Tests | Standalone Swift checks with simulated HTTP responses |

Run `./scripts/check.sh` before submitting changes. Build the NextBubble scheme too. When adding files, update target membership in both the project and `project.yml`.

For keyboard changes, test ordinary typing without Full Access and confirm that tap-only mode waits for a request. For capture changes, try correcting a speaker and discarding a screenshot. Use invented content throughout.

Describe what changed and how you tested it. Review `git diff --cached` for personal data. Report sensitive bugs [privately](SECURITY.md).
