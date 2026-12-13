"""Offline gate for the first active pilot change set. Never contacts AWS.

Use the approved stopped parameters and their recorded SHA-256, a separately
reviewed topic name and a redacted subscription snapshot. See Deployment/README.md.
Check delivery before admitting testers.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re

from preflight import KEYS, parse_parameters, require, unique, validate as validate_stopped


TOPIC_PATTERN = "[A-Za-z0-9_-]{1,256}"
ACTION = {"Fn::Sub": "arn:aws:sns:${AWS::Region}:${AWS::AccountId}:${AlarmTopicName}"}


def validate_routes(template):
    require(template["Parameters"]["EnableAfterReview"]["Default"] == "no" and
            template["Conditions"]["Enabled"] == {"Fn::Equals": [{"Ref": "EnableAfterReview"}, "yes"]},
            "The pilot must start stopped")
    topic = template["Parameters"]["AlarmTopicName"]
    require(topic["Default"] == "off" and topic["AllowedPattern"] == TOPIC_PATTERN,
            "The stopped pilot must default to no notification topic")
    rule = template["Rules"]["Environment"]
    stopped = {"Fn::Equals": [{"Ref": "EnableAfterReview"}, "no"]}
    unset = {"Fn::Equals": [{"Ref": "AlarmTopicName"}, "off"]}
    guard = {"Fn::Or": [stopped, {"Fn::Not": [unset]}]}
    require("RuleCondition" not in rule and any(item["Assert"] == guard for item in rule["Assertions"]),
            "Require an existing topic before activation")
    alarms = [r for r in template["Resources"].values() if r["Type"] == "AWS::CloudWatch::Alarm"]
    require(len(alarms) == 13, "Review the complete pilot alarm inventory")
    for item in alarms:
        props = item["Properties"]
        actions = {key: value for key, value in props.items() if key.endswith("Actions")}
        require(item.get("Condition") == "Enabled" and props.get("ActionsEnabled") is True
                and actions == {"AlarmActions": [ACTION]}, "Each alarm must notify only the reviewed topic")


def validate_activation(raw, evidence, *, stopped_parameters, stopped_sha256, account, topic_name, **reviewed):
    require(hashlib.sha256(stopped_parameters).hexdigest() == stopped_sha256,
            "Stopped parameters differ from the approved SHA-256")
    stopped = validate_stopped(stopped_parameters, account=account, region="eu-west-1", **reviewed)
    values = parse_parameters(raw, KEYS | {"AlarmTopicName"})
    require(re.fullmatch(TOPIC_PATTERN, topic_name) and topic_name != "off",
            "Expected the reviewed pilot topic name")
    expected = dict(stopped, EnableAfterReview="yes", EuropeanProjectVerified="true", AlarmTopicName=topic_name)
    require(values == expected, "Only the two activation flags and the reviewed alarm topic may change")
    topic = f"arn:aws:sns:eu-west-1:{account}:{topic_name}"
    attrs = json.loads(evidence.decode("utf-8"), object_pairs_hook=unique)
    require(isinstance(attrs, dict) and set(attrs) == {
        "Owner", "TopicArn", "SubscriptionArn", "PendingConfirmation", "FilterPolicy"
    }, "Use only the five redacted subscription fields")
    require(attrs["Owner"] == account and attrs["TopicArn"] == topic
            and isinstance(attrs["SubscriptionArn"], str)
            and re.fullmatch(re.escape(topic) + ":[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}", attrs["SubscriptionArn"]),
            "Expected a subscription to the reviewed topic in this pilot account")
    require(attrs["PendingConfirmation"] == "false" and attrs["FilterPolicy"] is None,
            "Use a confirmed subscription without a message filter")


def read(path):
    with path.open("rb") as source:
        raw = source.read(65537)
    require(len(raw) <= 65536, "File exceeds 64 KiB")
    return raw


def main():
    from cfnlint.decode import decode
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("account", "service-host", "private-zone", "image", "topic-name"):
        parser.add_argument("--" + name, required=True)
    parser.add_argument("--stopped-parameters", type=Path, required=True, help="Approved initial parameter file")
    parser.add_argument("--stopped-sha256", required=True, help="Recorded SHA-256 from the initial preflight")
    parser.add_argument("--subscription", type=Path, required=True)
    parser.add_argument("parameters", type=Path)
    args = vars(parser.parse_args())
    try:
        template, errors = decode(str(Path(__file__).with_name("eu-staging.yaml")))
        require(not errors, "Cannot read the staging template")
        validate_routes(template)
        raw = read(args.pop("parameters"))
        args["stopped_parameters"] = read(args["stopped_parameters"])
        validate_activation(raw, read(args.pop("subscription")), **args)
    except (OSError, UnicodeError, json.JSONDecodeError, RecursionError, KeyError, TypeError):
        parser.error("Cannot read the template, parameters or redacted subscription")
    except ValueError as error:
        parser.error(str(error))
    print("Reviewed parameter changes and 13 alarm routes passed. Delivery unverified. Activation SHA-256",
          hashlib.sha256(raw).hexdigest())


if __name__ == "__main__":
    main()
