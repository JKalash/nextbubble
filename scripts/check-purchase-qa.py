"""Inspect a Release simulator build with the synthetic settings in docs/revenuecat-sandbox.md."""
import argparse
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


def inspect(app):
    require(not inspect_resources(app, purchase=True), "Unexpected or unreadable purchase QA resource")
    extensions = list(app.glob("PlugIns/*.appex"))
    require(len(extensions) == 2, "Expected both extensions")
    expected = {"org.example.nextbubble.purchaseqa" + suffix for suffix in ("", ".keyboard", ".capture")}
    fixture = {"NBRevenueCatPublicKey": "appl_synthetic", "NBRevenueCatMonthlySKU": "test.month",
               "NBRevenueCatAnnualSKU": "test.year"}
    for bundle in [app, *extensions]:
        info = plistlib.loads((bundle / "Info.plist").read_bytes())
        identifier = info["CFBundleIdentifier"]
        require(identifier in expected and (bundle == app) == identifier.endswith(".purchaseqa"),
                "Unexpected bundle identifier")
        expected.remove(identifier)
        settings = {key: value for key, value in info.items() if key.startswith("NBRevenueCat")}
        executable = bundle / info["CFBundleExecutable"]
        require(executable.parent == bundle and executable.is_file(), "Invalid bundle executable")
        binary = executable.read_bytes()
        if bundle == app:
            require(settings == fixture, "Expected only synthetic QA settings")
            require(all(marker in binary for marker in (b"RevenueCatSandbox", b"api.revenuecat.com",
                    b"Check sandbox offers", b"Pro daily allowance")), "Missing sandbox adapter or SDK")
            require(b"Use the NextBubble account you purchased with" not in binary,
                    "Unexpected direct StoreKit adapter")
        else:
            require(not settings, "Configuration leaked into an extension")
            require(not any("revenuecat" in path.name.lower() for path in bundle.rglob("*")),
                    "RevenueCat resources in an extension")
            require(not any(marker in binary for marker in (b"RevenueCat", b"api.revenuecat.com",
                    b"StoreKit.framework/StoreKit", b"Check sandbox offers", b"Pro daily allowance", b"appl_synthetic")),
                    "Billing code in an extension")

    check_privacy(app)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    inspect(parser.parse_args().app)
    print("Purchase QA fixture passed. Billing is confined to the companion.")
