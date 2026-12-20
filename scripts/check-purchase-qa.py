"""Inspect a synthetic simulator build or a signed Apple purchase QA export."""
import argparse
import hashlib
import re
from archive_review import validate
from bundle_resources import inspect_resources
from pathlib import Path
import plistlib


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def check_privacy(app):
    # Compare against the independently checked free build's source. Only
    # purchase history and billing analytics should differ in the companion.
    base = Path(__file__).resolve().parents[1] / "App" / "PrivacyInfo.xcprivacy"
    expected = plistlib.loads(base.read_bytes())
    rows = expected["NSPrivacyCollectedDataTypes"]
    for row in rows:
        if row["NSPrivacyCollectedDataType"] == "NSPrivacyCollectedDataTypeUserID":
            row["NSPrivacyCollectedDataTypePurposes"].append("NSPrivacyCollectedDataTypePurposeAnalytics")
    rows.append({
        "NSPrivacyCollectedDataType": "NSPrivacyCollectedDataTypePurchaseHistory",
        "NSPrivacyCollectedDataTypeLinked": True,
        "NSPrivacyCollectedDataTypePurposes": ["NSPrivacyCollectedDataTypePurposeAppFunctionality",
                                               "NSPrivacyCollectedDataTypePurposeAnalytics"],
        "NSPrivacyCollectedDataTypeTracking": False,
    })
    actual = plistlib.loads((app / "PrivacyInfo.xcprivacy").read_bytes())
    require(actual == expected, "Review account-linked purchase disclosures")
    sdk = app / "RevenueCat_RevenueCat.bundle" / "PrivacyInfo.xcprivacy"
    require(sdk.is_file(), "Missing purchase SDK privacy manifest")
    for path in (app / "PlugIns").rglob("PrivacyInfo.xcprivacy"):
        manifest = plistlib.loads(path.read_bytes())
        require(all(row.get("NSPrivacyCollectedDataType") != "NSPrivacyCollectedDataTypePurchaseHistory"
                    for row in manifest.get("NSPrivacyCollectedDataTypes", [])),
                "Purchase history declared by an extension")


