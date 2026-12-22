# Test results and release evidence

Open [Swift checks](https://github.com/JKalash/nextbubble/actions/workflows/checks.yml), choose the commit, and open the failed job to see the failing command. Each push and pull request runs the Swift checks, packaging inspections, offline model checks, service tests and synthetic load checks.

Pull requests also run five UI cases, split across three simulators. They cover first launch through Home, missing Full Access, account consent and sign-out, translation retry, and inserting a reviewed reply with undo. Run locally with `bash scripts/check-critical-ui.sh <disposable-simulator-UDID>` on a booted iPhone simulator with XcodeGen. Settings and service responses are simulated.

The full simulator and extended load suites run daily at 02:37 UTC. Choose **Run workflow** to start them manually. They include account and purchase flows, the keyboard, service contracts, rollover and competing billing requests. The simulator cannot confirm an Apple transaction.

## Coverage

Open [Codecov](https://app.codecov.io/gh/JKalash/nextbubble) or the GitHub run summary. The Swift and service jobs save separate LCOV artifacts for seven days. Each report uploads independently using the repository secret `CODECOV_TOKEN` in an isolated upload job. Fork and Dependabot pull requests still generate artifacts without receiving the secret. The initial comparison allows one percentage point of project variation and suggests 80% for changed lines. Both targets are informational while the baseline settles.

To reproduce with Node 24, PostgreSQL and Xcode from the repository root, run

```sh
mkdir -p build/coverage
SWIFT_LCOV="$PWD/build/coverage/swift.info" ./scripts/check.sh
SERVICE_LCOV="$PWD/build/coverage/service.info" bash Service/check.sh
python3 scripts/coverage.py build/coverage/swift.info
python3 scripts/coverage.py build/coverage/service.info
```

The first local baseline covers 3,238 of 4,341 lines across 16 Swift files and 2,316 of 2,332 across nine loaded service modules. Only sources exercised or compiled by those two commands enter the denominator. Simulator UI, other standalone binaries, unloaded Node entry points and deployment scripts are outside this baseline.

## Blind bilingual benchmark

Use the [recorded meaning study](../Evaluation/profile-study.md#speaker-and-commitment-checks) and verify its SHA-256. Give a fluent English and Spanish reviewer the offline HTML file without route labels. Ask them to rate all candidates independently and export the votes. Keep the recording and votes outside Git.

```sh
node Evaluation/meaning-review.mjs --luna page es "$work/meaning.jsonl" "$work/review.html"
node Evaluation/bilingual-benchmark.mjs "$work/meaning.jsonl" "$work/votes.json"
```

The benchmark compares two prompts on 24 fictional sources. Each direction must have complete ratings, zero meaning errors for the candidate and at least as many drafts ready unchanged as the baseline. A skip or uncertain rating leaves the comparison incomplete. A nonzero exit means the benchmark did not pass. CI exercises the scorer with synthetic votes. Human votes and [independent release evaluation](../Evaluation/README.md) remain separate.

## Purchase rehearsal

Follow [shipping checks](shipping.md) for the exact QA revision and confirm the build is internal only. Record the build, iOS version and pass or fail for each step in a private test log. Omit customer identifiers and payment data.

1. Install through internal TestFlight on a dedicated iPhone with a test account. Verify the app and keyboard use the QA service.
2. Check both plan selections, localized terms and eligibility before starting any trial. Cancel once and verify access stays locked.
3. With the tester's approval, complete a sandbox transaction. Verify server access, companion and keyboard agree, including after relaunch.
4. Test restore after reinstall, expiry, refund, switching accounts and second-device recovery with the [sandbox checklist](revenuecat-sandbox.md). Record failures and keep real sales disabled until reviewed.
