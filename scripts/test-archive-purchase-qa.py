"""Simulate git, Xcode, extraction and inspection. Never sign or contact a service."""
import hashlib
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

    def fake(self, args, *, cwd, env, **kwargs):
        self.assertFalse(set(self.overrides) & set(env))
        self.assertNotIn("-allowProvisioningUpdates", args)
        self.calls.append(args)
        result = ""
        if args[:2] == ("git", "rev-parse"):
            result = sha
        elif args[:2] == ("git", "archive"):
            self.assertEqual(args[-1], sha)
        elif args[0] == "tar":
            (cwd / "Config").mkdir()
            (cwd / "Config/PurchaseQA.resolved").write_bytes(b"pins")
            if self.failure == "local":
                (cwd / "Config/LocalSigning.xcconfig").touch()
        elif "--print-allowance" in args:
            result = "daily limits"
        elif args[0] == "xcodegen":
            self.assertEqual(args[-1], "hosted.yml" if self.free else "revenuecat-sandbox.yml")
        elif args[-1] == "archive" and self.free:
            self.assertIn("NextBubbleHosted.xcodeproj", args)
            self.assertIn("TRANSLATE_BUNDLE_BASE=com.jkalash.nextbubble", args)
            self.assertIn("NEXTBUBBLE_SPONSORED_PRACTICE=NO", args)
            self.assertFalse(any("NEXTBUBBLE_RC_" in arg or key in arg for arg in args))
        elif "scripts/check-release.py" in args and self.free:
            self.assertIn("--bundle-id", args)
            self.assertIn("com.jkalash.nextbubble", args)
            self.assertIn(sha, args)
            self.assertNotIn("--fixture", args)
        elif args[-1] == "archive":
            self.assertIn("-onlyUsePackageVersionsFromResolvedFile", args)
            self.assertIn("NextBubblePurchaseQA.xcodeproj", args)
            self.assertIn("TRANSLATE_BUNDLE_BASE=com.jkalash.nextbubble", args)
            self.assertIn("NEXTBUBBLE_DAILY_ALLOWANCE=daily limits", args)
            self.assertIn("NEXTBUBBLE_SPONSORED_PRACTICE=NO", args)
            self.assertIn("NEXTBUBBLE_RC_PUBLIC_KEY=" + key, args)
            lock, = cwd.rglob("Package.resolved")
            self.assertEqual(lock.read_bytes(), b"pins")
            if self.failure == "pin":
                lock.write_bytes(b"drift")
        elif "-exportArchive" in args:
            options = plistlib.loads(Path(args[args.index("-exportOptionsPlist")+1]).read_bytes())
            self.assertEqual(options["destination"], "export")
            self.assertTrue(options["testFlightInternalTestingOnly"])
            self.assertFalse(options["uploadSymbols"] or options["manageAppVersionAndBuildNumber"])
            (self.out / "Export").mkdir()
            (self.out / "Export/Qa.ipa").touch()
            if self.failure == "duplicate":
                (self.out / "Export/Other.ipa").touch()
        elif args[0] == "ditto":
            (cwd / "Unpacked/Payload/NextBubble.app").mkdir(parents=True)
        elif "--signed" in args:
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

    def test_free_build_rejects_products(self):
        with self.assertRaisesRegex(SystemExit, "cannot include products"):
            main(["--free-pilot"] + [part for k,v in self.flags.items() for part in ("--"+k.replace("_","-"), v)])
        self.assertEqual(self.calls, [])

    def test_isolated_export(self):
        with patch("builtins.print"):
            self.invoke()
        self.assertIn("--signed", self.calls[-1])
        self.assertEqual(list(self.out.iterdir()), [self.out / "Export"])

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


if __name__ == "__main__":
    unittest.main()
