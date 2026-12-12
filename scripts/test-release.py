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
            if suffix:
                kind = "com.apple.share-services" if suffix == ".capture" else "com.apple.keyboard-service"
                fields["NSExtension"] = dict(NSExtensionPointIdentifier=kind,
                                             NSExtensionAttributes=dict(RequestsOpenAccess=True))
            self.signatures[bundle] = {
                "com.apple.developer.team-identifier":team, "application-identifier":team+"."+base+suffix,
                "keychain-access-groups":[group], "com.apple.developer.applesignin":["Default"]
            }
            manifest = dict(NSPrivacyAccessedAPITypes=[
                dict(NSPrivacyAccessedAPIType="NSPrivacyAccessedAPICategoryUserDefaults",
                     NSPrivacyAccessedAPITypeReasons=["CA92.1"])])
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

    def test_capture_handoff_requires_same_profile_host(self):
        path = self.share / "Info.plist"
        fields = plistlib.loads(path.read_bytes())
        for wrong in ("", "other.nextbubble.internal"):
            fields["NBSERVICE_HOST"] = wrong
            path.write_bytes(plistlib.dumps(fields))
            self.assertIn("Invalid service hostname", self.check())

    def test_domain_rules(self):
        valid = validate.__globals__["valid_host"]
        for name in ("pilot..org", "a.example.net", "TEST.INVALID", "a.example.com", "ab.-com", "test.local", "a.b-"):
            self.assertFalse(valid(name, False))
        self.assertTrue(valid("synthetic.invalid", True))
        self.assertTrue(valid("notexample.com", False))


if __name__ == "__main__":
    unittest.main()
