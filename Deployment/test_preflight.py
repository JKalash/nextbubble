"""Run with python3 -B Deployment/test_preflight.py. All values are synthetic."""
from contextlib import redirect_stderr, redirect_stdout
import hashlib
import io
import json
from pathlib import Path
import re
import sys
import tempfile
import unittest
from unittest.mock import patch

import check_activation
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
        self.assertEqual(preflight.KEYS | {"AlarmTopicName"}, set(re.findall(r"^  (\w+):", block, re.M)))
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
                     entries(AlarmTopicName="unapproved"),
                     entries(DailyRequests=100), entries(EuropeanProjectVerified=False),
                     [{**entries()[0], "UsePreviousValue": True}] + entries()[1:]):
            with self.assertRaises(ValueError):
                check(data)
        raw = json.dumps(entries()).replace('{"ParameterKey"', '{"ParameterKey":"Other","ParameterKey"', 1)
        with self.assertRaises(ValueError):
            preflight.validate(raw.encode(), **EXPECTED)

    def test_only_serve_and_monitor_the_reviewed_pilot(self):
        def ref(name):
            return {"Ref": name}

        alias = {"DNSName": {"Fn::GetAtt": ["LB", "DNSName"]},
                 "HostedZoneId": {"Fn::GetAtt": ["LB", "CanonicalHostedZoneID"]}}
        dns = {"HostedZoneId": ref("PrivateZone"), "Name": ref("Host"), "Type": "A", "AliasTarget": alias}
        action = {"Type": "forward", "TargetGroupArn": ref("Pool")}
        listener = {"LoadBalancerArn": ref("LB"), "DefaultActions": [action]}
        pool = {"HealthCheckPath": "/ready", "Port": 8080, "Protocol": "HTTP", "TargetType": "ip"}
        target = {"ContainerName": "nextbubble", "ContainerPort": 8080, "TargetGroupArn": ref("Pool")}
        logging = {"awslogs-group": ref("Logs"), "awslogs-region": ref("AWS::Region")}
        container = {"Name": "nextbubble", "Image": ref("Image"), "PortMappings": [{"ContainerPort": 8080}],
                     "LogConfiguration": {"LogDriver": "awslogs", "Options": logging}}
        resources = {
            "Cluster": {"Type": "AWS::ECS::Cluster"},
            "Task": {"Type": "AWS::ECS::TaskDefinition", "Properties": {"ContainerDefinitions": [container]}},
            "Service": {"Type": "AWS::ECS::Service", "Properties": {
                "Cluster": ref("Cluster"), "TaskDefinition": ref("Task"), "LoadBalancers": [target]}},
            "Alias": {"Type": "AWS::Route53::RecordSet", "Properties": dns},
            "Listener": {"Type": "AWS::ElasticLoadBalancingV2::Listener", "Properties": listener},
            "Pool": {"Type": "AWS::ElasticLoadBalancingV2::TargetGroup", "Properties": pool},
        }
        preflight.validate_service_path(resources)
        with self.assertRaises(ValueError):
            preflight.validate_service_path({**resources, "Override": {"Type": "AWS::ElasticLoadBalancingV2::ListenerRule"}})
        for obj, change in (
                (dns, {"Name": "old.internal"}), (dns, {"HostedZoneId": "ZOLD"}),
                (alias, {"DNSName": "old.internal"}), (listener, {"LoadBalancerArn": "old"}),
                (action, {"TargetGroupArn": "old"}), (pool, {"HealthCheckPath": "/health"}),
                (pool, {"Matcher": {"HttpCode": "200-499"}}), (pool, {"HealthCheckPort": "8081"}),
                (target, {"TargetGroupArn": "old"}), (target, {"ContainerPort": 8081}),
                (container, {"Image": "old"}), (container, {"Name": "other"}),
                (container, {"PortMappings": [{"ContainerPort": 8081}]}),
                (logging, {"awslogs-group": "old"}), (logging, {"awslogs-region": "other"})):
            with self.subTest(change=change), patch.dict(obj, change), self.assertRaises(ValueError):
                preflight.validate_service_path(resources)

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


