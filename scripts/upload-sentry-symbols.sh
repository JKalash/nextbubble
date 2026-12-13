#!/bin/bash
set -euo pipefail
: "${1:?Pass the dSYMs directory from the exact distributed xcarchive}"
: "${SENTRY_ORG:?Set the Sentry organization slug}"
: "${SENTRY_PROJECT:?Set the Sentry project slug}"
test -d "$1"
# Uses an existing CLI login or CI credential; never embeds a token in the app.
# Limit the scan to the supplied archive's symbols, without uploading source files.
sentry debug-files upload "$1" --type dsym --no-sources --wait=60
