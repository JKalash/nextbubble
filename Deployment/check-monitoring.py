"""Offline pilot alarm contract. Run using the virtualenv that contains cfn-lint."""
from pathlib import Path
from cfnlint.decode import decode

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


# An alarm must never start the service or route a notification.
require(template["Parameters"]["EnableAfterReview"]["Default"] == "no", "pilot must default to off")
require(template["Conditions"]["Enabled"] == {"Fn::Equals": [{"Ref": "EnableAfterReview"}, "yes"]},
        "unexpected activation condition")
require(properties("Service")["DesiredCount"] == {"Fn::If": ["Enabled", 1, 0]}, "unexpected pilot task count")
require(properties("LB")["Scheme"] == "internal" and not properties("DB")["PubliclyAccessible"],
        "pilot infrastructure must stay private")
require(properties("Service")["NetworkConfiguration"]["AwsvpcConfiguration"]["AssignPublicIp"] == "DISABLED",
        "public pilot task")
container = properties("Task")["ContainerDefinitions"][0]
require(all(item["Name"] != "APPLE_PRODUCT_ID" for item in container["Environment"] + container["Secrets"]),
        "sales must remain disabled")
require(not any(r["Type"].startswith(("AWS::SNS::", "AWS::Events::", "AWS::Lambda::", "AWS::Logs::Subscription"))
                for r in resources.values()), "external action or log subscription")

# Only numeric fields already present in the service's aggregate log can become metrics.
namespace = {"Fn::Sub": "NextBubble/Pilot/${AWS::StackName}"}
filters = [r for r in resources.values() if r["Type"] == "AWS::Logs::MetricFilter"]
expected = {
    "ActiveRequests": ("{ $.active >= 0 }", "$.active", None),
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
require("'over_5s'" in source and "...outcomes,active" in source, "service aggregate contract changed")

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
    require(alarm["ActionsEnabled"] is False and not any(k.endswith("Actions") for k in alarm), name)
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
print("Passed private pilot defaults, two aggregate filters and eight alarm boundary checks")
