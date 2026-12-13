"""Offline pilot alarm contract. Run using the virtualenv that contains cfn-lint."""
from pathlib import Path
from cfnlint.decode import decode
from preflight import validate_service
from check_activation import validate_routes

root = Path(__file__).resolve().parent
template, errors = decode(str(root / "eu-staging.yaml"))
if errors:
    raise ValueError(errors)
resources = template["Resources"]


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def properties(name):
    return resources[name]["Properties"]


# Only an explicitly activated pilot may notify the existing operator topic.
validate_routes(template)
require(template["Parameters"]["EnableAfterReview"]["Default"] == "no", "pilot must default to off")
require(template["Conditions"]["Enabled"] == {"Fn::Equals": [{"Ref": "EnableAfterReview"}, "yes"]},
        "unexpected activation condition")
require(properties("Service")["DesiredCount"] == {"Fn::If": ["Enabled", 1, 0]}, "unexpected pilot task count")
require(properties("LB")["Scheme"] == "internal" and not properties("DB")["PubliclyAccessible"],
        "pilot infrastructure must stay private")
require(properties("Service")["NetworkConfiguration"]["AwsvpcConfiguration"]["AssignPublicIp"] == "DISABLED",
        "public pilot task")
# Check every path into the three groups. Inspect standalone and embedded rules
# together so a second rule cannot silently widen the pilot.
def ref(key):
    return {"Ref": key}


def ingress():
    for name, resource in resources.items():
        kind = resource["Type"]
        if kind == "AWS::EC2::SecurityGroup":
            for entry in properties(name).get("SecurityGroupIngress", []):
                yield {**entry, "GroupId": ref(name)}
        elif kind == "AWS::EC2::SecurityGroupIngress":
            yield properties(name)


expected_paths = [("TesterGroup", "Edge", 443), ("Edge", "App", 8080),
                  ("App", "Data", 5432), ("OperatorGroup", "Data", 5432)]
paths = list(ingress())
for source, target, port in expected_paths:
    rule = {"SourceSecurityGroupId": ref(source), "GroupId": ref(target),
            "IpProtocol": "tcp", "FromPort": port, "ToPort": port}
    require(rule in paths, "incorrect pilot ingress into " + target)
    paths.remove(rule)
require(not paths, "unexpected pilot ingress")
require(properties("LB")["SecurityGroups"] == [ref("Edge")] and
        properties("Service")["NetworkConfiguration"]["AwsvpcConfiguration"]["SecurityGroups"] == [ref("App")] and
        properties("DB")["VPCSecurityGroups"] == [ref("Data")], "unexpected pilot security group attachment")
require(properties("LB")["Type"] == "application" and properties("LB")["IpAddressType"] == "ipv4"
        and properties("LB")["LoadBalancerAttributes"] == [
            {"Key": "routing.http.xff_header_processing.mode", "Value": "append"},
            {"Key": "routing.http.xff_client_port.enabled", "Value": "false"},
            {"Key": "routing.http.drop_invalid_header_fields.enabled", "Value": "true"},
        ], "sign-in requires one private IPv4 load balancer appending the source address without ports")
require(properties("Listener")["Protocol"] == "HTTPS" and properties("Listener")["Port"] == 443 and
        properties("Listener")["Certificates"] == [{"CertificateArn": ref("Certificate")}], "expected HTTPS")
require(properties("DB")["StorageEncrypted"] is True and properties("DB")["DeletionProtection"] is True
        and properties("DB")["BackupRetentionPeriod"] == 7, "unexpected database protection")
checks = [row["Assert"] for row in template["Rules"]["Environment"]["Assertions"]]
for rule in [
    {"Fn::Equals": [ref("AWS::Region"), "eu-west-1"]},
    {"Fn::Or": [{"Fn::Equals": [ref("DailyPractice"), "0"]},
               {"Fn::Not": [{"Fn::Equals": [ref("PracticeBuilds"), "off"]}]}]},
    {"Fn::Not": [{"Fn::Equals": [ref("TesterGroup"), ref("OperatorGroup")]}]},
    {"Fn::EachMemberEquals": [{"Fn::ValueOfAll": ["AWS::EC2::Subnet::Id", "VpcId"]}, ref("Vpc")]},
    {"Fn::Or": [{"Fn::Equals": [ref("EnableAfterReview"), "no"]},
               {"Fn::Equals": [ref("EuropeanProjectVerified"), "true"]}]}
]:
    require(rule in checks, "missing pilot activation or network rule")
