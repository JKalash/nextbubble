#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
for suite in Core Voice; do
  xcrun swiftc Shared/{AIClient,Models,Detection,ChatMemory,ChatCapture,ChatScreenshotOCR,Vault,Conversation,VoiceBank,VoiceLearning,VoiceReplies}.swift App/ReplyComparison.swift "Tests/${suite}Checks.swift" -o "$out/$suite"
  "$out/$suite" "$out/no-private-bank.json"
done
