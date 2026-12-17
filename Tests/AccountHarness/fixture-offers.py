"""Replace only the sandbox transport in an isolated simulator project."""
from pathlib import Path
import sys

root = Path(sys.argv[1]).resolve()
assert (root / "CompanionUI/PurchaseAccountTests.swift").is_file()
assert not (root / ".git").exists()
source = root / "Hosted/App/RevenueCatSandbox.swift"
body = source.read_text()
for method, response in (
    ("load", """if let state = ProcessInfo.processInfo.environment["FIXTURE_OTHER_DEVICE"], state != "late" {
            throw Issue.existingPurchase
        }
        return fixtureOffers(session)"""),
    ("purchase", """if ProcessInfo.processInfo.environment["FIXTURE_OTHER_DEVICE"] == "late" {
            throw Issue.existingPurchase
        }
        if ProcessInfo.processInfo.environment["FIXTURE_TRIAL_EXPIRES"] == "1", !Self.fixtureTrialExpired {
            Self.fixtureTrialExpired = true
            throw Issue.changedOffer
        }
        return nil"""),
    ("restore", "throw Issue.unavailable"),
):
    start = body.index("    func " + method + "(")
    brace = body.index("{", start)
    end = body.index("\n    }", brace)
    body = body[:brace+1] + "\n        " + response + body[end:]
source.write_text(body + "\n" + Path(__file__).with_name("OfferFixture.swift").read_text())