class ActivationTests(unittest.TestCase):
    def setUp(self):
        self.topic = "private-notices"
        self.topic_arn = f"arn:aws:sns:eu-west-1:{ACCOUNT}:{self.topic}"
        stopped = json.dumps(entries()).encode()
        self.reviewed = dict(EXPECTED, topic_name=self.topic, stopped_parameters=stopped,
                             stopped_sha256=hashlib.sha256(stopped).hexdigest())
        del self.reviewed["region"]
        self.active = dict(EnableAfterReview="yes", EuropeanProjectVerified="true", AlarmTopicName=self.topic)
        self.evidence = dict(Owner=ACCOUNT, TopicArn=self.topic_arn, PendingConfirmation="false", FilterPolicy=None,
                             SubscriptionArn=self.topic_arn + ":12345678-0000-0000-0000-abcdef123456")

    def verify(self, changes=None, **fields):
        raw = json.dumps(entries(**{**self.active, **(changes or {})})).encode()
        check_activation.validate_activation(raw, json.dumps({**self.evidence, **fields}).encode(), **self.reviewed)

    def test_activation_is_separate_from_stopped_and_sponsored_checks(self):
        self.verify()
        with self.assertRaises(ValueError):
            check(entries(**self.active))
        for key, wrong in (("EnableAfterReview", "no"), ("EuropeanProjectVerified", "false"),
                           ("AlarmTopicName", "off"), ("AlarmTopicName", "different"), ("DailyPractice", "5"),
                           ("Host", "other.private.internal"), ("APPLE_PRODUCT_ID", "test")):
            with self.subTest(field=key), self.assertRaises(ValueError):
                self.verify({key: wrong})

    def test_activation_cannot_change_other_reviewed_values(self):
        for changes in (dict(TesterGroup=VALUES["OperatorGroup"], OperatorGroup=VALUES["TesterGroup"]),
                        dict(DailyRequests="1000"), dict(PrivateA="subnet-03abc123"),
                        dict(Vpc="vpc-01234567"),
                        dict(Certificate=VALUES["Certificate"].replace("/12345678", "/12345679")),
                        dict(RuntimeSecret=VALUES["RuntimeSecret"].replace("service-", "alternate-"))):
            with self.subTest(keys=list(changes)), self.assertRaises(ValueError):
                self.verify(changes)

    def test_activation_requires_the_exact_approved_stopped_file(self):
        for changed in (self.reviewed["stopped_parameters"] + b" ", json.dumps(entries(DailyRequests="500")).encode()):
            with patch.dict(self.reviewed, stopped_parameters=changed), self.assertRaisesRegex(ValueError, "SHA-256"):
                self.verify({"DailyRequests": "500"})
        for value in ("", "0" * 64):
            with patch.dict(self.reviewed, stopped_sha256=value), self.assertRaisesRegex(ValueError, "SHA-256"):
                self.verify()

    def test_activation_rechecks_the_stopped_configuration(self):
        for changes in (dict(EnableAfterReview="yes"), dict(EuropeanProjectVerified="true"),
                        dict(AlarmTopicName=self.topic), dict(DailyRequests="1001"),
                        dict(OperatorGroup=VALUES["TesterGroup"])):
            stopped = json.dumps(entries(**changes)).encode()
            with patch.dict(self.reviewed, stopped_parameters=stopped, stopped_sha256=hashlib.sha256(stopped).hexdigest()):
                with self.subTest(keys=list(changes)), self.assertRaises(ValueError):
                    self.verify({**changes, **self.active})

    def test_activation_allows_reordered_fields_and_preserves_a_custom_cap(self):
        stopped = json.dumps(entries(DailyRequests="17")).encode()
        active = json.dumps(entries(DailyRequests="17", **self.active)[::-1], indent=2).encode()
        reviewed = dict(self.reviewed, stopped_parameters=stopped, stopped_sha256=hashlib.sha256(stopped).hexdigest())
        check_activation.validate_activation(active, json.dumps(self.evidence).encode(), **reviewed)

    def test_confirmed_unfiltered_subscription_only(self):
        for key, wrong in (("PendingConfirmation", "true"), ("PendingConfirmation", False),
                           ("Owner", "000000000001"), ("TopicArn", self.topic_arn.replace("eu-west-1", "us-east-1")),
                           ("SubscriptionArn", "pending confirmation"),
                           ("SubscriptionArn", self.evidence["SubscriptionArn"].replace(self.topic, "other")),
                           ("FilterPolicy", '{"only":["some"]}'), ("Endpoint", "private")):
            with self.subTest(field=key), self.assertRaises(ValueError):
                self.verify(**{key: wrong})
        del self.evidence["FilterPolicy"]
        with self.assertRaises(ValueError):
            self.verify()

    def test_check_every_alarm_and_preserve_the_off_switch(self):
        route = {"Fn::Sub": "arn:aws:sns:${AWS::Region}:${AWS::AccountId}:${AlarmTopicName}"}
        topic = {"Default": "off", "AllowedPattern": "[A-Za-z0-9_-]{1,256}"}
        guard = {"Fn::Or": [{"Fn::Equals": [{"Ref": "EnableAfterReview"}, "no"]},
                            {"Fn::Not": [{"Fn::Equals": [{"Ref": "AlarmTopicName"}, "off"]}]}]}
        alarms = {i: {"Type": "AWS::CloudWatch::Alarm", "Condition": "Enabled",
                      "Properties": {"ActionsEnabled": True, "AlarmActions": [route]}} for i in range(13)}
        template = {"Parameters": {"AlarmTopicName": topic, "EnableAfterReview": {"Default": "no"}},
                    "Conditions": {"Enabled": {"Fn::Equals": [{"Ref": "EnableAfterReview"}, "yes"]}},
                    "Rules": {"Environment": {"Assertions": [{"Assert": guard}]}}, "Resources": alarms}
        check_activation.validate_routes(template)
        for alarm in alarms.values():
            with patch.dict(alarm["Properties"], AlarmActions=[]), self.assertRaises(ValueError):
                check_activation.validate_routes(template)
        for change in ({"AlarmActions": ["wrong"]}, {"AlarmActions": [route, "extra"]},
                       {"ActionsEnabled": False}, {"OKActions": [route]}):
            with patch.dict(alarms[0]["Properties"], change), self.assertRaises(ValueError):
                check_activation.validate_routes(template)
        with patch.dict(topic, Default="enabled"), self.assertRaises(ValueError):
            check_activation.validate_routes(template)
        with patch.dict(template["Rules"]["Environment"], Assertions=[]), self.assertRaises(ValueError):
            check_activation.validate_routes(template)
        del alarms[0]
        with self.assertRaises(ValueError):
            check_activation.validate_routes(template)


