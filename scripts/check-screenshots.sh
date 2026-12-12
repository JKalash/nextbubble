#!/bin/bash
# Real Apple Vision requires access to the macOS image processing services.
# No user images, account, network, simulator or installation are needed.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
xcrun swiftc Shared/{Models,Detection,ChatMemory,ChatCapture,ChatScreenshotOCR,Vault}.swift \
    Tests/ScreenshotChecks.swift -o "$out/ScreenshotChecks"
"$out/ScreenshotChecks"
