"""Common archive checks for hosted apps. The free pilot disallows billing by default."""
from bundle_resources import inspect_resources
import json
from pathlib import Path
import plistlib
import re
import subprocess
from urllib.parse import urlparse


def pilot_allowance():
    # The EU template permits no per-account overrides. Keep the text in
    # the signed export tied to the same defaults as the packaged service.
    source = Path(__file__).resolve().parents[1] / "Service" / "free-allowance.json"
    values = json.loads(source.read_text())
    if (set(values) != {"reply", "guidance", "translation"} or
            not all(type(v) is int and 0 < v <= 2**53 - 1 for v in values.values())):
        raise ValueError("Invalid service allowance")
    def count(key, noun):
        n = values[key]
        return f"{n} {noun}" + ("" if n == 1 else "s")
    return (count("reply", "reply request") + ", " + count("guidance", "second opinion")
            + " and " + count("translation", "translation or Polish request") + ". Resets at midnight UTC")


def valid_host(host, fixture):
    blocked = ("invalid", "test", "example", "local", "localhost", "example.com", "example.net", "example.org")
    if not isinstance(host, str) or len(host) > 253:
        return False
    labels = host.lower().split(".")
    return (len(labels) >= 2 and re.fullmatch(r"[a-z]{2,63}", labels[-1]) is not None
            and all(re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", label) for label in labels)
            and (fixture or not any(host.lower() == d or host.lower().endswith("." + d) for d in blocked)))


# Known shared deployments must never be used in the other channel. A
# separately reviewed private endpoint is still supported for either mode.
FREE_BETA_HOST = "nextbubble-api.onrender.com"
PURCHASE_QA_HOST = "nextbubble-purchase-qa.onrender.com"


def valid_service_host(host, *, purchase, sponsored, external_beta=False, production_release=False):
    if not valid_host(host, False):
        return False
    if production_release:
        return purchase and host.lower() != PURCHASE_QA_HOST
    if external_beta and sponsored:
        return not purchase and host == FREE_BETA_HOST
    if host.lower() == FREE_BETA_HOST:
        return not purchase and not sponsored
    if host.lower() == PURCHASE_QA_HOST:
        return purchase
    return True


def valid_practice_host(host, service_host):
    # The reviewed deployment must establish EU residency independently of DNS.
    return (valid_host(host, False) and valid_host(service_host, False)
            and host.lower() not in (FREE_BETA_HOST, PURCHASE_QA_HOST, service_host.lower()))


def signed_entitlements(bundle):
    # Inspect the final exported signature, not just the Xcode configuration.
    # https://developer.apple.com/library/archive/qa/qa1798/_index.html
    def run(*args):
        return subprocess.run(["/usr/bin/codesign", *args, str(bundle)], check=True,
                              capture_output=True, timeout=30).stdout
    run("--verify", "--strict")
    return plistlib.loads(run("-d", "--entitlements", ":-"))


def validate(app, fixture=False, team=None, service_host=None, bundle_id=None, privacy_url=None,
             revision=None, build=None, sponsored_practice=False, *, purchase=False, practice_host=None,
             trial_first=False, external_beta=False, production_release=False):
    issues = []
    def require(ok, what):
        if not ok:
            issues.append(what)

    def plist(bundle, name="Info.plist"):
        try:
            return plistlib.loads((bundle / name).read_bytes())
        except (OSError, plistlib.InvalidFileException, ValueError):
            issues.append(f"{bundle.name} missing or invalid {name}")
            return {}

    require(not external_beta or not purchase, "External beta requires the free pilot")
    if not fixture:
        require(valid_service_host(service_host, purchase=purchase, sponsored=sponsored_practice,
                                   external_beta=external_beta, production_release=production_release),
                "Service host conflicts with the selected billing or practice mode")
    if purchase:
        require(not fixture, "Purchase export requires separate signing checks")
        if not production_release:
            require(sponsored_practice == (practice_host is not None),
                    "Sponsored purchase QA requires both practice flags")
        require(bundle_id == "com.jkalash.nextbubble", "Unexpected purchase app identity")
    if practice_host is not None:
        require(purchase and not fixture and sponsored_practice and valid_practice_host(practice_host, service_host),
                "Expected a distinct reviewed practice host for signed purchase QA only")
    main = plist(app)
    # A missing flag skips the offer even on a correctly signed subscription build.
    if purchase:
        require(main.get("NBTrialFirst") == ("YES" if trial_first else "NO"),
                "Unexpected purchase onboarding mode")
    else:
        require(not trial_first and main.get("NBTrialFirst", "") in ("", "NO"),
                "Free pilot cannot enable trial-first onboarding")
    require(main.get("NBPracticeHost", "") == (practice_host or ""), "Unexpected practice hostname")
    identity = main.get("CFBundleIdentifier", "")
    require(identity, "Missing app identifier")
    sponsored = main.get("NBSponsoredPractice") == "YES"
    require(main.get("NBSponsoredPractice", "") in ("", "NO", "YES"), "Unexpected sponsorship flag")
    require(not fixture or not (sponsored or sponsored_practice), "Fixtures cannot enable sponsored practice")
    if not fixture:
        require(main.get("NBDailyAllowance") == pilot_allowance(),
                "Set NEXTBUBBLE_DAILY_ALLOWANCE for onboarding")
        require(isinstance(revision, str) and re.fullmatch("[0-9a-f]{40}", revision)
                and main.get("NBSourceRevision") == revision, "Expected the reviewed source revision")
        require(isinstance(build, str) and re.fullmatch("[1-9][0-9]{0,8}", build)
                and main.get("CFBundleVersion") == build, "Expected the reviewed pilot build number")
        require(sponsored == sponsored_practice, "Unexpected sponsored practice mode")
        require(identity != "org.example.nextbubble.staging", "Placeholder app identifier")
        require(bundle_id and identity == bundle_id, "Expected the reviewed Apple bundle ID")
        require(privacy_url and main.get("NBPRIVACY_URL") == privacy_url, "Expected the reviewed privacy notice")
        require(isinstance(team, str) and re.fullmatch(r"[A-Z0-9]{10}", team), "Specify the expected Apple team with --team")
        require(valid_host(service_host, False) and service_host == main.get("NBSERVICE_HOST"),
                "Specify the reviewed endpoint with --service-host")
    plugins = list((app / "PlugIns").glob("*.appex"))
    require(len(plugins) == 2, "Expected the keyboard and Share extensions")
    components = [(app, main)] + [(item, plist(item)) for item in plugins]
    ids = {fields.get("CFBundleIdentifier") for _, fields in components}
    require(ids == {identity,identity+".keyboard",identity+".capture"}, "Extension identifiers do not match")
    group = main.get("TranslateAccessGroup", "")
    require(group and group.endswith(identity+".shared"), "Incorrect shared Keychain group")
    # Build 300 was the last Keychain-only release. Checking just for the
    # plist key would silently accept an export that dropped it everywhere.
    legacy = isinstance(build, str) and re.fullmatch(r"[1-9][0-9]{0,2}", build) and int(build) <= 300
    needs_app_group = (not fixture and not legacy) or any(
        "NextBubbleAppGroup" in fields for _, fields in components)
    app_group = "group." + identity
    for item, fields in components:
        if needs_app_group:
            require(fields.get("NextBubbleAppGroup") == app_group, "Inconsistent NextBubble App Group")
        require(fields.get("CFBundleVersion") == main.get("CFBundleVersion"), "Inconsistent build versions")
        require(fields.get("NBSourceRevision") == main.get("NBSourceRevision"), "Inconsistent source revisions")
        require(fields.get("TranslateAccessGroup") == group, "Inconsistent Keychain group")
        identifier = fields.get("CFBundleIdentifier", "")
        if purchase:
            require(fields.get("DTPlatformName") == "iphoneos" and
                    fields.get("CFBundleSupportedPlatforms") == ["iPhoneOS"], "Expected an iPhone device build")
            if not production_release:
                require(not any(value for name, value in fields.items()
                                if name.startswith(("NBSentry", "NBTelemetryDeck")) or name == "CaptureShortcutURL"),
                        "Unexpected analytics or shortcut configuration in purchase QA")
        if not fixture:
            try:
                ent = signed_entitlements(item)
                require(ent.get("com.apple.developer.team-identifier") == team, "Unexpected signing team")
                require(ent.get("get-task-allow") is not True, "Debug signing is enabled")
                app_id = ent.get("application-identifier", "")
                prefix, _, suffix = app_id.partition(".")
                require(re.fullmatch("[A-Z0-9]{10}", prefix) and suffix == identifier,
                        "Signed app identifier mismatch")
                require(group == prefix + "." + identity + ".shared" and group in ent.get("keychain-access-groups", []),
                        "Signature does not grant the expected shared Keychain group")
                if needs_app_group:
                    require(ent.get("com.apple.security.application-groups") == [app_group],
                            "Missing signed NextBubble App Group")
                if item == app:
                    if purchase:
                        require(ent.get("com.apple.developer.devicecheck.appattest-environment") == "production",
                                "Expected the distribution App Attest environment")
                    if sponsored:
                        require(ent.get("com.apple.developer.devicecheck.appattest-environment") == "production",
                                "Sponsored practice requires production App Attest")
                        require(prefix == team, "App Attest app ID prefix must match configured team")
                        require(bool(re.fullmatch(r"[1-9][0-9]{0,8}", str(main.get("CFBundleVersion", "")))),
                                "Invalid sponsored TestFlight build number")
                    require("Default" in ent.get("com.apple.developer.applesignin", []), "Missing signed Apple login capability")
                else:
                    require("com.apple.developer.devicecheck.appattest-environment" not in ent,
                            "Unexpected extension attestation entitlement")
            except (OSError, ValueError, plistlib.InvalidFileException, subprocess.SubprocessError):
                issues.append(f"{item.name} signature or entitlements invalid")
        require("NSPhotoLibraryUsageDescription" not in fields and "NSPhotoLibraryAddUsageDescription" not in fields,
                "Unexpected Photos permissions in the keyboard pilot")
        require("NSMicrophoneUsageDescription" not in fields and "NSSpeechRecognitionUsageDescription" not in fields,
                "Unexpected audio permissions in the keyboard pilot")
        if item != app:
            require("NBPracticeHost" not in fields and "NBSponsoredPractice" not in fields,
                    "Unexpected extension practice configuration")
            ext = fields.get("NSExtension", {})
            kind = "com.apple.share-services" if identifier == identity+".capture" else "com.apple.keyboard-service"
            require(ext.get("NSExtensionPointIdentifier") == kind, "Extension point mismatch")
            attributes = ext.get("NSExtensionAttributes", {})
            if kind == "com.apple.keyboard-service":
                require(attributes.get("RequestsOpenAccess") is True, "Missing keyboard network entitlement request")
                require(attributes.get("IsASCIICapable") is True and attributes.get("PrimaryLanguage") == "en-US",
                        "Unexpected default keyboard layout")
                expected_class = "KeyboardViewController"
            else:
                require(attributes.get("NSExtensionActivationRule") == {"NSExtensionActivationSupportsImageWithMaxCount": 1},
                        "Share extension must accept a single screenshot")
                expected_class = "ScreenshotShareViewController"
            require(ext.get("NSExtensionPrincipalClass", "").endswith("." + expected_class),
                    "Unexpected extension entry point")
        if not purchase:
            require(not any(value for name,value in fields.items() if name.startswith("NBRevenueCat")),
                    "Unexpected RevenueCat configuration in the free pilot")
        exe = item / fields.get("CFBundleExecutable","")
        if exe.is_file() and exe.parent == item and not exe.is_symlink():
            binary = exe.read_bytes()
            # Verify the actual account entry and free exit, independent of
            # language. A compiler flag alone does not prove they shipped.
            preview = (b"account.betaPlans", b"beta.continueFree")
            if external_beta and item == app:
                require(all(key in binary for key in preview), "Missing free TestFlight preview controls")
            elif item != app or not fixture:
                require(not any(key in binary for key in preview), "Unexpected free TestFlight preview controls")
            markers = (b"LAB_SCENARIO", b"org.nextbubble.keyboard-lab", b"synthetic.invalid", b"OpenAI API key",
                       b"Connect OpenAI", b"platform.openai.com/api-keys", b"API credit", b"Add API key",
                       b"ACCOUNT_FIXTURE_HOST", b"Simulate sign-in",
                       b"api.openai.com/v1/", b"billing.invalid", b"invalid.billing.test.plus", b"http://127.0.0.1:")
            if not purchase or item != app:
                markers += (b"StoreKit.framework/StoreKit", b"Restore purchases", b"api.revenuecat.com", b"RevenueCatSandbox")
            require(not any(marker in binary for marker in markers), "Unexpected fixture, billing or developer API code")
        else:
            issues.append("Missing executable")
        host = fields.get("NBSERVICE_HOST", "")
        require(host == main.get("NBSERVICE_HOST") and valid_host(host, fixture), "Invalid service hostname")
        if identifier == identity+".capture":
            # Share reads an image locally. It should have no tracking or collection declaration.
            if (item/"PrivacyInfo.xcprivacy").exists():
                share_manifest = plist(item,"PrivacyInfo.xcprivacy")
                require(not any(share_manifest.get(k) for k in ("NSPrivacyTracking", "NSPrivacyTrackingDomains",
                                                               "NSPrivacyCollectedDataTypes")),
                        "Unexpected tracking or collection in screenshot handoff")
            continue
        try:
            privacy = urlparse(fields.get("NBPRIVACY_URL",""))
            require(privacy.scheme == "https" and valid_host(privacy.hostname, fixture)
                    and privacy.username is None and privacy.port in (None,443)
                    and fields.get("NBPRIVACY_URL") == main.get("NBPRIVACY_URL"), "Invalid HTTPS privacy policy")
        except ValueError:
            issues.append("Malformed privacy URL")
        if purchase and item == app:
            # check-purchase-qa compares the entire companion disclosure with
            # the reviewed free manifest plus billing-specific declarations.
            continue
        manifest = plist(item,"PrivacyInfo.xcprivacy")
        # Compare the built bundle to the pilot's reviewed data flow. An
        # empty manifest or a change to linkage or purpose warrants review.
        expected = {"NSPrivacyCollectedDataType" + name for name in
                    ("UserID", "EmailsOrTextMessages", "OtherUserContent", "ProductInteraction")}
        if item == app:
            # Sponsored practice uses a persistent installation key in the app only.
            expected.add("NSPrivacyCollectedDataTypeDeviceID")
        rows = manifest.get("NSPrivacyCollectedDataTypes", [])
        diagnostics = {"NSPrivacyCollectedDataTypeCrashData", "NSPrivacyCollectedDataTypeOtherDiagnosticData", "NSPrivacyCollectedDataTypeCoarseLocation"} if item == app else set()
        require(len(rows) == len(expected | diagnostics) and {row.get("NSPrivacyCollectedDataType") for row in rows} == expected | diagnostics,
                "Unexpected or missing pilot data collection declarations")
        require(not manifest.get("NSPrivacyTracking") and not manifest.get("NSPrivacyTrackingDomains")
                and all(row.get("NSPrivacyCollectedDataTypeTracking") is False for row in rows),
                "Tracking is outside the pilot data flow")
        for row in rows:
            kind = row.get("NSPrivacyCollectedDataType")
            purposes = ["NSPrivacyCollectedDataTypePurposeAppFunctionality"]
            if item == app and kind in {"NSPrivacyCollectedDataTypeDeviceID", "NSPrivacyCollectedDataTypeProductInteraction"}:
                purposes.append("NSPrivacyCollectedDataTypePurposeAnalytics")
            require(row.get("NSPrivacyCollectedDataTypeLinked") is (kind not in diagnostics) and
                    row.get("NSPrivacyCollectedDataTypePurposes") == purposes, "Pilot data linkage or purpose changed")
        require(any(row.get("NSPrivacyAccessedAPIType") == "NSPrivacyAccessedAPICategoryUserDefaults"
                    and "CA92.1" in row.get("NSPrivacyAccessedAPITypeReasons",[])
                    for row in manifest.get("NSPrivacyAccessedAPITypes",[])), "Missing UserDefaults declaration")
    if not fixture or (app / "Metadata.appintents").exists():
        actions = app / "Metadata.appintents" / "extract.actionsdata"
        payload = actions.read_bytes() if actions.is_file() else b""
        require(b"CaptureConversationIntent" in payload and b"CaptureGrindrChatIntent" not in payload,
                "Missing universal capture action or unexpected personal shortcut")
    for path in app.rglob("*"):
        if not purchase:
            require("revenuecat" not in path.name.lower(), "Unexpected RevenueCat resource in the free pilot")
        require(path.suffix.lower() != ".storekit", "Unexpected test catalogue in the free pilot")
    if not purchase:
        issues.extend(inspect_resources(app))
    return sorted(set(issues))