require(template["Parameters"]["EuropeanProjectVerified"]["Default"] == "false", "unverified EU project")
require(str(template["Parameters"]["DailyPractice"]["Default"]) == "0" and
        template["Parameters"]["PracticeBuilds"]["Default"] == "off", "practice must default to off")
validate_service(resources)
container, = properties("Task")["ContainerDefinitions"]
require(properties("Pool").get("TargetGroupAttributes") == [
    {"Key": "load_balancing.algorithm.type", "Value": "least_outstanding_requests"}
], "check request distribution when multiple tasks are healthy")
require(container.get("StopTimeout") == 75, "check shutdown grace period for in-flight requests and refunds")
require(container["Image"] == ref("Image") and container["ReadonlyRootFilesystem"] is True and
        not {"Command", "EntryPoint", "EnvironmentFiles"} & container.keys(), "unexpected pilot container")
environment = {"NB_STAGE": "eu-staging", "NB_LOGIN_INGRESS": "private-alb", "NB_EU_PROJECT_CONFIRMED": ref("EuropeanProjectVerified"),
               "MAX_DAILY_REQUESTS": ref("DailyRequests"), "MAX_DAILY_PRACTICE": ref("DailyPractice"),
               "PRACTICE_BUILDS": ref("PracticeBuilds"), "MAX_IN_FLIGHT": "12", "DB_POOL": "4"}
secret_names = ("DATABASE_URL PG_CA_BASE64 MASTER_KEY OPENAI_API_KEY APPLE_BUNDLE_ID "
                "APPLE_TEAM_ID APPLE_SIGN_IN_KEY_ID APPLE_SIGN_IN_KEY_BASE64").split()
secrets = {key: {"Fn::Sub": "${RuntimeSecret}:" + key + "::"} for key in secret_names}
for field, value, allowed in [("Environment", "Value", environment), ("Secrets", "ValueFrom", secrets)]:
    rows = container[field]
    require(len(rows) == len(allowed) and {row["Name"]: row[value] for row in rows} == allowed,
            "unapproved pilot settings or billing credentials in " + field)
require(not any(r["Type"].startswith(("AWS::SNS::", "AWS::Events::", "AWS::Lambda::", "AWS::Logs::Subscription"))
                for r in resources.values()), "external action or log subscription")

# Only numeric fields already present in the service's aggregate log can become metrics.
namespace = {"Fn::Sub": "NextBubble/Pilot/${AWS::StackName}"}
filters = [r for r in resources.values() if r["Type"] == "AWS::Logs::MetricFilter"]
expected = {
    "ActiveRequests": ("{ $.peak_active >= 0 }", "$.peak_active", None),
    "SettlementFailures": ("{ $.assist_settlement_failed > 0 }", "$.assist_settlement_failed", 0),
    "InterruptedTranslations": ("{ $.translation_interrupted > 0 }", "$.translation_interrupted", 0),
    "RevocationsDeferred": ("{ $.apple_revocation_deferred > 0 }", "$.apple_revocation_deferred", 0),
    "RevocationsExpired": ("{ $.apple_revocation_expired > 0 }", "$.apple_revocation_expired", 0),
    "RevocationQueueErrors": ("{ $.apple_revocation_queue_error > 0 }", "$.apple_revocation_queue_error", 0),
    "SlowResponses": ("{ $.over_5s > 0 }", "$.over_5s", 0),
}
require(len(filters) == len(expected), "unexpected log filter count")
for item in filters:
    f = item["Properties"]
    metric, = f["MetricTransformations"]
    require(item["Condition"] == "Enabled" and f["LogGroupName"] == {"Ref": "Logs"}, "wrong filter scope")
    require("Dimensions" not in metric and "EmitSystemFieldDimensions" not in f, "unexpected log dimensions")
    require(metric["MetricNamespace"] == namespace and metric["Unit"] == "Count", "unexpected custom metric")
    require((f["FilterPattern"], metric["MetricValue"], metric.get("DefaultValue")) == expected.pop(metric["MetricName"]),
            "unexpected aggregate extraction")
