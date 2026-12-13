#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${1:?Pass the DerivedData directory used to build NextBubble}"
framework="$1/SourcePackages/artifacts/sentry-cocoa/Sentry/Sentry.xcframework/macos-arm64_arm64e_x86_64"
test -d "$framework/Sentry.framework"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
xcrun swiftc -F "$framework" -framework Sentry App/Diagnostics/CrashDiagnostics.swift Tests/CrashDiagnosticsChecks.swift -o "$out/check"
"$out/check"