class SponsorshipTests(unittest.TestCase):
    def setUp(self):
        self.live = dict(EnableAfterReview="yes", EuropeanProjectVerified="true",
                         AlarmTopicName="private-notices")
        self.rollback = json.dumps(entries(**self.live)).encode()
        self.digest = hashlib.sha256(self.rollback).hexdigest()

    def verify(self, cap="20", builds="270,271", app="271", changes=None, rollback=None):
        values = {**self.live, "DailyPractice": cap, "PracticeBuilds": builds, **(changes or {})}
        proposed = json.dumps(entries(**values)[::-1]).encode()
        check_activation.validate_sponsorship(proposed, rollback or self.rollback, activation_sha256=self.digest,
                                              daily_practice=cap, practice_builds=builds, build=app)

    def test_sponsorship_requires_an_approved_cap_inside_the_global_limit(self):
        for cap in ("1", "20", "100"):
            self.verify(cap)
        for cap in ("", "0", "01", "-1", "0.5", "101", "1001", "3e1"):
            with self.subTest(cap=cap), self.assertRaises(ValueError):
                self.verify(cap)

    def test_requires_reviewed_testflight_build_in_exact_list(self):
        self.verify(builds="271")
        self.verify(builds=",".join(str(n) for n in range(270, 280)))
        for builds in ("off", "*", "271,271", "271,0", "0271", "271, 272", "271,1.1", "271,1000000000",
                       "1271", "271,", ",".join(str(n) for n in range(270, 281))):
            with self.subTest(builds=builds), self.assertRaises(ValueError):
                self.verify(builds=builds)

    def test_sponsorship_preserves_active_settings_and_rollback(self):
        for change in (dict(PracticeBuilds="271,272"), dict(DailyPractice="21"), dict(DailyRequests="101"),
                       dict(AlarmTopicName="other"), dict(EnableAfterReview="no"), dict(EuropeanProjectVerified="false"),
                       dict(TesterGroup=VALUES["OperatorGroup"]), dict(APPLE_PRODUCT_ID="product")):
            with self.subTest(keys=list(change)), self.assertRaises(ValueError):
                self.verify(changes=change)
        with self.assertRaisesRegex(ValueError, "SHA-256"):
            self.verify(rollback=self.rollback + b" ")
        for change in (dict(PracticeBuilds="270"), dict(DailyPractice="1")):
            rollback = json.dumps(entries(**self.live, **change)).encode()
            self.digest = hashlib.sha256(rollback).hexdigest()
            with self.assertRaisesRegex(ValueError, "disable"):
                self.verify(rollback=rollback)


if __name__ == "__main__":
    unittest.main()