source = (root.parent / "Service/http.mjs").read_text()
for field in ("'over_5s'", "peak_active:peak", "count('assist_settlement_failed')",
              "count('translation_interrupted')", "count('sponsored_reserved')", "count('sponsored_limited')",
              "count('sponsored_unverified')"):
    require(field in source, "service aggregate contract changed")

worker = (root.parent / "Service/server.mjs").read_text()
for field in ("apple_revocation_deferred", "apple_revocation_expired", "apple_revocation_queue_error"):
    require(field in worker, "revocation counter missing")
require("count('apple_revocation_deferred')" in source, "first revocation attempt not counted")

lb = {"LoadBalancer": {"Fn::GetAtt": ["LB", "LoadBalancerFullName"]}}
group = {**lb, "TargetGroup": {"Fn::GetAtt": ["Pool", "TargetGroupFullName"]}}
task = {"ClusterName": {"Ref": "Cluster"}, "ServiceName": {"Fn::GetAtt": ["Service", "Name"]}}
db = {"DBInstanceIdentifier": {"Ref": "DB"}}
# Normal and incident samples are pre-aggregated per alarm period. This checks
# the configured boundary, without emulating CloudWatch's late-data handling.
cases = {
    #                             namespace, dimensions, statistic, period, N, M, normal, incident, missing breaches
    "HealthyHostCount": ("AWS/ApplicationELB", group, "Maximum", 60, 3, 3, 1, 0, True),
    "HTTPCode_ELB_5XX_Count": ("AWS/ApplicationELB", lb, "Sum", 300, 1, 1, 0, 1, False),
    "HTTPCode_Target_5XX_Count": ("AWS/ApplicationELB", group, "Sum", 300, 1, 1, 0, 1, False),
    "SettlementFailures": (namespace, {}, "Sum", 300, 1, 1, 0, 1, False),
    "InterruptedTranslations": (namespace, {}, "Sum", 300, 1, 1, 0, 1, False),
    "RevocationsDeferred": (namespace, {}, "Sum", 300, 1, 1, 1, 2, False),
    "RevocationsExpired": (namespace, {}, "Sum", 300, 1, 1, 0, 1, False),
    "RevocationQueueErrors": (namespace, {}, "Sum", 300, 1, 1, 0, 1, False),
    "SlowResponses": (namespace, {}, "Sum", 300, 1, 1, 1, 2, False),
    "ActiveRequests": (namespace, {}, "Maximum", 300, 1, 1, 9, 10, True),
    "CPUUtilization": ("AWS/ECS", task, "Average", 60, 5, 3, 79, 80, False),
    "MemoryUtilization": ("AWS/ECS", task, "Average", 60, 5, 3, 79, 80, False),
    "FreeStorageSpace": ("AWS/RDS", db, "Minimum", 60, 3, 3, 4 * 2**30, 4 * 2**30 - 1, True),
}
for name, resource in resources.items():
    if not resource["Type"].startswith("AWS::CloudWatch::"):
        continue
    alarm = properties(name)
    require(resource["Type"] == "AWS::CloudWatch::Alarm" and resource["Condition"] == "Enabled", name)
    ns, dims, stat, period, n, m, normal, incident, missing = cases.pop(alarm["MetricName"])
    require(alarm["Namespace"] == ns and {d["Name"]: d["Value"] for d in alarm.get("Dimensions", [])} == dims, name)
    require(alarm["Statistic"] == stat and alarm["Period"] == period and alarm["EvaluationPeriods"] == n, name)
    require(alarm.get("DatapointsToAlarm", n) == m, name)
    require(alarm["TreatMissingData"] == ("breaching" if missing else "notBreaching"), name)
    if alarm["ComparisonOperator"] == "LessThanThreshold":
        require(incident < alarm["Threshold"] <= normal, name)
    else:
        require(alarm["ComparisonOperator"] == "GreaterThanOrEqualToThreshold" and normal < alarm["Threshold"] <= incident, name)
require(not cases, "missing alarms")
print("Passed four private ingress paths, free EU configuration, seven aggregate filters and thirteen alarm boundaries")
