"""Offline checks for the review boundary. Never call provider CLIs."""
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


class ReviewTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        (self.root / "scripts").mkdir()
        self.script = shutil.copy(Path(__file__).with_name("ai-review.py"), self.root / "scripts")
        self.git("init", "-q")
        self.git("-c", "user.name=Test", "-c", "user.email=test@example.invalid",
                 "commit", "-qm", "base", "--allow-empty")
        for name in ("sample.txt", "other.txt", ".env"):
            (self.root / name).write_text(name + " staged")
        self.git("add", "-f", "sample.txt", "other.txt", ".env")
        (self.root / "sample.txt").write_text("unstaged")

    def git(self, *args):
        subprocess.run(["git", *args], cwd=self.root, check=True)

    def review(self, *args):
        return subprocess.run([sys.executable, self.script, "opus", "Test", *args],
                              cwd=self.root, text=True, capture_output=True,
                              env={"PATH": f"{self.root}/scripts:/usr/bin:/bin"})

    def test_scope_and_stale_preview(self):
        preview = self.review("sample.txt")
        self.assertEqual(preview.returncode, 0, preview.stderr)
        self.assertIn("sample.txt staged", preview.stdout)
        self.assertNotIn("other.txt", preview.stdout)
        self.assertNotIn("unstaged", preview.stdout)
        token = preview.stdout.split("--send ")[-1].split()[0]
        self.git("add", "sample.txt")
        result = self.review("sample.txt", "--send", token)
        self.assertEqual(result.returncode, 2)
        self.assertIn("preview changed", result.stderr)

    def test_refuse_broad_private_or_missing_paths(self):
        for name in (".", "*.txt", ".env", "../sample.txt", "missing.txt"):
            with self.subTest(name=name):
                self.assertEqual(self.review(name).returncode, 2)


    def commit(self):
        self.git("-c", "user.name=Test", "-c", "user.email=test@example.invalid",
                 "commit", "-qm", "fixture")

    def stage(self, name, data):
        (self.root / name).write_bytes(data)
        self.git("add", "-f", name)

    def test_branch_merge_base_and_deletions(self):
        self.commit()
        self.git("branch", "feature")
        self.stage("main.txt", b"unrelated main change")
        self.commit()
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")
        self.git("checkout", "-q", "feature")
        self.git("rm", "-q", "other.txt")
        staged = self.review("other.txt")
        self.assertIn("-other.txt staged", staged.stdout)
        self.stage("new.txt", b"branch addition")
        self.commit()
        self.stage("new.txt", b"index only")
        self.stage("sample.txt", b"local context")
        result = self.review("--branch", "--include", "sample.txt")
        self.assertEqual(result.returncode, 0, result.stderr)
        for expected in ("-other.txt staged", "+branch addition", "sample.txt staged"):
            self.assertIn(expected, result.stdout)
        for excluded in ("index only", "local context", "unrelated main change"):
            self.assertNotIn(excluded, result.stdout)
        selected = self.review("--branch", "other.txt")
        self.assertIn("-other.txt staged", selected.stdout)
        self.assertNotIn("branch addition", selected.stdout)

    def test_context_and_whole_file_approval(self):
        lines = [f"number {i:03}\n" for i in range(150)]
        self.stage("long.txt", "".join(lines).encode())
        self.commit()
        lines[75] = "change\n"
        self.stage("long.txt", "".join(lines).encode())
        result = self.review("long.txt")
        self.assertIn("number 015", result.stdout)
        self.assertIn("number 135", result.stdout)
        self.assertNotIn("\n number 014", result.stdout)
        self.assertNotIn("number 136", result.stdout)
        args = ("long.txt", "--include", "sample.txt", "--include", "other.txt")
        full = self.review(*args)
        self.assertIn("sample.txt staged", full.stdout)
        self.assertIn("other.txt staged", full.stdout)
        self.assertNotIn("unstaged", full.stdout)
        token = full.stdout.split("--send ")[-1].split()[0]
        self.stage("other.txt", b"updated context")
        self.assertIn("preview changed", self.review(*args, "--send", token).stderr)

    def test_approved_payload_matches_preview(self):
        fake = self.root / "scripts" / "claude"
        fake.write_text("#!/bin/sh\ncat\n")
        fake.chmod(0o755)
        args = ("sample.txt", "--include", "other.txt")
        preview = self.review(*args)
        payload, notice = preview.stdout.rsplit("\nPreview only.", 1)
        token = notice.split("--send ")[1].split()[0]
        result = self.review(*args, "--send", token)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, payload)
        self.assertEqual(self.review("sample.txt", "--send", token).returncode, 2)

    def test_secret_detection_before_preview_or_send(self):
        for secret in ("sk-" + "a" * 24, "ghp_" + "b" * 36, "Bearer " + "c" * 18,
                       "-----BEGIN " + "RSA PRIVATE KEY-----",
                       'api_key = "' + "x" * 16 + '"', "ACCESS_TOKEN=" + "d" * 25):
            self.stage("secret.txt", secret.encode())
            for args in [("secret.txt",), ("sample.txt", "--include", "secret.txt"),
                         ("secret.txt", "--send", "bogus")]:
                result = self.review(*args)
                self.assertEqual(result.returncode, 2)
                self.assertIn("likely secret", result.stderr)
                self.assertNotIn(secret, result.stderr + result.stdout)
                self.assertEqual(result.stdout, "")
        self.commit()
        self.git("rm", "-q", "secret.txt")
        self.assertIn("likely secret", self.review("secret.txt").stderr)

    def test_invalid_text_and_includes(self):
        for data in (b"\xff", b"\x00binary"):
            self.stage("bad.txt", data)
            for args in [("bad.txt",), ("sample.txt", "--include", "bad.txt")]:
                result = self.review(*args)
                self.assertEqual(result.returncode, 2)
                self.assertIn("UTF-8", result.stderr)
                self.assertNotIn("Traceback", result.stderr)
        self.stage("bad.txt", b"Binary files are mentioned in prose")
        self.assertEqual(self.review("bad.txt").returncode, 0)
        self.stage("large.txt", b"x" * 80000)
        (self.root / "link").symlink_to("sample.txt")
        self.git("add", "link")
        for path in (".env", ".", "link", "large.txt", "missing.txt", "../sample.txt"):
            self.assertEqual(self.review("sample.txt", "--include", path).returncode, 2)


if __name__ == "__main__":
    unittest.main()
