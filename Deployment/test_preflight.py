"""Run with python3 -B Deployment/test_preflight.py. All values are synthetic."""
from contextlib import redirect_stderr, redirect_stdout
import io
import json
from pathlib import Path
import re
import sys
import tempfile
import unittest
from unittest.mock import patch

import preflight


ACCOUNT = "012345678901"
VALUES = {
    "Vpc": "vpc-0123456789abcdef0",
    "PrivateA": "subnet-01abc123",
    "PrivateB": "subnet-02abc123",
    "TesterGroup": "sg-01234567",
    "OperatorGroup": "sg-89abcdef",
    "Host": "trial.nextbubble.internal",
    "PrivateZone": "Z000000000000",
    "Certificate": f"arn:aws:acm:eu-west-1:{ACCOUNT}:certificate/12345678-0000-0000-0000-abcdef123456",
    "RuntimeSecret": f"arn:aws:secretsmanager:eu-west-1:{ACCOUNT}:secret:nextbubble/staging/service-12Ab34",
    "Image": f"{ACCOUNT}.dkr.ecr.eu-west-1.amazonaws.com/private/service@sha256:" + "ab" * 32,
    "EnableAfterReview": "no",
    "EuropeanProjectVerified": "false",
    "DailyRequests": "100",
    "DailyPractice": "0",
    "PracticeBuilds": "off",
}
EXPECTED = dict(region="eu-west-1", account=ACCOUNT, service_host=VALUES["Host"],
                private_zone=VALUES["PrivateZone"], image=VALUES["Image"])


def entries(**changes):
    return [{"ParameterKey": k, "ParameterValue": v} for k, v in {**VALUES, **changes}.items()]


def check(data, **overrides):
    preflight.validate(json.dumps(data).encode(), **{**EXPECTED, **overrides})


class PreflightTests(unittest.TestCase):
    def test_initial_inputs_and_template_match(self):
        template = Path(__file__).with_name("eu-staging.yaml").read_text()
        block = template.split("\nParameters:\n")[1].split("\nRules:\n")[0]
        self.assertEqual(preflight.KEYS, set(re.findall(r"^  (\w+):", block, re.M)))
        for cap in ("1", "100", "1000"):
            check(entries(DailyRequests=cap))

    def test_only_the_reviewed_task_can_run(self):
        bindings = {"Cluster": {"Ref": "Cluster"}, "TaskDefinition": {"Ref": "Task"}}
        resources = {
            "Cluster": {"Type": "AWS::ECS::Cluster"},
            "Task": {"Type": "AWS::ECS::TaskDefinition"},
            "Service": {"Type": "AWS::ECS::Service", "Properties": bindings},
        }
        preflight.validate_service(resources)
        for key, wrong in (("TaskDefinition", "legacy:4"), ("TaskDefinition", {"Ref": "OtherTask"}),
                           ("Cluster", "other-cluster")):
            with self.subTest(field=key, value=wrong), patch.dict(bindings, {key: wrong}), self.assertRaises(ValueError):
                preflight.validate_service(resources)
        for name in ("Task", "Service"):
            with self.subTest(extra=name), self.assertRaises(ValueError):
                preflight.validate_service({**resources, "Other" + name: resources[name]})

    def test_closed_schema(self):
        for data in (VALUES, entries()[1:], entries() + entries()[:1], entries(APPLE_PRODUCT_ID="product"),
                     entries(DailyRequests=100), entries(EuropeanProjectVerified=False),
                     [{**entries()[0], "UsePreviousValue": True}] + entries()[1:]):
            with self.assertRaises(ValueError):
                check(data)
        raw = json.dumps(entries()).replace('{"ParameterKey"', '{"ParameterKey":"Other","ParameterKey"', 1)
        with self.assertRaises(ValueError):
            preflight.validate(raw.encode(), **EXPECTED)

    def test_separation_and_activation(self):
        for key, bad in (("PrivateA", VALUES["PrivateB"]), ("OperatorGroup", VALUES["TesterGroup"]),
                         ("TesterGroup", "sg-abc123"), ("Vpc", "vpc-bad"), ("PrivateB", "subnet-0000000g"),
                         ("EnableAfterReview", "yes"), ("EuropeanProjectVerified", "true"),
                         ("DailyPractice", "5"), ("PracticeBuilds", "272"), ("DailyRequests", "1001"), ("DailyRequests", "0"), ("DailyRequests", "1.5")):
            with self.subTest(key=key), self.assertRaises(ValueError):
                check(entries(**{key: bad}))

    def test_reviewed_targets(self):
        for override in (dict(region="us-east-1"), dict(account="000000000001"),
                         dict(private_zone="Z11111111"), dict(service_host="other.nextbubble.internal"),
                         dict(image=VALUES["Image"][:-1] + "0")):
            with self.assertRaises(ValueError):
                check(entries(), **override)
        for host in ("127.0.0.1", "example.com", "https://trial.internal", "trial..internal", "staging.invalid"):
            with self.assertRaises(ValueError):
                check(entries(Host=host), service_host=host)

    def test_region_account_and_immutable_image(self):
        for key in ("Certificate", "RuntimeSecret", "Image"):
            for old, new in ((ACCOUNT, "000000000001"), ("eu-west-1", "eu-west-2")):
                bad = VALUES[key].replace(old, new)
                with self.assertRaises(ValueError):
                    check(entries(**{key: bad}), **({"image": bad} if key == "Image" else {}))
        for bad in (VALUES["Image"].replace("private/", "../"), VALUES["Image"][:-1],
                    VALUES["Image"].split("@")[0] + ":latest", VALUES["Image"].replace("@", ":latest@")):
            with self.assertRaises(ValueError):
                check(entries(Image=bad), image=bad)
        with self.assertRaises(ValueError):
            check(entries(RuntimeSecret=VALUES["RuntimeSecret"].replace("staging", "production")))

    def test_cli_no_parameter_echo(self):
        flags = [part for key, target in EXPECTED.items() for part in ("--" + key.replace("_", "-"), target)]
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "inputs.json"
            output = io.StringIO()
            with patch.object(sys, "argv", ["preflight.py", *flags, str(path)]), \
                    redirect_stderr(output), redirect_stdout(output):
                path.write_text(json.dumps(entries()))
                preflight.main()
                self.assertIn("SHA-256", output.getvalue())
                path.write_text(json.dumps(entries(RuntimeSecret="do-not-print-this")))
                with self.assertRaises(SystemExit) as failure:
                    preflight.main()
                self.assertEqual(failure.exception.code, 2)
            self.assertNotIn("do-not-print-this", output.getvalue())
            self.assertNotIn(ACCOUNT, output.getvalue())


if __name__ == "__main__":
    unittest.main()