def inspect(app, signed=None):
    base = "com.jkalash.nextbubble" if signed else "org.example.nextbubble.purchaseqa"
    if signed:
        production = getattr(signed, "production", False)
        problems = validate(app, team=signed.team, service_host=signed.service_host, bundle_id=base,
                            privacy_url=signed.privacy_url, revision=signed.revision, build=signed.build,
                            purchase=True, sponsored_practice=signed.sponsored_practice,
                            practice_host=signed.practice_host, trial_first=signed.trial_first,
                            production_release=production)
        require(not problems, "Export checks failed\n" + "\n".join(problems))
        if not production:
            skus = (signed.monthly_sku, signed.annual_sku)
            require(len(set(skus)) == 2 and all(re.fullmatch(r"[a-zA-Z0-9_.-]{1,100}", sku)
                    and sku not in ("test.month", "test.year") for sku in skus), "Expected distinct Apple IDs")

    require(not inspect_resources(app, purchase=True), "Unexpected or unreadable purchase QA resource")
    extensions = list(app.glob("PlugIns/*.appex"))
    require(len(extensions) == 2, "Expected both extensions")
    expected = {base + suffix for suffix in ("", ".keyboard", ".capture")}
    fixture = {"NBRevenueCatPublicKey": "appl_synthetic", "NBRevenueCatMonthlySKU": "test.month",
               "NBRevenueCatAnnualSKU": "test.year"}
    # Localized copy changes independently of the subscription controls.
    # Require the same controls exercised by the simulator checkout tests.
    controls = (b"subscription.offer.terms", b"subscription.offer.dailyLimits")
    for bundle in [app, *extensions]:
        info = plistlib.loads((bundle / "Info.plist").read_bytes())
        if not signed:
            require((bundle == app or ("NBPracticeHost" not in info and "NBSponsoredPractice" not in info))
                    and info.get("NBPracticeHost", "") == "" and info.get("NBSponsoredPractice", "") in ("", "NO"),
                    "No practice configuration in purchase fixtures")
        identifier = info["CFBundleIdentifier"]
        require(identifier in expected and (bundle == app) == (identifier == base),
                "Unexpected bundle identifier")
        expected.remove(identifier)
        settings = {key: value for key, value in info.items() if key.startswith("NBRevenueCat") and value}
        executable = bundle / info["CFBundleExecutable"]
        require(executable.parent == bundle and executable.is_file(), "Invalid bundle executable")
        binary = executable.read_bytes()
        if bundle == app:
            if signed:
                key = settings.get("NBRevenueCatPublicKey")
                require(isinstance(key, str) and re.fullmatch(r"appl_[A-Za-z0-9_-]{16,128}", key)
                        and hashlib.sha256(key.encode()).hexdigest() == signed.sdk_key_sha256,
                        "Expected the reviewed public Apple SDK key")
                if getattr(signed, "production", False):
                    expected_settings = {"NBRevenueCatPublicKey": key}
                    if getattr(signed, "weekly_sku", None):
                        expected_settings["NBRevenueCatWeeklySKU"] = signed.weekly_sku
                    if signed.monthly_sku:
                        expected_settings["NBRevenueCatMonthlySKU"] = signed.monthly_sku
                    if signed.annual_sku:
                        expected_settings["NBRevenueCatAnnualSKU"] = signed.annual_sku
                    require(settings == expected_settings, "Unexpected Apple product mapping")
                else:
                    require(settings == {"NBRevenueCatPublicKey": key, "NBRevenueCatMonthlySKU": signed.monthly_sku,
                                         "NBRevenueCatAnnualSKU": signed.annual_sku}, "Unexpected Apple product mapping")
            else:
                require(settings == fixture, "Expected only synthetic QA settings")
            require(all(marker in binary for marker in (b"RevenueCatSandbox", b"api.revenuecat.com",
                    *controls)), "Missing sandbox adapter or SDK")
            require(b"Use the NextBubble account you purchased with" not in binary,
                    "Unexpected direct StoreKit adapter")
        else:
            require(not settings, "Configuration leaked into an extension")
            require(not any("revenuecat" in path.name.lower() for path in bundle.rglob("*")),
                    "RevenueCat resources in an extension")
            require(not any(marker in binary for marker in (b"RevenueCat", b"api.revenuecat.com",
                    b"StoreKit.framework/StoreKit", *controls, b"appl_synthetic")),
                    "Billing code in an extension")

    check_privacy(app)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    modes = parser.add_mutually_exclusive_group(required=True)
    modes.add_argument("--fixture", action="store_true", help="Unsigned simulator with synthetic settings")
    modes.add_argument("--signed", action="store_true", help="Inspect the exported, signed iPhone app")
    parser.add_argument("--sponsored-practice", action="store_true")
    parser.add_argument("--trial-first", action="store_true", help="Expect trial-first onboarding in the signed app")
    parser.add_argument("--production", action="store_true", help="Verify an App Store production release with dynamic RevenueCat offerings")
    parser.add_argument("--practice-host", help="Reviewed EU practice host, separate from the billing service")
    parser.add_argument("--weekly-sku")
    options = ("team", "service-host", "privacy-url", "build", "revision", "monthly-sku", "annual-sku", "sdk-key-sha256")
    for option in options:
        parser.add_argument("--" + option)
    args = parser.parse_args()
    if args.trial_first and not args.signed:
        parser.error("--trial-first requires a signed export")
    if args.production and not args.signed:
        parser.error("--production requires a signed export")
    if not args.production and (args.sponsored_practice != (args.practice_host is not None) or (args.sponsored_practice and not args.signed)):
        parser.error("Use --practice-host and --sponsored-practice together in signed purchase QA only")
    required_options = ("team", "service-host", "privacy-url", "build", "revision", "sdk-key-sha256") if args.production else options
    for option in (*options, "weekly-sku"):
        supplied = getattr(args, option.replace("-", "_")) is not None
        if args.signed and option in required_options and not supplied:
            parser.error("--signed requires --" + option)
        if supplied and not args.signed:
            parser.error("--" + option + " is unavailable in fixture mode")
    inspect(args.app, args if args.signed else None)
    if args.signed:
        print("Signed purchase QA export passed local checks. Apple transactions still need verification.")
    else:
        print("Purchase QA fixture passed. Billing is confined to the companion.")
