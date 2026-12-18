#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
flags=()
objects=()
if [[ -n "${SWIFT_LCOV:-}" ]]; then
  flags=(-profile-generate -profile-coverage-mapping)
  export LLVM_PROFILE_FILE="$out/%m.profraw"
fi
shared=(Shared/{ReplyKeyboard,AIClient,Models,Detection,ChatMemory,ChatCapture,ChatScreenshotOCR,Vault,Conversation,VoiceBank,Bubbleprint,VoiceLearning,VoiceReplies}.swift)
for suite in Core Voice Typing Metrics; do
  xcrun swiftc ${flags[@]+"${flags[@]}"} "${shared[@]}" App/ReplyComparison.swift App/PracticeChat.swift "Tests/${suite}Checks.swift" -o "$out/$suite"
  "$out/$suite" "$out/no-private-bank.json"
done
xcrun swiftc ${flags[@]+"${flags[@]}"} -j 1 -D NEXTBUBBLE_HOSTED "${shared[@]}" \
    Hosted/Shared/Access.swift Tests/HostedInputChecks.swift -o "$out/HostedInputs"
"$out/HostedInputs"

xcrun swiftc ${flags[@]+"${flags[@]}"} App/Diagnostics/UsageAnalytics.swift Tests/AnalyticsChecks.swift -o "$out/Analytics"
"$out/Analytics"

xcrun swiftc App/BubbleprintEnvelope.swift Tests/BubbleprintEnvelopeChecks.swift -o "$out/BubbleprintEnvelope"
"$out/BubbleprintEnvelope"

if [[ -n "${SWIFT_LCOV:-}" ]]; then
  xcrun llvm-profdata merge -sparse "$out"/*.profraw -o "$out/checks.profdata"
  for suite in Voice Typing Metrics HostedInputs Analytics; do
    objects+=(-object "$out/$suite")
  done
  xcrun llvm-cov export "$out/Core" "${objects[@]}" -format=lcov \
    -instr-profile="$out/checks.profdata" -ignore-filename-regex='/Tests/' > "$SWIFT_LCOV"
  grep -q '^SF:.*Shared/' "$SWIFT_LCOV"
fi
