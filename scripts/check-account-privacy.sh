#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
xcrun swiftc -j 1 -parse-as-library Hosted/App/AccountPrivacy.swift Tests/AccountPrivacyChecks.swift -o "$out/check"
"$out/check"
