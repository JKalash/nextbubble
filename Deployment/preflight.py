r"""Check the first, stopped eu-staging.yaml change set without AWS access.

From the repo root, use independently reviewed, non-secret values. Keep your
file outside the checkout. Use the same hostname as scripts/check-release.py.

  python3 Deployment/preflight.py --region eu-west-1 --account "$PILOT_ACCOUNT" \
    --service-host "$NEXTBUBBLE_SERVICE_HOST" --private-zone "$PILOT_ZONE_ID" \
    --image "$REVIEWED_ECR_IMAGE_WITH_DIGEST" "$PARAMETERS_FILE"

The file is the AWS CLI --parameters JSON list. Include all 15 parameters
once as strings, including {"ParameterKey":"EnableAfterReview","ParameterValue":"no"},
EuropeanProjectVerified set to "false" and DailyRequests (usually "100").
Omit AlarmTopicName in this stopped rehearsal. Keep DailyPractice at "0" and PracticeBuilds at "off" in this first change set.
RuntimeSecret takes the full staging secret ARN only. Never supply its contents.
See https://docs.aws.amazon.com/cli/latest/reference/cloudformation/create-change-set.html

Compare the printed file checksum again before a separate change-set review.
This checks syntax and consistency only. Verify the actual AWS identity,
ownership, private zone visibility, certificate coverage, VPC routing, subnet
availability zones, group membership and image provenance independently.
No login, DNS lookup, resource change, activation or approval occurs here.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re


KEYS = set("Vpc PrivateA PrivateB TesterGroup OperatorGroup Certificate Host PrivateZone Image "
           "RuntimeSecret EnableAfterReview EuropeanProjectVerified DailyRequests DailyPractice PracticeBuilds".split())


def require(valid, reason):
    if not valid:
        raise ValueError(reason)


def validate_service(resources):
    """Check the parsed template before trusting the pilot task’s environment."""
    expected = {"Cluster": "AWS::ECS::Cluster", "Service": "AWS::ECS::Service", "Task": "AWS::ECS::TaskDefinition"}
    actual = {name: row["Type"] for name, row in resources.items() if row["Type"] in expected.values()}
    require(actual == expected, "Expected only the reviewed ECS cluster, service and task definition")
    service = resources["Service"]["Properties"]
    require(service.get("Cluster") == {"Ref": "Cluster"} and service.get("TaskDefinition") == {"Ref": "Task"},
            "The pilot service must run the reviewed task in its own cluster")


def validate_service_path(resources):
    """The reviewed hostname, traffic, readiness probes and alarms must cover the same task."""
    validate_service(resources)
    alias = resources["Alias"]["Properties"]
    require(alias.get("Name") == {"Ref": "Host"} and alias.get("HostedZoneId") == {"Ref": "PrivateZone"}
            and alias.get("Type") == "A" and alias.get("AliasTarget") == {
                "DNSName": {"Fn::GetAtt": ["LB", "DNSName"]},
                "HostedZoneId": {"Fn::GetAtt": ["LB", "CanonicalHostedZoneID"]}},
            "The reviewed private hostname must point to the pilot load balancer")
    listener = resources["Listener"]["Properties"]
    require(listener.get("LoadBalancerArn") == {"Ref": "LB"} and listener.get("DefaultActions") == [
        {"Type": "forward", "TargetGroupArn": {"Ref": "Pool"}}
    ] and not any(r["Type"] == "AWS::ElasticLoadBalancingV2::ListenerRule" for r in resources.values()),
            "Route all pilot traffic to the monitored target group")
    pool = resources["Pool"]["Properties"]
    # /health also returns 200 during a database outage. Only /ready checks the writer.
    require(pool.get("Port") == 8080 and pool.get("Protocol") == "HTTP" and pool.get("TargetType") == "ip"
            and pool.get("HealthCheckPath") == "/ready" and pool.get("HealthCheckEnabled", True) is True
            and pool.get("HealthCheckProtocol", "HTTP") == "HTTP"
            and pool.get("HealthCheckPort", "traffic-port") == "traffic-port"
            and pool.get("Matcher", {"HttpCode": "200"}) == {"HttpCode": "200"},
            "Probe /ready on the serving port and require HTTP 200")
    require(resources["Service"]["Properties"].get("LoadBalancers") == [
        {"ContainerName": "nextbubble", "ContainerPort": 8080, "TargetGroupArn": {"Ref": "Pool"}}
    ], "Connect the monitored target group to the pilot service")
    containers = resources["Task"]["Properties"]["ContainerDefinitions"]
    require(len(containers) == 1 and containers[0].get("Name") == "nextbubble"
            and containers[0].get("Image") == {"Ref": "Image"}
            and containers[0].get("PortMappings") == [{"ContainerPort": 8080}],
            "Serve the reviewed image on the pilot port")
    logs = containers[0].get("LogConfiguration", {})
    options = logs.get("Options", {})
    require(logs.get("LogDriver") == "awslogs" and options.get("awslogs-group") == {"Ref": "Logs"}
            and options.get("awslogs-region") == {"Ref": "AWS::Region"},
            "Send task summaries to the monitored log group in the pilot region")


def unique(pairs):
    require(len(dict(pairs)) == len(pairs), "Duplicate JSON field")
    return dict(pairs)


def parse_parameters(raw, keys):
    entries = json.loads(raw.decode("utf-8"), object_pairs_hook=unique)
    require(isinstance(entries, list), "Expected a JSON parameter list")
    values = {}
    for entry in entries:
        require(isinstance(entry, dict) and set(entry) == {"ParameterKey", "ParameterValue"},
                "Use explicit ParameterKey and ParameterValue entries only")
        key, value = entry["ParameterKey"], entry["ParameterValue"]
        require(isinstance(key, str) and key in keys and key not in values, "Unknown or duplicate parameter")
        require(isinstance(value, str) and 0 < len(value) <= 512, f"Expected a short string for {key}")
        values[key] = value
    require(values.keys() == keys, "Missing " + ", ".join(sorted(keys - values.keys())))
    return values


def validate(raw, **reviewed):
    values = parse_parameters(raw, KEYS)
    require(values["EnableAfterReview"] == "no" and values["EuropeanProjectVerified"] == "false",
            "Initial change set must keep both activation flags off")
    validate_pilot(values, **reviewed)
    return values


def validate_pilot(values, *, region, account, service_host, private_zone, image):
    require(region == "eu-west-1", "Expected the Ireland pilot region")
    require(re.fullmatch("[0-9]{12}", account), "Expected a twelve-digit pilot account ID")
    require(re.fullmatch("[1-9][0-9]{0,2}|1000", values["DailyRequests"]), "DailyRequests must be 1 through 1000")

    require(values["DailyPractice"] == "0" and values["PracticeBuilds"] == "off",
            "Keep practice off until a separate review")
    labels = service_host.split(".")
    blocked = ("invalid", "test", "example", "local", "localhost", "example.com", "example.net", "example.org")
    require(values["Host"] == service_host and len(service_host) <= 253 and len(labels) >= 2
            and re.fullmatch("[a-z]{2,63}", labels[-1])
            and all(re.fullmatch("[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", label) for label in labels)
            and not any(service_host == d or service_host.endswith("." + d) for d in blocked),
            "Host must match the reviewed lowercase pilot hostname")
    require(values["PrivateZone"] == private_zone and re.fullmatch("Z[A-Z0-9]{1,31}", private_zone),
            "Expected the reviewed private hosted zone ID")
    for key, prefix in (("Vpc", "vpc"), ("PrivateA", "subnet"), ("PrivateB", "subnet"),
                        ("TesterGroup", "sg"), ("OperatorGroup", "sg")):
        require(re.fullmatch(prefix + "-(?:[a-f0-9]{8}|[a-f0-9]{17})", values[key]), f"Invalid ID for {key}")
    require(values["PrivateA"] != values["PrivateB"], "Use distinct private subnets")
    require(values["TesterGroup"] != values["OperatorGroup"], "Separate tester and operator groups")

    cert = f"arn:aws:acm:{region}:{account}:certificate/"
    require(re.fullmatch(cert + "[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}", values["Certificate"]),
            "Expected a pilot account ACM certificate ARN in Ireland")
    secret = f"arn:aws:secretsmanager:{region}:{account}:secret:nextbubble/staging/"
    require(re.fullmatch(secret + "[a-zA-Z0-9_-]+-[a-zA-Z0-9]{6}", values["RuntimeSecret"]),
            "Expected a full pilot account staging secret ARN in Ireland")
    registry = f"{account}.dkr.ecr.{region}.amazonaws.com/"
    path, _, digest = image.partition("@")
    repository = path.removeprefix(registry)
    require(values["Image"] == image and path.startswith(registry) and 2 <= len(repository) <= 256
            and all(re.fullmatch(r"[a-z0-9]+(?:(?:[._]|__|-+)[a-z0-9]+)*", part) for part in repository.split("/"))
            and re.fullmatch("sha256:[0-9a-f]{64}", digest),
            "Expected the reviewed digest-pinned pilot ECR image in Ireland")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    for name in ("region", "account", "service-host", "private-zone", "image"):
        parser.add_argument("--" + name, required=True)
    parser.add_argument("parameters", type=Path)
    args = vars(parser.parse_args())
    try:
        with args.pop("parameters").open("rb") as source:
            raw = source.read(65537)
        require(len(raw) <= 65536, "Parameter file exceeds 64 KiB")
        validate(raw, **args)
    except (OSError, UnicodeError, json.JSONDecodeError, RecursionError):
        parser.error("Cannot read the UTF-8 parameter list")
    except ValueError as error:
        parser.error(str(error))
    print("Offline pilot inputs passed with activation disabled. Parameter file SHA-256", hashlib.sha256(raw).hexdigest())


if __name__ == "__main__":
    main()
