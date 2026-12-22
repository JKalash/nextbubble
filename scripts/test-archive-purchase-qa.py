"""Simulate git, Xcode, extraction and inspection. Never sign or contact a service."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import runpy
import subprocess
import tempfile
import unittest
from unittest.mock import patch


main = runpy.run_path(str(Path(__file__).with_name("archive-purchase-qa.py")))["main"]
key = "appl_" + "Z" * 24
sha = "a" * 40


class ArchiveChecks(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.out = Path(tmp.name) / "Build"
        self.flags = dict(team="A123456789", build="352", revision=sha, output=str(self.out),
                          service_host="qa.nextbubble.internal", privacy_url="https://notice.nextbubble.internal/privacy",
                          monthly_sku="app.month", annual_sku="app.year")
        self.overrides = {"NEXTBUBBLE_RC_PUBLIC_KEY":key, "XCODE_XCCONFIG_FILE":"bad",
                          "NEXTBUBBLE_SENTRY_DSN":"bad", "NEXTBUBBLE_TELEMETRYDECK_APP_ID":"bad",
                          "REVENUECAT_SECRET_KEY":"bad", "GIT_DIR":"bad"}
        for ctx in (patch.dict(os.environ, self.overrides), patch("subprocess.run", side_effect=self.fake)):
            ctx.start()
            self.addCleanup(ctx.stop)
        self.calls = []
        self.failure = None
        self.free = False
        self.external = False
        self.sponsored = False
        self.practice_host = ""

    def fake(self, args, *, cwd, env, **kwargs):
        self.assertFalse(set(self.overrides) & set(env))
        self.assertNotIn("-allowProvisioningUpdates", args)
        if args[0] == "xcodebuild" and args[-1] == "archive":
            self.assertEqual("SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) NEXTBUBBLE_BETA_PREVIEW" in args,
                             self.external)
            shortcuts = [arg for arg in args if arg.startswith("NEXTBUBBLE_CAPTURE_SHORTCUT_URL=")]
            self.assertEqual(shortcuts, ["NEXTBUBBLE_CAPTURE_SHORTCUT_URL=https://www.icloud.com/shortcuts/ce1693b7fce3489e8f1c84a9f109c556"] if self.external else [])
        self.calls.append(args)
        result = ""
        if args[:2] == ("git", "rev-parse"):
            result = sha
        elif args[:2] == ("git", "archive"):
            self.assertEqual(args[-1], sha)
        elif args[0] == "tar":
            (cwd / "Config").mkdir()
            (cwd / "Config/PurchaseQA.resolved").write_bytes(b"pins")
            if self.external:
                pin = cwd / "NextBubble.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
                pin.parent.mkdir(parents=True)
                pin.write_bytes(b"hosted pins")
            if self.failure == "local":
                (cwd / "Config/LocalSigning.xcconfig").touch()
        elif "--print-allowance" in args:
            result = "daily limits"
        elif args[0] == "xcodegen":
            self.assertEqual(args[-1], "hosted.yml" if self.free else "revenuecat-sandbox.yml")
        elif args[-1] == "archive" and self.free:
            self.assertIn("NextBubbleHosted.xcodeproj", args)
            if self.external:
                self.assertIn("-onlyUsePackageVersionsFromResolvedFile", args)
                lock = cwd / "NextBubbleHosted.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
                self.assertEqual(lock.read_bytes(), b"hosted pins")
                if self.failure == "pin":
                    lock.write_bytes(b"changed")
            self.assertIn("TRANSLATE_BUNDLE_BASE=com.jkalash.nextbubble", args)
            self.assertIn("NEXTBUBBLE_SPONSORED_PRACTICE=" + ("YES" if self.sponsored else "NO"), args)
            self.assertIn("NEXTBUBBLE_PRACTICE_HOST=" + self.practice_host, args)
            self.assertFalse(any("NEXTBUBBLE_RC_" in arg or key in arg for arg in args))
        elif "scripts/check-release.py" in args and self.free:
            self.assertEqual("--external-beta" in args, self.external)
            self.assertEqual("--sponsored-practice" in args, self.sponsored)
            self.assertIn("--bundle-id", args)
            self.assertIn("com.jkalash.nextbubble", args)
            self.assertIn(sha, args)
            self.assertNotIn("--fixture", args)
            if self.failure == "signature":
                raise subprocess.CalledProcessError(1, args)
            if self.failure == "changed":
                (self.out / "Export/Qa.ipa").write_bytes(b"modified")
        elif args[-1] == "archive":
            self.assertIn("-onlyUsePackageVersionsFromResolvedFile", args)
            self.assertIn("NextBubblePurchaseQA.xcodeproj", args)
            self.assertIn("TRANSLATE_BUNDLE_BASE=com.jkalash.nextbubble", args)
            self.assertIn("NEXTBUBBLE_DAILY_ALLOWANCE=daily limits", args)
            self.assertIn("NEXTBUBBLE_SPONSORED_PRACTICE=" + ("YES" if self.sponsored else "NO"), args)
            self.assertIn("NEXTBUBBLE_PRACTICE_HOST=" + self.practice_host, args)
            self.assertIn("NEXTBUBBLE_RC_PUBLIC_KEY=" + key, args)
            lock, = cwd.rglob("Package.resolved")
            self.assertEqual(lock.read_bytes(), b"pins")
            if self.failure == "pin":
                lock.write_bytes(b"drift")
        elif "-exportArchive" in args:
            options = plistlib.loads(Path(args[args.index("-exportOptionsPlist")+1]).read_bytes())
            self.assertEqual(options["destination"], "export")
            self.assertEqual(options["testFlightInternalTestingOnly"], not self.external)
            self.assertFalse(options["uploadSymbols"] or options["manageAppVersionAndBuildNumber"])
            (self.out / "Export").mkdir()
            (self.out / "Export/Qa.ipa").touch()
            if self.failure == "duplicate":
                (self.out / "Export/Other.ipa").touch()
        elif args[0] == "ditto":
            (cwd / "Unpacked/Payload/NextBubble.app").mkdir(parents=True)
        elif "--signed" in args:
            if self.failure == "changed":
                (self.out / "Export/Qa.ipa").write_bytes(b"modified")
            self.assertEqual(args[1], "scripts/check-purchase-qa.py")
            self.assertEqual(Path(args[2]), cwd / "Unpacked/Payload/NextBubble.app")
            self.assertEqual(args[-1], hashlib.sha256(key.encode()).hexdigest())
            self.assertNotIn(key, args)
            if self.failure == "signature":
                raise subprocess.CalledProcessError(1, args)
        else:
            self.fail("Unexpected subprocess")
        return subprocess.CompletedProcess(args, 0, stdout=result)

    def invoke(self, **overrides):
        args = []
        for option, value in {**self.flags, **overrides}.items():
            args.extend(["--" + option.replace("_", "-"), value])
        main(args)

    def test_key_signing_is_explicit_and_complete(self):
        flags = main.__globals__["signing_flags"]
        self.assertEqual(flags({"ASC_API_KEY_PATH": "/tmp/upload-only.json"}), [])
        with tempfile.NamedTemporaryFile(suffix=".p8") as file:
            env = dict(NEXTBUBBLE_SIGNING_KEY_PATH=file.name, NEXTBUBBLE_SIGNING_KEY_ID="ABCDE12345",
                       NEXTBUBBLE_SIGNING_ISSUER_ID="01234567-89ab-cdef-0123-456789abcdef")
            self.assertEqual(flags(env), ["-allowProvisioningUpdates", "-authenticationKeyPath", file.name,
                "-authenticationKeyID", "ABCDE12345", "-authenticationKeyIssuerID", env["NEXTBUBBLE_SIGNING_ISSUER_ID"]])
            for name in env:
                with self.subTest(missing=name), self.assertRaises(SystemExit):
                    flags({k: v for k, v in env.items() if k != name})

    def test_hosted_beta_ignores_local_credentials_and_omits_sales(self):
        self.free = True
        args = ["--free-pilot"]
        for name, value in self.flags.items():
            if not name.endswith("_sku"):
                args.extend(["--" + name.replace("_", "-"), value])
        with patch("builtins.print"):
            main(args)
        self.assertIn("scripts/check-release.py", self.calls[-1])
        self.assertFalse(any("NextBubble.xcodeproj" in call for call in self.calls))
        self.assertFalse((self.out / "verified.json").exists())

    def beta_args(self):
        self.free = self.external = True
        self.flags.update(service_host="api.nextbubble.app", privacy_url="https://nextbubble.app/privacy")
        return ["--external-beta", "--free-pilot"] + [
            part for name, value in self.flags.items() if not name.endswith("_sku")
            for part in ("--" + name.replace("_", "-"), value)
        ]

    def test_crossed_deployments_rejected_before_archive(self):
        paid = [part for k,v in self.flags.items() for part in ("--"+k.replace("_","-"), v)]
        free = self.beta_args()
        for flags in [
            paid + ["--service-host", "NEXTBUBBLE-API.onrender.com"],
            paid + ["--service-host", "qa.invalid"],
            paid + ["--sponsored-practice", "--practice-host", "nextbubble-api.onrender.com"],
            free + ["--service-host", "NextBubble-Purchase-QA.onrender.com"],
            free[1:] + ["--service-host", "nextbubble-purchase-qa.onrender.com"],
            free[1:] + ["--service-host", "nextbubble-api.onrender.com", "--sponsored-practice"],
        ]:
            with self.subTest(flags=flags), self.assertRaises(SystemExit):
                main(flags)
        self.assertFalse(self.calls)
        self.assertFalse(self.out.exists())

    def test_external_beta_records_verified_free_export_only(self):
        with patch("builtins.print"):
            main(self.beta_args())
        self.assertIn("scripts/check-release.py", self.calls[-1])
        self.assertEqual(json.loads((self.out / "verified.json").read_text()), {
            "sponsored_practice": False, "channel": "external-beta", "team": self.flags["team"], "bundle_id": "com.jkalash.nextbubble",
            "build": self.flags["build"], "revision": sha, "service_host": self.flags["service_host"],
            "privacy_url": self.flags["privacy_url"], "ipa": "Export/Qa.ipa",
            "sha256": hashlib.sha256((self.out / "Export/Qa.ipa").read_bytes()).hexdigest()
        })

    def test_external_sponsorship_needs_beta_host_and_records_opt_in(self):
        self.sponsored = True
        args = self.beta_args()+["--sponsored-practice","--service-host","nextbubble-api.onrender.com"]
        for invalid in [["--practice-host","another.internal"],["--service-host","NEXTBUBBLE-API.onrender.com"]]:
            with self.assertRaises(SystemExit):
                main(args+invalid)
        self.assertFalse(self.calls)
        with patch("builtins.print"):
            main(args)
        self.assertIn("--sponsored-practice", self.calls[-1])
        self.assertIs(json.loads((self.out/"verified.json").read_text())["sponsored_practice"], True)

    def test_external_beta_rejects_billing_misrouted_sponsorship_and_placeholder_endpoints(self):
        args = self.beta_args()
        for bad in [args[:1] + args[2:], args + ["--monthly-sku", "app.month"],
                    args + ["--sponsored-practice"], args + ["--service-host", "api.example.com"],
                    args + ["--privacy-url", "https://example.com/privacy"]]:
            with self.assertRaises(SystemExit):
                main(bad)
        self.assertFalse(self.calls)

    def test_failed_external_beta_never_writes_receipt(self):
        for failure, error in [("pin", SystemExit), ("signature", subprocess.CalledProcessError),
                               ("changed", SystemExit)]:
            self.failure = failure
            self.out = self.out.with_name(failure)
            self.flags["output"] = str(self.out)
            with self.assertRaises(error):
                main(self.beta_args())
            self.assertFalse((self.out / "verified.json").exists())

    def test_free_build_rejects_products(self):
        with self.assertRaisesRegex(SystemExit, "cannot include products"):
            main(["--free-pilot"] + [part for k,v in self.flags.items() for part in ("--"+k.replace("_","-"), v)])
        self.assertEqual(self.calls, [])

    def test_sponsored_practice_is_explicit_and_separate_in_internal_purchase_qa(self):
        args = [v for k, value in self.flags.items() for v in ("--"+k.replace("_", "-"), value)]
        option = ["--practice-host", "practice.nextbubble.internal"]
        sponsor = ["--sponsored-practice"]
        for invalid in [option, sponsor, sponsor + option + ["--free-pilot"], sponsor + option + ["--external-beta"],
                        sponsor + ["--practice-host", self.flags["service_host"].upper()],
                        sponsor + ["--practice-host", "practice.example.com"], sponsor + ["--practice-host", ""]]:
            with self.subTest(invalid=invalid), self.assertRaises(SystemExit):
                main(args + invalid)
        self.assertFalse(self.calls)
        self.sponsored = True
        self.practice_host = option[1]
        with patch("builtins.print"):
            main(args + sponsor + option)
        verify = self.calls[-1]
        self.assertIn("--sponsored-practice", verify)
        self.assertEqual(verify[verify.index("--practice-host")+1], self.practice_host)
        self.assertFalse((self.out / "verified.json").exists())

    def test_free_private_sponsorship_keeps_the_service_host(self):
        self.free = self.sponsored = True
        args = ["--free-pilot", "--sponsored-practice"] + [
            v for k, value in self.flags.items() if not k.endswith("_sku")
            for v in ("--"+k.replace("_", "-"), value)]
        with patch("builtins.print"):
            main(args)
        self.assertIn("--sponsored-practice", self.calls[-1])
        self.assertNotIn("--practice-host", self.calls[-1])

    def test_isolated_export(self):
        with patch("builtins.print"):
            self.invoke()
        self.assertIn("--signed", self.calls[-1])
        self.assertEqual(set(self.out.iterdir()), {self.out / "Export", self.out / "purchase-qa.json"})
        self.assertFalse(json.loads((self.out / "purchase-qa.json").read_text())["trial_first"])

    def test_internal_trial_receipt_matches_inspected_build(self):
        with patch("builtins.print"):
            main(["--trial-first"] + [v for k, value in self.flags.items() for v in ("--"+k.replace("_","-"), value)])
        self.assertIn("--trial-first", self.calls[-1])
        self.assertTrue(any("NEXTBUBBLE_TRIAL_FIRST=YES" in c for c in self.calls))
        raw = (self.out / "purchase-qa.json").read_text()
        self.assertNotIn(key, raw)
        receipt = json.loads(raw)
        self.assertEqual(receipt["channel"], "internal-purchase-qa")
        self.assertTrue(receipt["trial_first"])
        self.assertEqual(receipt["revision"], sha)
        self.assertEqual(receipt["sha256"], hashlib.sha256((self.out / receipt["ipa"]).read_bytes()).hexdigest())
        self.assertFalse((self.out / "verified.json").exists())

    def test_internal_ipa_replaced_during_validation(self):
        self.failure = "changed"
        with self.assertRaisesRegex(SystemExit, "IPA changed"):
            self.invoke()
        self.assertFalse((self.out / "purchase-qa.json").exists())

    def test_invalid_key_revision_sku_or_existing_output_never_archives(self):
        for bad in ["test_" + "Z"*24, "sk_" + "Z"*24, "appl_synthetic"]:
            with patch.dict(os.environ, NEXTBUBBLE_RC_PUBLIC_KEY=bad), self.assertRaises(SystemExit):
                self.invoke()
        for bad in [dict(revision="HEAD"), dict(revision="b"*40), dict(monthly_sku="app.year"),
                    dict(service_host="$(HOME)"), dict(privacy_url="http://qa.internal")]:
            with self.assertRaises(SystemExit):
                self.invoke(**bad)
        self.out.mkdir()
        with self.assertRaises(SystemExit):
            self.invoke()
        self.assertTrue(all(call[0] == "git" for call in self.calls))

    def test_no_export_with_local_overrides_or_changed_packages(self):
        for failure in ("local", "pin"):
            self.failure = failure
            with self.assertRaises(SystemExit):
                self.invoke(output=str(self.out.with_name(failure)))
        self.assertFalse(any("-exportArchive" in call for call in self.calls))

    def test_ambiguous_export_rejected(self):
        self.failure = "duplicate"
        with self.assertRaisesRegex(SystemExit, "one exported IPA"):
            self.invoke()

    def test_signed_inspection_failure_propagates(self):
        self.failure = "signature"
        with self.assertRaises(subprocess.CalledProcessError):
            self.invoke()


class TestFlightWrapper(unittest.TestCase):
    def invoke(self, *args):
        with tempfile.TemporaryDirectory() as tmp:
            scripts = Path(tmp) / "scripts"
            scripts.mkdir()
            wrapper = scripts / "testflight.sh"
            wrapper.write_bytes(Path(__file__).with_name(wrapper.name).read_bytes())
            (scripts / "archive-purchase-qa.py").write_text("import json, sys; print(json.dumps(sys.argv[1:]))")
            return subprocess.run(["bash", str(wrapper), *args], capture_output=True, text=True, env={
                "PATH": os.environ["PATH"], "DEVELOPMENT_TEAM": "A123456789",
                "NEXTBUBBLE_SOURCE_REVISION": sha, "NEXTBUBBLE_SERVICE_HOST": "qa.example.org",
                "NEXTBUBBLE_PRIVACY_URL": "https://qa.example.org/privacy",
                "NEXTBUBBLE_SPONSORED_PRACTICE": "YES", "NEXTBUBBLE_RC_PUBLIC_KEY": key,
            })

    def test_external_beta_ignores_purchase_environment(self):
        result = self.invoke("external-beta", "325")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout), [
            "--free-pilot", "--external-beta", "--service-host", "nextbubble-api.onrender.com",
            "--privacy-url", "https://nextbubble.app/privacy", "--team", "A123456789",
            "--revision", sha, "--build", "325", "--output", "build/TestFlight/325"])

    def test_external_beta_sponsorship_requires_exact_flag(self):
        option = "--sponsored-practice"
        result = self.invoke("external-beta", "325", option)
        self.assertEqual(result.returncode, 0, result.stderr)
        args = json.loads(result.stdout)
        self.assertEqual(args.count(option), 1)
        self.assertIn("nextbubble-api.onrender.com", args)
        self.assertNotIn("--practice-host", args)
        for extra in [("archive","325",option), ("external-beta","325","--sponsor"),
                      ("external-beta","325",option,"--service-host","qa.example.org")]:
            self.assertEqual(self.invoke(*extra).returncode, 2)

    def test_internal_stays_internal_and_unknown_commands_fail(self):
        result = self.invoke("archive", "326")
        flags = json.loads(result.stdout)
        self.assertIn("--free-pilot", flags)
        self.assertIn("qa.example.org", flags)
        self.assertNotIn("--external-beta", flags)
        for args in [("upload", "325"), ("external-beta", "0"), ("archive", "325", "--external-beta")]:
            self.assertEqual(self.invoke(*args).returncode, 2)


if __name__ == "__main__":
    unittest.main()
