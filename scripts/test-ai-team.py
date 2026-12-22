"""Offline collaboration tests. Fake providers never call real models."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


class TeamTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.bin = self.root / "scripts"
        self.bin.mkdir()
        for name in ("ai-review.py", "ai-team.py"):
            shutil.copy(Path(__file__).with_name(name), self.bin)
        for name in ("claude", "agy", "codex"):
            stub = self.bin / name
            stub.write_text("""#!/bin/sh
if [ "$FAKE_FAIL" = yes ]; then exit 1; fi
if [ "$(basename "$0")" = agy ]; then
    for last do :; done
    echo "$last" >>"$RECORD"
else
    cat >>"$RECORD"
fi
if [ -e code ]; then
    echo updated > code
    echo unrelated > other
fi
echo "proposal from $(basename "$0")"
""")
            stub.chmod(0o755)
        self.git("init", "-q")
        self.git("config", "user.email", "test@example.invalid")
        self.git("config", "user.name", "Test")
        for name in ("code", "other"):
            (self.root / name).write_text(name + "\n")
        self.git("add", ".")
        self.git("commit", "-qm", "base")
        self.record = self.root / ".git/record"
        self.board = self.root / ".git/nextbubble/demo"
        self.env = dict(os.environ, PATH=f"{self.bin}:/usr/bin:/bin", RECORD=str(self.record))

    def git(self, *args):
        subprocess.run(["git", *args], cwd=self.root, check=True)

    def cli(self, *args, ok=True):
        result = subprocess.run([sys.executable, "-I", self.bin / "ai-team.py", "demo", *args],
                                env=self.env, cwd=self.root, text=True, capture_output=True)
        self.assertEqual(result.returncode == 0, ok, result.stderr + result.stdout)
        return result.stdout + result.stderr

    def send(self, *args):
        token = self.cli(*args).split("--send ")[1].split()[0]
        return self.cli(*args, "--send", token)

    def pair(self):
        self.cli("start", "experiment", "--peer", "claude")
        self.send("turn")
        self.cli("turn", "lead idea")
        self.send("turn")
        self.cli("turn", "test a counterexample")

    def test_independent_then_shared(self):
        self.cli("start", "experiment")
        self.cli("decide", "too early", "--own", "codex=code", ok=False)
        self.send("turn")
        self.assertNotIn("proposal from claude", self.cli("turn"))
        self.send("turn")
        self.cli("turn", "local idea")
        self.send("turn")
        self.assertIn("proposal from agy", self.record.read_text())
        self.assertIn("local idea", self.record.read_text())
        self.send("turn")
        self.assertIn("Next: codex", self.cli("status"))

    def test_preview_and_failure(self):
        self.cli("start", "safe", "--lead", "gemini", "--peer", "codex")
        self.cli("turn", "--include", ".env", ok=False)
        self.cli("note", "sk-" + "z" * 25, ok=False)
        preview = self.cli("turn", "--include", "code")
        token = preview.split("--send ")[1].split()[0]
        self.cli("turn", "--send", token, ok=False)
        self.assertFalse(self.record.exists())
        self.env["FAKE_FAIL"] = "yes"
        self.cli("turn", "--include", "code", "--send", token, ok=False)
        self.assertIn("Next: codex", self.cli("status"))
        del self.env["FAKE_FAIL"]
        self.send("turn")
        self.assertIn("proposal from codex", self.cli("status"))

    def test_file_ownership_and_candidate(self):
        self.pair()
        self.cli("decide", "test", "--own", "claude=code", "--own", "codex=code", ok=False)
        self.cli("decide", "test", "--own", "claude=code", "--own", "codex=other")
        self.cli("build", "gemini", ok=False)
        self.send("build", "claude")
        patch = next(self.board.glob("*.patch"))
        self.assertIn("+updated", patch.read_text())
        self.assertNotIn("unrelated", patch.read_text())
        self.assertEqual((self.root / "code").read_text(), "code\n")
        self.git("apply", "--check", patch)

    def test_note_reaches_build_and_expires_send(self):
        self.pair()
        self.cli("decide", "test", "--own", "claude=code")
        token = self.cli("build", "claude").split("--send ")[1].split()[0]
        before = self.record.read_text()
        self.cli("note", "timestamps are UTC")
        self.cli("build", "claude", "--send", token, ok=False)
        self.assertEqual(self.record.read_text(), before)
        self.assertFalse(list(self.board.glob("*.patch")))
        self.send("build", "claude")
        self.assertIn("timestamps are UTC", self.record.read_text()[len(before):])
        self.assertTrue(list(self.board.glob("*.patch")))

    def test_check_bound_to_commit(self):
        self.pair()
        self.cli("decide", "test", "--own", "claude=code")
        self.cli("check", "--", "true", ok=False)
        (self.root / "code").write_text("new")
        self.git("commit", "-qam", "implementation")
        self.cli("check", "--", "false", ok=False)
        self.assertIn("Check: FAIL", self.cli("status"))
        self.cli("check", "--", "echo", "evidence")
        self.assertIn("Check: PASS", self.cli("status"))
        (self.root / "code").write_text("newer")
        self.assertIn("Check: STALE", self.cli("status"))
        self.git("commit", "-qam", "changed")
        self.assertIn("Check: STALE", self.cli("status"))


if __name__ == "__main__":
    unittest.main()
