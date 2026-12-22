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
                              env={"PATH": "/usr/bin:/bin"})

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


if __name__ == "__main__":
    unittest.main()
