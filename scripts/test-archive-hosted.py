"""Exercise the hosted release boundary without Apple, signing or model calls."""
import hashlib
import json
import os
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest
from unittest.mock import patch

main = runpy.run_path(str(Path(__file__).with_name('archive-hosted.py')))['main']
SHA = 'a' * 40


class HostedArchiveTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.output = Path(self.tmp.name) / '290'
        self.calls = []
        self.fail_validation = False
        self.flags = dict(team='A123456789', build='290', revision=SHA,
                          service_host='api.nextbubble.app', privacy_url='https://nextbubble.app/privacy',
                          output=str(self.output))

    def run_archive(self):
        with patch.dict(os.environ, {'OPENAI_API_KEY':'must-not-reach-xcode', 'XCODE_XCCONFIG_FILE':'bad'}), \
             patch('subprocess.run', side_effect=self.fake):
            main([v for k, value in self.flags.items() for v in ['--'+k.replace('_','-'), value]])

    def fake(self, args, *, cwd, env, **kwargs):
        self.assertNotIn('OPENAI_API_KEY', env)
        self.assertNotIn('XCODE_XCCONFIG_FILE', env)
        self.calls.append(args)
        result = ''
        if args[:2] == ('git', 'rev-parse'):
            result = SHA
        elif args[0] == 'tar':
            pin = cwd / 'NextBubble.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved'
            pin.parent.mkdir(parents=True)
            pin.write_bytes(b'locked packages')
        elif '--print-allowance' in args:
            result = 'reviewed allowance'
        elif args[0] == 'xcodebuild' and '-exportArchive' in args:
            export = Path(args[args.index('-exportPath')+1])
            export.mkdir()
            (export/'NextBubble.ipa').write_bytes(b'signed-ipa-fixture')
        elif args[0] == 'ditto':
            (cwd/'Unpacked/Payload/NextBubble.app').mkdir(parents=True)
        elif 'scripts/check-release.py' in args:
            self.assertNotIn('--fixture', args)
            self.assertIn('--service-host', args)
            if self.fail_validation:
                raise subprocess.CalledProcessError(1, args)
        return subprocess.CompletedProcess(args, 0, stdout=result)

    def test_exact_revision_hosted_project_and_verified_receipt(self):
        self.run_archive()
        archive = next(c for c in self.calls if c[-1] == 'archive')
        self.assertIn('NextBubbleHosted.xcodeproj', archive)
        self.assertIn('NEXTBUBBLE_SOURCE_REVISION='+SHA, archive)
        self.assertIn('NEXTBUBBLE_SPONSORED_PRACTICE=NO', archive)
        receipt = json.loads((self.output/'verified.json').read_text())
        self.assertEqual(receipt['sha256'], hashlib.sha256(b'signed-ipa-fixture').hexdigest())
        self.assertEqual(receipt['revision'], SHA)
        self.assertFalse(any('destination=upload' in str(c) for c in self.calls))

    def test_failed_release_check_never_marks_an_ipa_verified(self):
        self.fail_validation = True
        with self.assertRaises(subprocess.CalledProcessError):
            self.run_archive()
        self.assertFalse((self.output/'verified.json').exists())

    def test_placeholder_or_unsafe_endpoint_fails_before_output(self):
        for field, value in [('service_host','api.example.com'), ('service_host','api.nextbubble.app/path'),
                             ('privacy_url','https://user:password@nextbubble.app/privacy'),
                             ('privacy_url','http://nextbubble.app/privacy'), ('build','../290')]:
            with self.subTest(field=field, value=value):
                old = self.flags[field]
                self.flags[field] = value
                with self.assertRaises(SystemExit):
                    self.run_archive()
                self.assertFalse(self.output.exists())
                self.flags[field] = old


if __name__ == '__main__':
    unittest.main()
