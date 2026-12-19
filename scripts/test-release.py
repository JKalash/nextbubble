"""Exercise the private pilot archive checks without signing material."""
import plistlib
import hashlib
from types import SimpleNamespace
import subprocess
import sys
from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import patch

validate = runpy.run_path(str(Path(__file__).with_name("check-release.py")))["validate"]
team = "ABCDEF1234"
revision = "a" * 40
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
                          CFBundleVersion="3", NBSourceRevision=revision, TranslateAccessGroup=group, NBSERVICE_HOST=host,
                          NBPRIVACY_URL="https://privacy.nextbubble.internal/policy")
            if not suffix:
                fields["NBDailyAllowance"] = "60 reply requests, 15 second opinions and 200 translation or Polish requests. Resets at midnight UTC"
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
                (Path(__file__).resolve().parents[1]/("Hosted/Shared" if suffix else "App")/"PrivacyInfo.xcprivacy").read_bytes())
            (bundle/"Info.plist").write_bytes(plistlib.dumps(fields))
            (bundle/"PrivacyInfo.xcprivacy").write_bytes(plistlib.dumps(manifest))
            (bundle/"Executable").write_bytes(b"fixture")

        actions = self.app / "Metadata.appintents"
        actions.mkdir()
        (actions / "extract.actionsdata").write_bytes(b"CaptureConversationIntent")

    def check(self, endpoint=host, bundle=base, notice="https://privacy.nextbubble.internal/policy", **options):
        with patch.dict(validate.__globals__, signed_entitlements=self.signatures.__getitem__):
            options.setdefault("revision", revision)
            options.setdefault("build", "3")
            return validate(self.app, team=team, service_host=endpoint, bundle_id=bundle, privacy_url=notice, **options)

    def test_signed_review_rejects_crossed_deployments_even_if_host_matches(self):
        issue = "Service host conflicts with the selected billing or practice mode"
        for endpoint, purchase in [("NextBubble-API.onrender.com", True),
                                   ("nextbubble-purchase-qa.onrender.com", False)]:
            for bundle in (self.app, self.keyboard, self.share):
                info = bundle / "Info.plist"
                fields = plistlib.loads(info.read_bytes())
                fields["NBSERVICE_HOST"] = endpoint
                info.write_bytes(plistlib.dumps(fields))
            self.assertIn(issue, self.check(endpoint=endpoint, purchase=purchase))

    def test_purchase_history_disclosure_is_linked_and_companion_only(self):
        check = runpy.run_path(str(Path(__file__).with_name("check-purchase-qa.py")))["check_privacy"]
        sdk = self.app / "RevenueCat_RevenueCat.bundle" / "PrivacyInfo.xcprivacy"
        sdk.parent.mkdir()
        sdk.write_bytes(plistlib.dumps({}))
        with self.assertRaisesRegex(SystemExit, "account-linked"):
            check(self.app)
        manifest = self.app / "PrivacyInfo.xcprivacy"
        source = Path(__file__).resolve().parents[1] / "Hosted" / "PrivacyInfo.xcprivacy"
        manifest.write_bytes(source.read_bytes())
        check(self.app)
        self.assertIn("Unexpected or missing pilot data collection declarations", self.check())
        data = plistlib.loads(source.read_bytes())
        purchase = next(r for r in data["NSPrivacyCollectedDataTypes"]
                        if r["NSPrivacyCollectedDataType"] == "NSPrivacyCollectedDataTypePurchaseHistory")
        purchase["NSPrivacyCollectedDataTypeLinked"] = False
        manifest.write_bytes(plistlib.dumps(data))
        with self.assertRaisesRegex(SystemExit, "account-linked"):
            check(self.app)
        manifest.write_bytes(source.read_bytes())
        (self.keyboard / manifest.name).write_bytes(source.read_bytes())
        with self.assertRaisesRegex(SystemExit, "extension"):
            check(self.app)

    def test_signed_purchase_export_binds_the_account_and_catalogue(self):
        inspect = runpy.run_path(str(Path(__file__).with_name("check-purchase-qa.py")))["inspect"]
        check = inspect.__globals__["validate"]
        key = "appl_" + "Z" * 24
        signed = SimpleNamespace(team=team, revision=revision, build="3", service_host=host,
            practice_host=None, sponsored_practice=False, trial_first=False,
            privacy_url="https://privacy.nextbubble.internal/policy", monthly_sku="app.month",
            annual_sku="app.year", sdk_key_sha256=hashlib.sha256(key.encode()).hexdigest())
        identity = "com.jkalash.nextbubble"
        sdk = self.app / "RevenueCat_RevenueCat.bundle" / "PrivacyInfo.xcprivacy"
        sdk.parent.mkdir()
        sdk.write_bytes(plistlib.dumps({}))
        (self.app / "PrivacyInfo.xcprivacy").write_bytes(
            (Path(__file__).resolve().parents[1] / "Hosted/PrivacyInfo.xcprivacy").read_bytes())
        (self.app / "Executable").write_bytes(b"RevenueCatSandbox api.revenuecat.com subscription.offer.terms subscription.offer.dailyLimits")
        for bundle, ent in self.signatures.items():
            path = bundle / "Info.plist"
            info = plistlib.loads(path.read_bytes())
            identifier = info["CFBundleIdentifier"].replace(base,identity)
            shared = team + "." + identity + ".shared"
            info.update(CFBundleIdentifier=identifier, TranslateAccessGroup=shared,
                        DTPlatformName="iphoneos", CFBundleSupportedPlatforms=["iPhoneOS"])
            ent.update({"application-identifier":team+"."+identifier, "keychain-access-groups":[shared]})
            if bundle == self.app:
                info.update(NBTrialFirst="NO", NBRevenueCatPublicKey=key, NBRevenueCatMonthlySKU="app.month", NBRevenueCatAnnualSKU="app.year")
                ent["com.apple.developer.devicecheck.appattest-environment"] = "production"
            path.write_bytes(plistlib.dumps(info))
        with patch.dict(check.__globals__, signed_entitlements=self.signatures.__getitem__):
            inspect(self.app, signed)
            info = self.app / "Info.plist"
            original_info = info.read_bytes()
            trial = {**plistlib.loads(original_info), "NBTrialFirst": "YES"}
            with patch.object(signed, "trial_first", True):
                with self.assertRaisesRegex(SystemExit, "onboarding mode"):
                    inspect(self.app, signed)
                info.write_bytes(plistlib.dumps(trial))
                inspect(self.app, signed)
            with self.assertRaisesRegex(SystemExit, "onboarding mode"):
                inspect(self.app, signed)
            del trial["NBTrialFirst"]
            info.write_bytes(plistlib.dumps(trial))
            with self.assertRaisesRegex(SystemExit, "onboarding mode"):
                inspect(self.app, signed)
            practice = "practice.nextbubble.internal"
            info.write_bytes(plistlib.dumps({**plistlib.loads(original_info), "NBPracticeHost": practice,
                                              "NBSponsoredPractice": "YES"}))
            for expected, sponsored in [(None, False), (None, True), (practice, False), ("other.internal", True)]:
                with patch.object(signed, "practice_host", expected), patch.object(signed, "sponsored_practice", sponsored), self.assertRaises(SystemExit):
                    inspect(self.app, signed)
            with patch.object(signed, "practice_host", practice), patch.object(signed, "sponsored_practice", True):
                inspect(self.app, signed)
                key_name = "com.apple.developer.devicecheck.appattest-environment"
                with patch.dict(self.signatures[self.app], {key_name:"development"}), self.assertRaises(SystemExit):
                    inspect(self.app, signed)
                for unsafe in (host.upper(), "practice.example.com", ""):
                    info.write_bytes(plistlib.dumps({**plistlib.loads(original_info), "NBPracticeHost": unsafe,
                                                      "NBSponsoredPractice": "YES"}))
                    with patch.object(signed, "practice_host", unsafe), self.assertRaises(SystemExit):
                        inspect(self.app, signed)
            info.write_bytes(original_info)
            executable = self.app / "Executable"
            original = executable.read_bytes()
            for control in (b"subscription.offer.terms", b"subscription.offer.dailyLimits"):
                executable.write_bytes(original.replace(control, b""))
                with self.subTest(control=control), self.assertRaisesRegex(SystemExit, "Missing sandbox adapter or SDK"):
                    inspect(self.app, signed)
            executable.write_bytes(original)
            for field, value in [("team","OTHER12345"), ("service_host","wrong.internal"),
                                 ("privacy_url","https://wrong.internal"), ("revision","b"*40), ("build","4"),
                                 ("monthly_sku","app.year"), ("annual_sku","app.other"), ("sdk_key_sha256","x"*64)]:
                with self.subTest(field=field), patch.object(signed,field,value), self.assertRaises(SystemExit):
                    inspect(self.app, signed)
            for bundle, field, value in [(self.share,"DTPlatformName","iphonesimulator"),
                    (self.keyboard,"NBPracticeHost",practice), (self.share,"NBSponsoredPractice","YES"),
                    (self.keyboard,"NBRevenueCatPublicKey",key), (self.app,"NBTelemetryDeckAppID","inherited"),
                    (self.app,"NBSponsoredPractice","YES"), (self.app,"NBRevenueCatPublicKey","test_wrong"),
                    (self.app,"CFBundleIdentifier","org.example.nextbubble.purchaseqa")]:
                path = bundle / "Info.plist"
                original = path.read_bytes()
                path.write_bytes(plistlib.dumps({**plistlib.loads(original),field:value}))
                with self.subTest(field=field), self.assertRaises(SystemExit):
                    inspect(self.app,signed)
                path.write_bytes(original)
            with patch.dict(self.signatures[self.keyboard], {"get-task-allow":True}), self.assertRaises(SystemExit):
                inspect(self.app,signed)
            def unavailable_signature(_):
                raise OSError("no signature")
            with patch.dict(check.__globals__, signed_entitlements=unavailable_signature), self.assertRaises(SystemExit):
                inspect(self.app,signed)

    def test_purchase_mode_must_be_explicit_and_complete(self):
        for args in [[], ["--fixture","--signed"], ["--signed"], ["--fixture","--team",team],
                     ["--fixture","--practice-host",host,"--sponsored-practice"]]:
            result = subprocess.run([sys.executable, "-B", str(Path(__file__).with_name("check-purchase-qa.py")),
                                     self.app, *args], capture_output=True)
            self.assertEqual(result.returncode, 2)

    def test_require_the_reviewed_app_and_notice(self):
        for wrong in (None, "org.nextbubble.personal"):
            self.assertIn("Expected the reviewed Apple bundle ID", self.check(bundle=wrong))
        for wrong in (None, "https://privacy.nextbubble.internal/old-policy"):
            self.assertIn("Expected the reviewed privacy notice", self.check(notice=wrong))

    def test_unconfigured_allowance_is_only_for_fixtures(self):
        path = self.app / "Info.plist"
        fields = plistlib.loads(path.read_bytes())
        for value in (None, 42, "  ", "Unlimited replies", "11 replies", "[DAILY ALLOWANCE]", "$(NEXTBUBBLE_DAILY_ALLOWANCE)",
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
        self.assertIn("Unexpected sponsored practice mode", self.check())
        self.assertEqual(self.check(sponsored_practice=True), [])
        for extension in (self.keyboard,self.share):
            self.signatures[extension][key] = "production"
            self.assertIn("Unexpected extension attestation entitlement",self.check())
            del self.signatures[extension][key]
        fields["NBSponsoredPractice"] = "unexpected"
        path.write_bytes(plistlib.dumps(fields))
        self.assertIn("Unexpected sponsorship flag", self.check())

    def test_external_beta_requires_both_controls_only_in_companion(self):
        main = self.app / "Executable"
        for partial in [b"", b"account.betaPlans", b"beta.continueFree"]:
            main.write_bytes(partial)
            self.assertIn("Missing free TestFlight preview controls", self.check(external_beta=True))
        main.write_bytes(b"account.betaPlans\x00beta.continueFree")
        self.assertEqual(self.check(external_beta=True), [])
        self.assertIn("Unexpected free TestFlight preview controls", self.check())
        self.assertIn("Service host conflicts with the selected billing or practice mode",
                      self.check(external_beta=True, sponsored_practice=True))
        (self.keyboard / "Executable").write_bytes(b"beta.continueFree")
        self.assertIn("Unexpected free TestFlight preview controls", self.check(external_beta=True))

    def test_external_sponsorship_only_for_expected_host_mode_and_signature(self):
        endpoint = "nextbubble-api.onrender.com"
        for bundle in (self.app,self.keyboard,self.share):
            info = bundle / "Info.plist"
            fields = plistlib.loads(info.read_bytes())
            fields["NBSERVICE_HOST"] = endpoint
            if bundle == self.app:
                fields["NBSponsoredPractice"] = "YES"
            info.write_bytes(plistlib.dumps(fields))
        (self.app/"Executable").write_bytes(b"account.betaPlans\x00beta.continueFree")
        self.assertIn("Unexpected sponsored practice mode", self.check(endpoint=endpoint, external_beta=True))
        flags = dict(endpoint=endpoint, sponsored_practice=True, external_beta=True)
        self.assertIn("Sponsored practice requires production App Attest", self.check(**flags))
        self.signatures[self.app]["com.apple.developer.devicecheck.appattest-environment"] = "production"
        self.assertEqual(self.check(**flags), [])
        self.assertIn("External beta requires the free pilot", self.check(**flags, purchase=True))
        self.assertIn("Service host conflicts with the selected billing or practice mode",
                      self.check(endpoint=endpoint, sponsored_practice=True))

    def test_free_export_rejects_trial_first(self):
        path = self.app / "Info.plist"
        path.write_bytes(plistlib.dumps({**plistlib.loads(path.read_bytes()), "NBTrialFirst":"YES"}))
        self.assertIn("Free pilot cannot enable trial-first onboarding", self.check())

    def test_free_and_unsigned_exports_reject_a_separate_practice_host(self):
        path = self.app / "Info.plist"
        practice = "practice.nextbubble.internal"
        fields = plistlib.loads(path.read_bytes())
        path.write_bytes(plistlib.dumps({**fields, "NBPracticeHost": practice}))
        self.assertIn("Unexpected practice hostname", self.check())
        self.assertIn("Unexpected practice hostname", validate(self.app, fixture=True))
        self.assertIn("Expected a distinct reviewed practice host for signed purchase QA only",
                      self.check(practice_host=practice, sponsored_practice=True))
        inspect = runpy.run_path(str(Path(__file__).with_name("check-purchase-qa.py")))["inspect"]
        with self.assertRaisesRegex(SystemExit, "No practice configuration"):
            inspect(self.app)

    def test_reviewed_revision_and_build(self):
        for build in ("4", "", None, "03"):
            self.assertIn("Expected the reviewed pilot build number", self.check(build=build))
        for sha in ("b" * 40, "", None, revision[:12]):
            self.assertIn("Expected the reviewed source revision", self.check(revision=sha))
        self.assertIn("Unexpected sponsored practice mode", self.check(sponsored_practice=True))
        for bundle in self.signatures:
            path = bundle/"Info.plist"
            original = path.read_bytes()
            for field, value, reason in (("CFBundleVersion", "4", "Inconsistent build versions"),
                                         ("NBSourceRevision", "d" * 40, "Inconsistent source revisions")):
                data = plistlib.loads(original)
                data[field] = value
                path.write_bytes(plistlib.dumps(data))
                self.assertIn(reason, self.check())
            path.write_bytes(original)

    def test_screenshot_handoff_never_requires_photos_permissions(self):
        for bundle in self.signatures:
            path = bundle/"Info.plist"
            original = path.read_bytes()
            for field in ("NSPhotoLibraryUsageDescription", "NSPhotoLibraryAddUsageDescription"):
                data = plistlib.loads(original)
                data[field] = "Unexpected"
                path.write_bytes(plistlib.dumps(data))
                self.assertIn("Unexpected Photos permissions in the keyboard pilot", self.check())
            path.write_bytes(original)

    def test_new_builds_cannot_omit_the_group_everywhere(self):
        for version in ("300", "301"):
            for bundle in self.signatures:
                path = bundle / "Info.plist"
                info = plistlib.loads(path.read_bytes())
                info["CFBundleVersion"] = version
                path.write_bytes(plistlib.dumps(info))
            if version == "300":
                self.assertEqual(self.check(build=version), [])
            else:
                self.assertIn("Inconsistent NextBubble App Group", self.check(build=version))
                self.assertIn("Missing signed NextBubble App Group", self.check(build=version))

    def test_shared_profile_must_be_signed_for_each_component(self):
        name = "group." + base
        for bundle, ent in self.signatures.items():
            path = bundle / "Info.plist"
            info = plistlib.loads(path.read_bytes())
            info["NextBubbleAppGroup"] = name
            path.write_bytes(plistlib.dumps(info))
            ent["com.apple.security.application-groups"] = [name]
        self.assertEqual(self.check(), [])
        self.signatures[self.keyboard]["com.apple.security.application-groups"] = [name, "group.unrelated"]
        self.assertIn("Missing signed NextBubble App Group",self.check())
        self.signatures[self.keyboard]["com.apple.security.application-groups"] = []
        self.assertIn("Missing signed NextBubble App Group",self.check())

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
        for marker in (b"LAB_SCENARIO", b"org.nextbubble.keyboard-lab", b"StoreKit.framework/StoreKit", b"Simulate sign-in", b"api.openai.com/v1/",
                       b"Connect OpenAI", b"platform.openai.com/api-keys", b"API credit", b"Add API key"):
            (self.share/"Executable").write_bytes(marker)
            self.assertTrue(self.check())

    def test_no_billing_catalogue_or_test_transports_in_pilot(self):
        for bundle in (self.app, self.keyboard, self.share):
            catalog = bundle / "Products.storekit"
            catalog.write_bytes(b"fixture")
            self.assertIn("Unexpected test catalogue in the free pilot", self.check())
            catalog.unlink()
            sdk = bundle / "RevenueCat_RevenueCat.bundle"
            sdk.mkdir()
            self.assertIn("Unexpected RevenueCat resource in the free pilot", self.check())
            sdk.rmdir()
            executable = bundle / "Executable"
            info = bundle / "Info.plist"
            original = info.read_bytes()
            info.write_bytes(plistlib.dumps({**plistlib.loads(original), "NBRevenueCatPublicKey":"appl_fixture"}))
            self.assertIn("Unexpected RevenueCat configuration in the free pilot", self.check())
            info.write_bytes(original)
            for marker in (b"api.revenuecat.com", b"RevenueCatSandbox", b"billing.invalid", b"invalid.billing.test.plus", b"http://127.0.0.1:"):
                executable.write_bytes(marker)
                self.assertIn("Unexpected fixture, billing or developer API code", self.check())
            executable.write_bytes(b"fixture")

    def test_both_artifacts_reject_server_credentials_without_echoing_them(self):
        from bundle_resources import inspect_resources
        secret = "sk_" + "fictional" * 4
        for parent in (self.app, self.keyboard, self.share):
            for name, data in [
                ("Options.plist", plistlib.dumps({"nested":[{"note":"é " + secret}]}, fmt=plistlib.FMT_BINARY)),
                ("Values.json", ('{"value":"\\u0073' + secret[1:] + '"}').encode()),
                ("Embedded", b"\x00" + secret.encode() + b"\x00"),
                ("Extra.txt", b"REVENUECAT_WEBHOOK_SECRET=fictional"),
                ("Other.plist", plistlib.dumps({"OPENAI_API_KEY":"fixture"})),
                (".env.staging", b""),
                ("Notes.md", b"-----BEGIN PRIVATE KEY-----"),
                ("Settings.xcconfig", b""),
            ]:
                path = parent / name
                path.write_bytes(data)
                self.assertIn("Unexpected private resource", self.check())
                self.assertEqual(inspect_resources(self.app, purchase=True), {"Unexpected private resource"})
                path.unlink()

    def test_storekit_event_names_are_not_a_secret_prefix_exemption(self):
        from bundle_resources import inspect_resources
        resource = self.app / "fixture"
        resource.write_bytes(b"sk_receipt_request_started\0sk_receipt_request_finished")
        self.assertEqual(inspect_resources(self.app, purchase=True), set())
        resource.write_bytes(b"sk_receipt_request_startedExtra")
        self.assertIn("Unexpected private resource", inspect_resources(self.app, purchase=True))

    def test_public_sdk_key_allowed_only_in_purchase_companion(self):
        from bundle_resources import inspect_resources
        p = self.app / "options.json"
        p.write_text('{"options":["appl_synthetic"]}')
        self.assertIn("Unexpected purchase SDK configuration", self.check())
        self.assertEqual(inspect_resources(self.app, purchase=True), set())
        p.rename(self.share / p.name)
        self.assertIn("Unexpected purchase SDK configuration", inspect_resources(self.app, purchase=True))

    def test_bundle_does_not_follow_external_files_or_skip_malformed_config(self):
        from bundle_resources import inspect_resources
        path = self.keyboard / "services.json"
        path.write_text("{")
        self.assertIn("Could not safely inspect a bundled resource", self.check())
        path.unlink()
        path.symlink_to(self.app.parent / "uninspected")
        self.assertIn("Could not safely inspect a bundled resource", inspect_resources(self.app, purchase=True))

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

    def test_command_does_not_confuse_print_fixture_and_export_modes(self):
        def run(*options):
            return subprocess.run([sys.executable, "-B", str(Path(__file__).with_name("check-release.py")),
                                   *options], capture_output=True, text=True)
        result = run("--print-allowance")
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stdout.strip(), plistlib.loads((self.app/"Info.plist").read_bytes())["NBDailyAllowance"])
        for args in [("--print-allowance", self.app), ("--fixture", "--revision", revision, self.app),
                     ("--print-allowance", "--fixture"), ("--fixture", "--sponsored-practice", self.app),
                     ("--fixture","--team","", self.app)]:
            self.assertEqual(run(*args).returncode, 2)

    def test_domain_rules(self):
        valid = validate.__globals__["valid_host"]
        for name in ("pilot..org", "a.example.net", "TEST.INVALID", "a.example.com", "ab.-com", "test.local", "a.b-"):
            self.assertFalse(valid(name, False))
        self.assertTrue(valid("synthetic.invalid", True))
        self.assertTrue(valid("notexample.com", False))


if __name__ == "__main__":
    unittest.main()
