"""Exercise the private pilot archive checks without signing material."""
import plistlib
from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import patch

validate = runpy.run_path(str(Path(__file__).with_name("check-release.py")))["validate"]
team = "ABCDEF1234"
base = "org.nextbubble.pilot"
host = "pilot.nextbubble.internal"
group = team + "." + base + ".shared"


class ArchiveTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.app = Path(tmp.name) / "Pilot.app"
        self.keyboard = self.app / "PlugIns" / "Keyboard.appex"
        self.share = self.app / "PlugIns" / "Share.appex"
        self.signatures = {}
        for bundle, suffix in [(self.app,""), (self.keyboard,".keyboard"), (self.share,".capture")]:
            bundle.mkdir(parents=True)
            fields = dict(CFBundleIdentifier=base+suffix, CFBundleExecutable="Executable",
                          CFBundleVersion="3", TranslateAccessGroup=group, NBSERVICE_HOST=host,
                          NBPRIVACY_URL="https://privacy.nextbubble.internal/policy")
            if not suffix:
                fields["NBDailyAllowance"] = "a sample allowance"
            if suffix:
                kind = "com.apple.share-services" if suffix == ".capture" else "com.apple.keyboard-service"
                entry, attrs = ("ScreenshotShareViewController",
                                {"NSExtensionActivationRule":{"NSExtensionActivationSupportsImageWithMaxCount":1}}) \
                    if suffix == ".capture" else ("KeyboardViewController",
                                                dict(RequestsOpenAccess=True,IsASCIICapable=True,PrimaryLanguage="en-US"))
                fields["NSExtension"] = dict(NSExtensionPointIdentifier=kind,
                                             NSExtensionPrincipalClass="Pilot."+entry,
                                             NSExtensionAttributes=attrs)
            self.signatures[bundle] = {
                "com.apple.developer.team-identifier":team, "application-identifier":team+"."+base+suffix,
                "keychain-access-groups":[group], "com.apple.developer.applesignin":["Default"]
            }
            manifest = {} if suffix == ".capture" else plistlib.loads(
                (Path(__file__).resolve().parents[1]/"Hosted"/("Shared" if suffix else "App")/"PrivacyInfo.xcprivacy").read_bytes())
            (bundle/"Info.plist").write_bytes(plistlib.dumps(fields))
            (bundle/"PrivacyInfo.xcprivacy").write_bytes(plistlib.dumps(manifest))
            (bundle/"Executable").write_bytes(b"fixture")

        actions = self.app / "Metadata.appintents"
        actions.mkdir()
        (actions / "extract.actionsdata").write_bytes(b"CaptureConversationIntent")

    def check(self, endpoint=host, bundle=base, notice="https://privacy.nextbubble.internal/policy"):
        with patch.dict(validate.__globals__, signed_entitlements=self.signatures.__getitem__):
            return validate(self.app, team=team, service_host=endpoint, bundle_id=bundle, privacy_url=notice)

    def test_require_the_reviewed_app_and_notice(self):
        for wrong in (None, "org.nextbubble.personal"):
            self.assertIn("Expected the reviewed Apple bundle ID", self.check(bundle=wrong))
        for wrong in (None, "https://privacy.nextbubble.internal/old-policy"):
            self.assertIn("Expected the reviewed privacy notice", self.check(notice=wrong))

    def test_unconfigured_allowance_is_only_for_fixtures(self):
        path = self.app / "Info.plist"
        fields = plistlib.loads(path.read_bytes())
        for value in (None, 42, "  ", "[DAILY ALLOWANCE]", "$(NEXTBUBBLE_DAILY_ALLOWANCE)",
                      "${NEXTBUBBLE_DAILY_ALLOWANCE} replies"):
            with self.subTest(value=value):
                fields.pop("NBDailyAllowance", None)
                if value is not None:
                    fields["NBDailyAllowance"] = value
                path.write_bytes(plistlib.dumps(fields))
                self.assertIn("Set NEXTBUBBLE_DAILY_ALLOWANCE for onboarding", self.check())
                self.assertEqual(validate(self.app, fixture=True), [])

    def test_sponsorship_requires_signed_production_attestation(self):
        path = self.app / "Info.plist"
        fields = plistlib.loads(path.read_bytes())
        fields["NBSponsoredPractice"] = "YES"
        path.write_bytes(plistlib.dumps(fields))
        key = "com.apple.developer.devicecheck.appattest-environment"
        for wrong in (None, "development"):
            self.signatures[self.app][key] = wrong
            self.assertIn("Sponsored practice requires production App Attest", self.check())
        self.signatures[self.app][key] = "production"
        self.assertEqual(self.check(), [])
        for extension in (self.keyboard,self.share):
            self.signatures[extension][key] = "production"
            self.assertIn("Unexpected extension attestation entitlement",self.check())
            del self.signatures[extension][key]
        fields["NBSponsoredPractice"] = "unexpected"
        path.write_bytes(plistlib.dumps(fields))
        self.assertIn("Unexpected sponsorship flag", self.check())

    def test_signed_components(self):
        self.assertEqual(self.check(), [])
        for bundle, field, invalid in [(self.share,"keychain-access-groups",[]),
                                      (self.app,"com.apple.developer.applesignin",[]),
                                      (self.keyboard,"application-identifier","wrong"),
                                      (self.share,"com.apple.developer.team-identifier","other"),
                                      (self.app,"get-task-allow",True)]:
            with patch.dict(self.signatures[bundle],{field:invalid}):
                self.assertTrue(self.check(),field)

    def test_endpoint_and_shipping_code(self):
        self.assertTrue(self.check("other.nextbubble.internal"))
        (self.share/"Executable").unlink()
        self.assertTrue(self.check())
        for marker in (b"LAB_SCENARIO", b"org.nextbubble.keyboard-lab", b"StoreKit.framework/StoreKit", b"Simulate sign-in", b"api.openai.com/v1/"):
            (self.share/"Executable").write_bytes(marker)
            self.assertTrue(self.check())

    def test_no_billing_catalogue_or_test_transports_in_pilot(self):
        for bundle in (self.app, self.keyboard, self.share):
            catalog = bundle / "Products.storekit"
            catalog.write_bytes(b"fixture")
            self.assertIn("Unexpected test catalogue in the free pilot", self.check())
            catalog.unlink()
            executable = bundle / "Executable"
            for marker in (b"billing.invalid", b"invalid.billing.test.plus", b"http://127.0.0.1:"):
                executable.write_bytes(marker)
                self.assertIn("Unexpected fixture, billing or developer API code", self.check())
            executable.write_bytes(b"fixture")

    def test_capture_handoff_requires_same_profile_host(self):
        path = self.share / "Info.plist"
        fields = plistlib.loads(path.read_bytes())
        for wrong in ("", "other.nextbubble.internal"):
            fields["NBSERVICE_HOST"] = wrong
            path.write_bytes(plistlib.dumps(fields))
            self.assertIn("Invalid service hostname", self.check())

    def test_draft_and_screenshot_capabilities(self):
        for bundle in (self.app,self.keyboard,self.share):
            path = bundle/"Info.plist"
            original = path.read_bytes()
            fields = plistlib.loads(original)
            fields["NSMicrophoneUsageDescription"] = "Example"
            path.write_bytes(plistlib.dumps(fields))
            self.assertIn("Unexpected audio permissions in the keyboard pilot",self.check())
            path.write_bytes(original)
        for bundle,attr in [(self.share,"NSExtensionActivationRule"),(self.keyboard,"PrimaryLanguage"),
                            (self.keyboard,"RequestsOpenAccess")]:
            path = bundle/"Info.plist"
            original = path.read_bytes()
            fields = plistlib.loads(original)
            fields["NSExtension"]["NSExtensionAttributes"].pop(attr)
            path.write_bytes(plistlib.dumps(fields))
            self.assertTrue(self.check())
            path.write_bytes(original)
            fields = plistlib.loads(original)
            fields["NSExtension"]["NSExtensionPrincipalClass"] = "Pilot.Wrong"
            path.write_bytes(plistlib.dumps(fields))
            self.assertIn("Unexpected extension entry point",self.check())
            path.write_bytes(original)

    def test_review_pilot_disclosures(self):
        self.assertEqual(self.check(), [])
        for bundle in (self.app,self.keyboard):
            path = bundle/"PrivacyInfo.xcprivacy"
            original = path.read_bytes()
            for mutation in ("empty","tracking","domains","purpose","linkage","unexpected"):
                info = plistlib.loads(original)
                rows = info["NSPrivacyCollectedDataTypes"]
                if mutation == "empty": rows.clear()
                if mutation == "tracking": rows[0]["NSPrivacyCollectedDataTypeTracking"] = True
                if mutation == "domains": info["NSPrivacyTrackingDomains"] = ["example.invalid"]
                if mutation == "purpose": rows[0]["NSPrivacyCollectedDataTypePurposes"] = []
                if mutation == "linkage": rows[0]["NSPrivacyCollectedDataTypeLinked"] = False
                if mutation == "unexpected": rows[0]["NSPrivacyCollectedDataType"] = "NSPrivacyCollectedDataTypePurchaseHistory"
                path.write_bytes(plistlib.dumps(info))
                self.assertTrue(self.check(),mutation)
            path.write_bytes(original)
        path = self.app/"PrivacyInfo.xcprivacy"
        original = path.read_bytes()
        path.write_bytes((self.keyboard/"PrivacyInfo.xcprivacy").read_bytes())
        self.assertIn("Unexpected or missing pilot data collection declarations",self.check())
        path.write_bytes(original)
        (self.share/"PrivacyInfo.xcprivacy").write_bytes(plistlib.dumps({"NSPrivacyTracking":True}))
        self.assertIn("Unexpected tracking or collection in screenshot handoff",self.check())

    def test_domain_rules(self):
        valid = validate.__globals__["valid_host"]
        for name in ("pilot..org", "a.example.net", "TEST.INVALID", "a.example.com", "ab.-com", "test.local", "a.b-"):
            self.assertFalse(valid(name, False))
        self.assertTrue(valid("synthetic.invalid", True))
        self.assertTrue(valid("notexample.com", False))


if __name__ == "__main__":
    unittest.main()
