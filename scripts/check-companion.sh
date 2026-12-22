#!/bin/bash
# Builds an isolated hosted app with simulated Apple authorization and network responses.
set -euo pipefail
cd "$(dirname "$0")/.."
device=${1:?Specify a dedicated iPhone simulator UDID}
source scripts/lock-simulator.sh "$device"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cp -R App CaptureShare Hosted Keyboard Shared Tests/CompanionUI project.yml hosted.yml "$out/"
mkdir -p "$out/Config"
cp Config/*.plist Config/Signing.xcconfig Config/Shared.entitlements "$out/Config/"
cp Tests/AccountHarness/BubbleprintFixture.swift "$out/Hosted/App/"
cp Tests/AccountHarness/AppleFixture.swift "$out/Hosted/App/"
cp Tests/AccountHarness/AccountFixture.swift "$out/Hosted/Shared/"
if [[ "${PURCHASE_QA_ONLY:-}" == 1 ]]; then
  cp revenuecat-sandbox.yml Config/PurchaseQA.resolved "$out/"
  cp Tests/AccountHarness/PurchaseAccountTests.swift "$out/CompanionUI/"
  python3 Tests/AccountHarness/fixture-offers.py "$out"
fi
cd "$out"
# Patch only the temporary copy. Keep release targets completely free of test flags.
python3 - <<'PYTHON'
from pathlib import Path
def replace_once(path, before, after):
    file = Path(path)
    body = file.read_text()
    assert body.count(before) == 1, f"Update fixture for {path}"
    file.write_text(body.replace(before, after))
# Use the app's one initializer. Fixtures never need a live crash client.
replace_once("App/NextBubbleApp.swift",
             'init() { CrashDiagnostics.update() }',
             'init() { if ProcessInfo.processInfo.environment["CHECK_LEARNING"] == nil { AccountFixture.prepareFirstShare() }; BubbleprintFixture.prepare() }')
replace_once("App/NextBubbleApp.swift",
             '            HomeView()',
             '            Group { if let status = BubbleprintFixture.status { Text(verbatim: status).accessibilityIdentifier("fixture.status") } else { HomeView() } }')
replace_once("App/NextBubbleApp.swift",
             '@State private var message = ""',
             '@State private var message = AccountFixture.initialSavedMessage')
replace_once("Shared/Vault.swift",
             'static let host = Bundle.main.object(forInfoDictionaryKey: "NBSERVICE_HOST") as? String ?? ""',
             'static let host = ProcessInfo.processInfo.environment["ACCOUNT_FIXTURE_HOST"] ?? ""')
# Each practice fixture simulates a separate installation. The same host
# survives relaunch inside a test, including the guest profile. Only patch
# this temporary copy, never the app's shared offline Keychain namespace.
replace_once("Shared/Vault.swift",
             'private static let offlineScope = "NextBubble v2 offline "',
             'private static let offlineScope = "NextBubble v2 offline " + host + " "')
replace_once("Shared/AIClient.swift", 'config.urlCache = nil',
             'config.protocolClasses = [AccountFixture.self]\n        config.urlCache = nil')
replace_once("App/ConversationCaptureView.swift",
             'UIPasteboard.general',
             'UIPasteboard.withUniqueName()')
PYTHON
cat > ui.yml <<'EOF'
include:
  - hosted.yml
name: CompanionTest
settings:
  base:
    TRANSLATE_BUNDLE_BASE: org.nextbubble.offline-companion-tests
    SWIFT_ACTIVE_COMPILATION_CONDITIONS: "$(inherited) NEXTBUBBLE_HOSTED ONBOARDING_TESTS"
targets:
  NextBubble:
    settings:
      base:
        CODE_SIGN_ENTITLEMENTS: Config/Shared.entitlements
        NEXTBUBBLE_PRIVACY_URL: https://privacy.invalid/
        # Fictional account caps match AccountFixture.account. Never set release pricing here.
        NEXTBUBBLE_DAILY_ALLOWANCE: "10 replies, 2 second opinions and 40 translations"
  CompanionUITests:
    type: bundle.ui-testing
    platform: iOS
    sources: [CompanionUI]
    dependencies:
      - target: NextBubble
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: org.nextbubble.offline-companion-tests.ui
        GENERATE_INFOPLIST_FILE: YES
        TEST_TARGET_NAME: NextBubble
schemes:
  NextBubble:
    test:
      targets: [CompanionUITests]
EOF
if [[ "${PURCHASE_QA_ONLY:-}" == 1 ]]; then
  sed -i '' -e 's/^  - hosted.yml$/  - revenuecat-sandbox.yml/' \
    -e '/^        NEXTBUBBLE_PRIVACY_URL:/a\
        NEXTBUBBLE_RC_PUBLIC_KEY: appl_synthetic\
        NEXTBUBBLE_RC_MONTHLY_SKU: test.month\
        NEXTBUBBLE_RC_ANNUAL_SKU: test.year
' ui.yml
fi
xcodegen generate --spec ui.yml
result=0
set --
# ONLY_TESTS="Class/testName Class/testName" reruns specific cases.
for case in ${ONLY_TESTS:-}; do set -- "$@" "-only-testing:CompanionUITests/$case"; done
if [[ "${FIRST_RUN_ONLY:-}" == 1 ]]; then set -- -only-testing:CompanionUITests/FirstRunTests -only-testing:CompanionUITests/OpeningTests; fi
if [[ "${ACCOUNT_ONLY:-}" == 1 ]]; then set -- -only-testing:CompanionUITests/AccountTests; fi
if [[ "${SETUP_ONLY:-}" == 1 ]]; then set -- -only-testing:CompanionUITests/SetupTests; fi
if [[ "${GROUP_ONLY:-}" == 1 ]]; then set -- -only-testing:CompanionUITests/AccountTests/testGroupDraftFromPrivateExchange; fi
if [[ "${PRACTICE_ONLY:-}" == 1 ]]; then
  set -- -only-testing:CompanionUITests/UX/testPersonalPractice \
    -only-testing:CompanionUITests/UX/testDecliningEditLearningDoesNotReofferGuestPractice \
    -only-testing:CompanionUITests/UX/testApprovedPracticeTransfersWithoutAnotherQuestion \
    -only-testing:CompanionUITests/UX/testEraseBeforeSignInDiscardsPracticeAndRefreshesSignIn \
    -only-testing:CompanionUITests/UX/testSignOutKeepsPracticeOnTheAccount \
    -only-testing:CompanionUITests/UX/testPracticeRewritesStayWithTheirOwnChoice \
    -only-testing:CompanionUITests/UX/testBrowsePracticeIdeasBeforeInserting \
    -only-testing:CompanionUITests/UX/testBrowsePracticeIdeasWithLargerText \
    -only-testing:CompanionUITests/UX/testSponsoredPractice \
    -only-testing:CompanionUITests/UX/testIdenticalPracticeWordingAllowsAnEditWithoutVoting \
    -only-testing:CompanionUITests/UX/testPreferenceIsOptionalAndForgettable \
    -only-testing:CompanionUITests/UX/testFilteredExerciseDoesNotOfferEmptyTransfer \
    -only-testing:CompanionUITests/UX/testFilteredPracticeOnlyEnablesEditLearning \
    -only-testing:CompanionUITests/UX/testFinishPracticeProtectsUnsentDraft \
    -only-testing:CompanionUITests/UX/testPracticeLimitPreservesDraftAndFinishesOffline \
    -only-testing:CompanionUITests/SetupTests/testGuidedSetupAndResume \
    -only-testing:CompanionUITests/SetupTests/testBackFollowsSkippedStepsAndChecklistPrerequisites
fi
if [[ "${PURCHASE_QA_ONLY:-}" == 1 ]]; then
  lock=CompanionTest.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved
  mkdir -p "$(dirname "$lock")"
  cp PurchaseQA.resolved "$lock"
  set -- -onlyUsePackageVersionsFromResolvedFile -only-testing:CompanionUITests/PurchaseAccountTests
fi
if [[ "${COPY_UI:-}" == 1 ]]; then set -- -only-testing:CompanionUITests/SetupTests/testCopyMeaningShownBeforeInsert -only-testing:CompanionUITests/LanguageTests/testSpanishFirstRunReadsEnglishAndInsertsOnlyEnglish -only-testing:CompanionUITests/FirstRunTests/testOnePathFromFirstReplyToHome; fi
if [[ "${VOICE_COPY_UI:-}" == 1 ]]; then set -- -only-testing:CompanionUITests/SetupTests/testCopyMeaningShownBeforeInsert -only-testing:CompanionUITests/FirstRunTests/testSkipAndDiscoverOnDaySeven -only-testing:CompanionUITests/OpeningTests/testOfflinePracticeShowsOwnPatternsBeforeSavingAnything; fi
if [[ "${BUBBLEPRINT_WORDS_UI:-}" == 1 ]]; then set -- -only-testing:CompanionUITests/VoiceEditTests/testBubbleprintPersonalVocabulary; fi
if [[ "${BUBBLEPRINT_QR_UI:-}" == 1 ]]; then set -- -only-testing:CompanionUITests/VoiceEditTests/testBubbleprintQRRoundTrip -only-testing:CompanionUITests/VoiceEditTests/testBubbleprintSharingSurvivesRestart; fi
if [[ "${BUBBLEPRINT_UI:-}" == 1 ]]; then set -- -only-testing:CompanionUITests/VoiceEditTests/testBubbleprintPersonalVocabulary -only-testing:CompanionUITests/VoiceEditTests/testBubbleprintQRRoundTrip -only-testing:CompanionUITests/VoiceEditTests/testBubbleprintSharingSurvivesRestart -only-testing:CompanionUITests/OpeningTests/testSponsoredMayaReceivesOnlyThisThreadInSpeakerOrder -only-testing:CompanionUITests/OpeningTests/testOfflinePracticeShowsOwnPatternsBeforeSavingAnything; fi
# Build before booting. A simulator's first start otherwise slows the compiler.
if ! xcodebuild -project CompanionTest.xcodeproj -scheme NextBubble -destination "id=$device" \
    -derivedDataPath "$out/build" "$@" build-for-testing > "$out/build.log" 2>&1; then
  grep -E 'error:' "$out/build.log" | cut -c1-400 || tail -40 "$out/build.log"
  exit 1
fi
xcrun simctl bootstatus "$device" -b >&2
xcodebuild -project CompanionTest.xcodeproj -scheme NextBubble -destination "id=$device" \
    -derivedDataPath "$out/build" -parallel-testing-enabled NO -resultBundlePath "$out/UI.xcresult" \
    "$@" test-without-building > "$out/ui.log" 2>&1 || result=$?
grep -E 'error:|failed|Test Case|TEST SUCCEEDED' "$out/ui.log" | cut -c1-220 | tail -25 || true
if [[ -n "${KEEP_UI_LOG:-}" ]]; then cp "$out/ui.log" "$KEEP_UI_LOG"; fi
# Always list every failure, even when the tail above scrolls past it.
if [[ "${result:-0}" != 0 ]]; then
  echo '--- Failures'
  grep -E "error: |' failed \(" "$out/ui.log" | cut -c1-400 || true
fi
if [[ -n "${SCREENSHOT_DIR:-}" ]]; then
  xcrun xcresulttool export attachments --path "$out/UI.xcresult" --output-path "$SCREENSHOT_DIR" >/dev/null
  if [[ "$result" != 0 ]]; then
    # A gallery run can still use named screenshots from completed, passing cases.
    sed -nE 's/^Test Case .-\[[^.]+\.([A-Za-z0-9_]+) ([A-Za-z0-9_]+)\]. passed .*/\1\/\2()/p' "$out/ui.log" > "$SCREENSHOT_DIR/passed.txt"
  fi
fi
exit "$result"
