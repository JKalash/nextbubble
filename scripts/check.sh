#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
shared=(Shared/{ReplyKeyboard,AIClient,Models,Detection,ChatMemory,ChatCapture,ChatScreenshotOCR,Vault,Conversation,VoiceBank,VoiceLearning,VoiceReplies}.swift)
for suite in Core Voice Typing Metrics; do
  xcrun swiftc "${shared[@]}" App/ReplyComparison.swift App/PracticeChat.swift "Tests/${suite}Checks.swift" -o "$out/$suite"
  "$out/$suite" "$out/no-private-bank.json"
done
xcrun swiftc -j 1 -D NEXTBUBBLE_HOSTED "${shared[@]}" \
    Hosted/Shared/Access.swift Tests/HostedInputChecks.swift -o "$out/HostedInputs"
"$out/HostedInputs"

xcrun swiftc App/Diagnostics/UsageAnalytics.swift Tests/AnalyticsChecks.swift -o "$out/Analytics"
"$out/Analytics"
