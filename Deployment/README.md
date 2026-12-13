# Private EU staging

This is a deployment template for a small, free pilot. No resources are provisioned by repository tests. Creating the stack incurs costs even with zero tasks. The defaults keep the API stopped until the environment is reviewed.

## Cost before provisioning

**Keep the stack uncreated until the network and budget are approved.** With an existing private network, budget about **$46.56 per month** for one running task and its supporting resources. Creating the stack with the API off still costs about **$34.15 per month**. For a short test, confirm that you can reuse the VPN and outbound gateway first.

The estimate uses the [AWS regional price lists](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/using-the-aws-price-list-bulk-api-fetching-price-list-files-manually.html) for Ireland published 10–11 December 2026. Figures assume 730 hours, on-demand Linux x86 pricing, USD and no discounts or free tier. Refresh prices before provisioning.

| Component | Calculation | API off | API on |
| --- | --- | ---: | ---: |
| [PostgreSQL](https://aws.amazon.com/rds/postgresql/pricing/) | Single-AZ db.t4g.micro at $0.017/hour plus 20 GB gp3 at $0.127/GB-month | $14.95 | $14.95 |
| [Internal application load balancer](https://aws.amazon.com/elasticloadbalancing/pricing/) | $0.0252/hour before capacity charges | $18.40 | $18.40 |
| [Secrets](https://aws.amazon.com/secrets-manager/pricing/) | One database and one runtime secret at $0.40 each | $0.80 | $0.80 |
| [Fargate](https://aws.amazon.com/fargate/pricing/) | One task with 0.25 vCPU at $0.04048/vCPU-hour and 0.5 GB at $0.004445/GB-hour | $0 | $9.01 |
| [CloudWatch](https://aws.amazon.com/cloudwatch/pricing/) | 13 standard alarms at $0.10 and seven custom metrics at $0.30 if active all month | $0 | $3.40 |
| **Monthly subtotal** | | **$34.15** | **$46.56** |

**If the network is new**, one [Client VPN](https://aws.amazon.com/vpn/pricing/) subnet association adds $73/month plus $0.05 per connection-hour. One [public NAT gateway and IPv4 address](https://aws.amazon.com/vpc/pricing/) add $38.69/month at $0.048 and $0.005 per hour, plus $0.048/GB processed. One of each brings the running subtotal to **$158.25/month**. Two of each bring it to **$269.94/month**. These are examples. The template creates neither resource.

Budget separately for model calls, operator access, DNS, registry storage and scanning, load balancer capacity, traffic, logs, excess backups, CPU credits, other usage charges and tax. The 100-request daily limit cannot cap spend. Agree on a test window, an alert recipient and a cleanup owner before launch. Disabling the service leaves the database, load balancer and network bill running. Review deletion protection and retained snapshots before teardown.

## Boundaries

- AWS eu-west-1 in Ireland. A private Route 53 alias resolves to an internal HTTPS application load balancer. Only the private VPN ingress security group may connect. Fargate tasks have no public IP. TLS terminates at the load balancer. The isolated hop from that balancer to the task uses HTTP on port 8080. [AWS load balancing for ECS](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/alb.html)
- RDS PostgreSQL 17 uses encrypted storage, private subnets, verified TLS, seven days of backups and deletion protection. This single-instance deployment is for staging only. Use separate production credentials, capacity, redundancy and restore drills before public traffic.
- The service refuses to start in EU staging if a subscription product ID is present. No App Store subscription credentials are supplied. The trial permits 10 reply requests, 2 guidance requests and 40 language previews per account per UTC day. The entire staging service is limited to 100 requests a day by default. These are configurable test values. A limit on requests does not cap the dollar cost of long prompts.
- The internal load balancer uses [least outstanding requests](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/edit-target-group-attributes.html) when multiple tasks are healthy. The single-task pilot still has no spare capacity during an outage. Verify distribution during a rolling update with mixed short translations and long replies before sizing a public service.
- The pilot accepts 12 concurrent regular requests. A copy with translation and suggestions can use two slots. When regular capacity is full, sign-out, deletion and Apple revocation each have one additional slot per process. None can start inference. Concurrent readiness probes share a database query. The four database connections and external identity service remain shared dependencies.
- Only a confirmed European project can be used. The application sends model requests exclusively to `eu.api.openai.com`. Before setting the confirmation flag, verify project residency, model access, data controls, retention and any applicable pricing. The provider defines Europe as the EEA and Switzerland and excludes some system data from its residency commitment. Apple authentication and network metadata need separate review. There is no promise that all data stays in Ireland. [OpenAI data residency](https://developers.openai.com/api/docs/guides/data-residency) and [API data controls](https://developers.openai.com/api/docs/guides/your-data)
- Apple cannot call a VPN-only endpoint directly. On the first authenticated use after 24 hours, the service [revalidates the Apple grant](https://developer.apple.com/documentation/signinwithapple/verifying-a-user). An explicit refresh grant rejection or a verified different identity ends the sessions and requires a new sign-in. [An inconclusive check](../Service/Apple.md#external-account-changes) blocks live access until verification succeeds and keeps the sessions available for retry. Check our Apple credentials and the signing-key endpoint if HTTP 503s persist. This leaves a revocation delay of up to a day for active users. Test notification signatures locally. Verify external deletion delivery through a reviewed relay before public release. An in-app account deletion commits locally before the Apple token [revocation and retry process](../Service/Apple.md#account-deletion-and-delayed-revocation).

## Sponsored practice

Apply the updated schema and runtime grants before starting a task, even with sponsorship disabled. The initial preflight takes 15 explicit parameters, including `DailyPractice=0` and `PracticeBuilds=off`. The app flag is independent. The [App Attest pilot guide](../Service/practice.md) covers reviewed TestFlight builds, verification, key retention, caps and rollback. Budget for practice within the daily global limit. A failed sponsored generation still uses a reserved attempt.

### Check a sponsored change and keep the rollback ready

First complete the [unsponsored activation review](#alarm-delivery-review-before-activation). Save its approved parameter file and independently recorded activation SHA-256. This same file restores the active pilot with sponsorship off. For a separate sponsorship review, copy it and change only `DailyPractice` and `PracticeBuilds`. Compare the proposal against the approved daily attempts, the exact list of up to ten distinct builds and the build from the [signed app check](#ios-build). Include overlapping builds during a planned update. Keep room in the shared request allowance for signed-in accounts.

```sh
python3 -B Deployment/check_activation.py --account "$PILOT_ACCOUNT" \
  --service-host "$NEXTBUBBLE_SERVICE_HOST" --private-zone "$PILOT_ZONE_ID" \
  --image "$REVIEWED_ECR_IMAGE_WITH_DIGEST" --topic-name "$REVIEWED_TOPIC_NAME" \
  --stopped-parameters "$STOPPED_PARAMETERS_FILE" --stopped-sha256 "$APPROVED_STOPPED_SHA256" \
  --subscription "$REDACTED_SUBSCRIPTION_FILE" --activation-sha256 "$APPROVED_ACTIVATION_SHA256" \
  --sponsored-parameters "$SPONSORED_PARAMETERS_FILE" --daily-practice "$APPROVED_DAILY_PRACTICE" \
  --practice-builds "$APPROVED_PRACTICE_BUILDS" --build "$REVIEWED_BUILD" "$ACTIVATION_PARAMETERS_FILE"
```

Check the proposed digest against the reviewed change set. This offline comparison checks configuration only. Verify a first production App Attest registration and subsequent assertions on the private TestFlight build. Inspect aggregate `sponsored_reserved`, `sponsored_limited` and `sponsored_unverified` counts during the rehearsal. They count committed attempts, rejected budget requests and failed proof or challenge checks respectively. They do not measure dollars or prove how many users completed onboarding.

If an approved build consistently fails verification or spend exceeds the pilot plan, restore the reviewed unsponsored parameters after checking for drift. Keep `DailyPractice=0` and `PracticeBuilds=off`. Confirm that all old tasks have drained, both practice endpoints return 404 on each replacement, and an in-progress exercise can continue offline without charging a signed-in reply. Retain the existing counters and registrations. A full pilot stop also removes alarm coverage and leaves the database running.

## Login limits

The pilot sets `NB_LOGIN_INGRESS=private-alb` only behind the internal IPv4 load balancer. Its security group must belong exclusively to that balancer. The task accepts port 8080 only from that group. The load balancer appends its observed client address without the port to `X-Forwarded-For`. The app uses only the last address and rejects missing or malformed values. Other installations ignore forwarded addresses and use the socket peer. Never enable this mode on a directly reachable listener.

Challenges and sign-in exchanges share 300 calls per source per UTC minute across tasks using the same PostgreSQL writer. Both steps count, so at most 150 complete new sign-ins fit in a minute from one address. Devices on the same VPN or NAT can share the allowance. Verify the source addresses observed through the actual VPN before inviting participants. Notifications, authenticated requests and purchase checks have separate local counters.

Each task first checks a local table of keyed hashes. It holds 20,000 distinct entries per minute, then assigns further arrivals to 1,024 shared counters. Those clients can contend with one another. The service sends a keyed digest to the database. The writer combines it with the current minute to store a rotating tag, the minute and an attempt count. There is no account or message field. The service removes expired rows on startup and during cleanup every ten minutes. Keep bind parameters out of database logs and traces. Review the VPN and load balancer logs separately.

The shared counter is unlogged. A database crash, failover or restore can reset it for the remainder of the minute. A missing counter or a failed write stops login before the service issues or consumes a challenge. The old application version enforces only its own local limit. Drain it before relying on the shared cap. This check runs inside the service. Public deployment still needs traffic controls before requests reach application capacity or the database.

Run `NB_TEST_LOGIN_ROLLOVER=1 bash Service/check.sh` to check a real minute boundary. Run `LOGIN_BENCH=1 bash Service/check.sh` separately to test 10,000 synthetic accounts behind 100 simulated source addresses. The first server issues a challenge, the second exchanges it and the first confirms the resulting session. The test then makes every account due for verification. A simulated outage must block each account request without losing any sessions. On recovery, the other listener must confirm the same profile and allowance using the original token. The Apple response is simulated. The two listeners have independent connection pools in one process.

## Local image check

With a Docker engine that can run Linux x86-64 containers, run these from the repository root.

```sh
docker build --platform linux/amd64 --tag nextbubble-check Service
bash Deployment/check-image.sh nextbubble-check
python3 Deployment/scan_image.py nextbubble-check
```

The build and image pulls require network access. The test containers share an internal network with no published ports. The check runs the packaged entry point as a non-root user on a read-only filesystem with 0.25 CPU and 512 MiB. It generates temporary credentials, applies the schema to a disposable PostgreSQL 17 database and verifies TLS with a restricted database role. It checks refusal to start with a product ID or missing EU confirmation, then checks readiness, a challenge, denial of anonymous use and clean shutdown. No Apple, cloud or AI account is used. On Apple silicon, enable x86-64 emulation before running. Allow extra startup time for emulation.

A second read-only container runs the [session test](check-session.mjs) from standard input. It imports the packaged server with synthetic Apple and model responses. The client uses HTTP over loopback. A generated signing key exercises token verification. The first request uses the old chat format. A duplicate answer leaves the one-reply allowance intact. The next two requests use an edited screenshot. A malformed UTF-8 byte in the first answer must return HTTP 502 and preserve the last reply. The test verifies that the model receives exactly the two approved messages, the `gapBefore` flag and an instruction to keep the fragments separate. One valid reply exhausts the allowance. The next request must stop before contacting the provider. The first translation cuts off after visible text. The test verifies that the allowance returns and a second translation completes. It checks the closed store, deletes the account and verifies that the old session no longer works. A direct database query checks that deletion removed account, session and per-user usage records while all five attempted provider calls still count against the service budget. The final numeric summaries must count the interrupted stream and all three refunded responses. The test code stays outside the distributable image.

The image check uses the private pilot ingress setting. It exercises missing and appended source addresses and refuses startup without permission to queue a deletion. It delays a synthetic Apple response until the client verifies that the account is gone, the old token fails and a fresh sign-in is temporarily unavailable. The test then simulates an outage. After shutdown the isolated database must have exactly one pending job. The test advances its due time and inserts an expired, unreadable record. A new process must deliver only the valid job, remove both records and report exactly one deferral, one completion and one expiry. It verifies the aggregate budget again after recovery.

The [multi-stage runtime](../Service/Dockerfile) keeps the Node build tools and optional billing dependency tree outside the free pilot. The [Node image guide](https://github.com/nodejs/docker-node/blob/main/docs/BestPractices.md#smaller-images-without-npmyarn) describes this split. Rebuild and rescan after changing any base digest or distribution package. Retain the exact tested image since the Alpine repository can change between builds.

The last command needs a trusted Trivy installation (tested with 0.77.0) and a current vulnerability database. Run with the default vulnerability settings and no custom exclusions. Database updates need network access. The image is saved to a temporary directory, scanned locally and discarded. Match the reported local ID with the behavior test above. The scan verifies the layer list, basic OS inventory and all locked non-optional runtime packages. Missing inventory or any high or critical finding blocks this check. Review the warnings and remaining findings, confirm [Alpine support](https://alpinelinux.org/releases/) and review Node binary advisories separately. A clean package report cannot prove runtime security. The temporary PostgreSQL image and RDS engine require separate maintenance.

## Upgrades

Deploy the service with `gapBefore` support (introduced in `f937ade`) to every task before distributing a client that sends the flag. Existing clients can keep sending ordinary speaker and text fields. A newer client can set `gapBefore: true` on a retained message after an omission. Older services reject that field with `invalid_input` before reserving an allowance. For rollback, retain a compatible service while these clients are in use. Run the [iOS contract test](../Tests/ServiceContractTests.swift) with the local service as described in [release readiness](../docs/release-readiness.md#reproduce).

Apply `Service/schema.sql`, then `Deployment/runtime.sql` as owner before deploying the shared login counter. Startup checks that `login_windows` is unlogged and that the runtime role can read, insert, update and delete. Exclude temporary data from logical backups with `--exclude-table-data=public.login_windows --exclude-table-data=public.practice_challenges --exclude-table-data=public.pilot_access`. Keep the schema. Restore drills remove these transient rows before reopening access.

Apply `Service/schema.sql` as database owner before switching to a new image. Reapplying it preserves data. This version adds `accounts.subscription_attempt` and `accounts.subscription_applied`. Both default to zero and preserve existing grants. The free pilot keeps sales off. For a separate subscription environment, drain old workers before changing versions so no verifier can bypass the new ordering checks. See [purchase verification](../Service/Apple.md#overlapping-verification).

For account deletion, apply [runtime grants](runtime.sql) again after the schema update so the service can read and write `pending_revocations`. Drain old workers before enabling the new deletion flow. Earlier workers do not check for pending revocations at sign-in. Do not roll back to those workers with unresolved queue entries. Verify deferred revocations, retries, expiry and account recreation in staging with synthetic identities before inviting users.

The service also requires `usage.pending` for request accounting and `sessions.issued_at` for delayed Apple revocations. Existing usage records keep their prior charge status. A new request reserves one allowance unit while the provider runs. Failed requests and cancellations before output release that unit. An interrupted worker can leave a reservation for up to two minutes. Duplicate detection and the service-wide budget remain in force even on refund. Sessions created before the migration retain an unknown issue time. A delayed revocation retires those sessions and older grants while preserving a later sign-in. Startup checks the required columns using the runtime role before opening the HTTP listener.

## Prerequisites and rollout

1. Select the nonproduction AWS account and a VPC in Ireland with private DNS, VPN access from a test iPhone, two distinct private subnets in different zones, controlled HTTPS egress for ECR, CloudWatch, Secrets Manager, Apple and OpenAI, and an isolated operator host. Use a private hosted zone and a matching certificate trusted by iOS. The template uses [CloudFormation rule functions](https://docs.aws.amazon.com/AWSCloudFormation/latest/TemplateReference/intrinsic-function-reference-rules.html) to require both subnets in the chosen VPC, distinct subnet IDs and different tester and operator groups. Independently confirm the two availability zones, private routes, group membership and zone visibility before creating a change set.
2. Run `cfn-lint -r eu-west-1 -t Deployment/eu-staging.yaml` and `python3 -B Deployment/check-monitoring.py` in the same environment. The second check verifies that the pilot service runs the reviewed task with sales disabled. Then run the service and bundle checks in [release readiness](../docs/release-readiness.md). Build the image from the Service directory for linux/amd64. Review its dependency and vulnerability report and publish only to the intended private ECR repository after approval. Supply its immutable SHA-256 digest.
3. Prepare one dedicated JSON secret in Secrets Manager under `nextbubble/staging/`. Pass the ARN as `RuntimeSecret` and keep all values out of the template and source control. Use the Secrets Manager default encryption key. The execution role can fetch only this secret. Restart tasks after any secret rotation. [AWS secret injection](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/secrets-envvar-secrets-manager.html)
4. Run `python3 Deployment/preflight.py --help` and check the initial parameter file against independently reviewed account, zone, service and digest values. The check is offline and requires both activation flags off. Keep the file outside the repository. Record its SHA-256 from preflight in the independent approval record. Review the CloudFormation change set including IAM, networking, costs, snapshots and backups. On an approved initial creation, leave `EnableAfterReview=no` and `EuropeanProjectVerified=false`. The output gives the private database host. Retrieve the RDS-managed administrator password only on the operator host. Using psql with verified TLS, apply `Service/schema.sql`, then `Deployment/runtime.sql` to the dedicated nextbubble database. Set the runtime role's password interactively with `\password nb_runtime`.
5. Populate the secret. Use the table below and [Apple setup](../Service/Apple.md). Never place credentials on the command line. Supply values as strings, with standard base64 on a single line where indicated.
6. Complete the [alarm delivery review](#alarm-delivery-review-before-activation) before enabling either flag. After approval and activation, confirm `GET /ready` succeeds through the VPN and is unreachable outside it. Check the TLS hostname, no public DNS record or ingress, login and deletion, disabled purchases, and the behavior of limits. Use synthetic content only until the privacy and pilot review is complete. A service health check never generates an AI request.
7. The task allows 75 seconds after a stop signal. The API stops accepting new connections and waits for active handlers, including the final database writes for disconnected clients. In a private rehearsal, stop a task during a delayed reply and a cancelled translation. Verify both usage records settle before the process exits, no new requests reach the retiring task and the replacement passes readiness. A forced stop can still leave pending reservations for up to two minutes.
8. For rollback, return to the last verified image digest or set `EnableAfterReview=no`. Verify draining has finished. No automatic down migration runs. Keep deletion protection on until retention, costs and deletion are reviewed. Pausing Fargate does not stop RDS or load balancer charges.

| Secret field | Source |
| --- | --- |
| DATABASE_URL | Percent-encoded runtime connection URI for nb_runtime on the private RDS hostname and database nextbubble, without query parameters |
| PG_CA_BASE64 | Base64 of the PEM [Ireland RDS CA bundle](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/UsingWithRDS.SSL.html) |
| MASTER_KEY | Base64 of 32 random bytes, dedicated to this database. Back up securely and migrate before rotation |
| OPENAI_API_KEY | Restricted key from the verified European project |
| APPLE_BUNDLE_ID | Dedicated staging app identifier with Sign in with Apple enabled |
| APPLE_TEAM_ID | Apple developer team |
| APPLE_SIGN_IN_KEY_ID | Staging Sign in with Apple key identifier |
| APPLE_SIGN_IN_KEY_BASE64 | Base64 of the dedicated Sign in with Apple .p8 file |

## First startup and subsequent restarts

Before first startup, independently verify the intended empty database, master key, environment, Apple team and bundle identifier. On first startup the service stores a single keyed tag of that configuration. Only one tag can win concurrent startup. The runtime role can read and insert the tag but cannot change or remove it. A later mismatch or an unbound database containing accounts stops startup before cleanup or traffic. Ordinary database password rotation and Apple signing key replacement leave this tag unchanged.

If startup fails, check the database endpoint, schema, runtime permissions and approved secret version with the service stopped. Restore the verified configuration. Never clear the tag to force startup. An intentional move to another team, identifier, environment or master key, or adoption of a database containing older unbound accounts, requires a separately reviewed migration. The tag tests consistency only. A stale snapshot with its original tag still passes. Follow the [recovery procedure](recovery.md) before considering any restore.

## Watching a pilot session

Run these checks locally in a Python environment with `cfn-lint==1.63.0`. They validate the template, four allowed ingress paths, HTTPS listener, database protections, approved environment and secret names, activation guard, numeric filter fields, dimensions and alarm boundaries without an AWS account. They cannot verify deployment, live metric delivery or recovery.

```sh
cfn-lint -r eu-west-1 -t Deployment/eu-staging.yaml
python3 Deployment/check-monitoring.py
```

### Alarm delivery review before activation

**Leave the pilot stopped until activation and the private recipient list have separate approval.** The original 15-parameter preflight still omits `AlarmTopicName`. Its default is `off`. A stopped pilot has no alarm or notification resources. The template creates no SNS topic or subscription in either state.

For an approved first activation, prepare a separate 16-parameter file outside the checkout. Include every original parameter, set `EnableAfterReview=yes` and `EuropeanProjectVerified=true`, and add `AlarmTopicName` with the reviewed **name** of an existing standard SNS topic in the pilot account in Ireland. Keep practice and sales off. Run the template checks above and compare the planned change set with the stopped configuration. Only the two switches and the topic name should change.

CloudFormation rejects activation with the topic name unset. All thirteen conditional [CloudWatch alarms](https://docs.aws.amazon.com/AWSCloudFormation/latest/TemplateReference/aws-resource-cloudwatch-alarm.html) route their ALARM transition to that one topic. The service never sends test alerts itself. Budget for alarm, custom metric and delivery costs. Review the existing topic policy, any encryption key permissions, every recipient and account-level [EventBridge forwarding](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/cloudwatch-and-eventbridge.html). The private recipient must reach the designated operator and CloudWatch must be allowed to publish.

Use a fresh, redacted [SNS subscription attributes](https://docs.aws.amazon.com/sns/latest/api/API_GetSubscriptionAttributes.html) snapshot from the authorized operator. Save only the five fields below as a flat JSON object, outside source control. Preserve the strings exactly, and use JSON `null` for an absent filter. Never include an endpoint, address, token or credentials. The example uses fictional values.

```json
{
  "Owner": "012345678901",
  "TopicArn": "arn:aws:sns:eu-west-1:012345678901:pilot-alerts",
  "SubscriptionArn": "arn:aws:sns:eu-west-1:012345678901:pilot-alerts:12345678-0000-0000-0000-abcdef123456",
  "PendingConfirmation": "false",
  "FilterPolicy": null
}
```

Use the exact original stopped file and the SHA-256 recorded at its approval. Retrieve that digest from the approval record independently of the files being checked. The offline check verifies the stopped file byte for byte, rechecks its parameters and compares the two sets by key. The activation file may reorder fields. If any other value must change, review a new stopped configuration first. Run in the same lint environment.

```sh
python3 -B Deployment/check_activation.py --account "$PILOT_ACCOUNT" \
  --service-host "$NEXTBUBBLE_SERVICE_HOST" --private-zone "$PILOT_ZONE_ID" \
  --image "$REVIEWED_ECR_IMAGE_WITH_DIGEST" --topic-name "$REVIEWED_TOPIC_NAME" \
  --stopped-parameters "$STOPPED_PARAMETERS_FILE" --stopped-sha256 "$APPROVED_STOPPED_SHA256" \
  --subscription "$REDACTED_SUBSCRIPTION_FILE" "$ACTIVATION_PARAMETERS_FILE"
```

Compare the printed activation SHA-256 with the exact activation file before change-set review. Both the monitoring and activation checks trace the template from the private hostname to the listener, target group and reviewed image. They require a database-backed `/ready` probe on the serving port and task logs in the group that feeds the alarms. This offline check cannot authenticate the approval record, detect drift in AWS, authenticate the subscription snapshot or verify live delivery. After separate approval and before admitting testers, verify all thirteen deployed alarm actions and run an authorized synthetic alarm drill. Confirm receipt with the operator and record the time and escalation owner. If delivery fails, stop the pilot and verify recovery before resuming.

| Signal | Starting threshold | First check |
| --- | --- | --- |
| ReadinessAlarm | No healthy target in three one-minute periods | Test `/ready` over the VPN. Inspect [load balancer target health](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-cloudwatch-metrics.html), ECS events and the database connection. |
| EdgeErrorsAlarm or ServiceErrorsAlarm | One 5xx in five minutes | Check the load balancer for connectivity or timeout problems. For a service error, check aggregate HTTP status counts, concurrency, database and provider health. |
| SlowResponsesAlarm | Two or more completed assist responses taking at least five seconds in five minutes | Check upstream latency and resource use. This includes server-side stream completion and error responses. It excludes abandoned connections, device latency and copy-to-reply time. |
| SettlementFailuresAlarm | One unresolved allowance write in five minutes | Check database availability, grants and task shutdowns. Compare `assist_settlement_retried` (retry returned normally) with `assist_settlement_failed` (outcome uncertain). An acknowledgment may have been lost. Do not replay a model request or change a quota by hand. Unresolved holds expire after two minutes. |
| InterruptedTranslationsAlarm | One translation interrupted after visible output in five minutes | Inspect upstream availability, timeouts and stream completion using fictional text. A response can start with HTTP 200 and never deliver the final marker. Known client closes stay out of this count. |
| RevocationsDeferredAlarm | Two or more deferrals in five minutes | Check Apple service availability and signing credentials. Repeated attempts for the same deletion can trigger the alarm. Compare successful retries in `apple_revocation_completed`. |
| RevocationsExpiredAlarm | Any expiry in five minutes | A token reached cleanup without Apple confirmation. Review the outage and follow the [retention procedure](../Service/Apple.md#account-deletion-and-delayed-revocation). Do not recover tokens from backups. |
| RevocationQueueErrorsAlarm | One failed sweep in five minutes | Check database availability, migration status and runtime grants. Confirm that a synthetic queued revocation is processed before resuming the pilot. |
| InFlightAlarm | Peak of at least 10 concurrent requests in five minutes | Check pressure against the 12 regular slots. Peaks include additional account closure requests and exclude probes. Check aggregate `capacity_rejected` counts and HTTP 503s. |
| TaskCPUAlarm or TaskMemoryAlarm | At least 80% in three of five one-minute averages | Inspect [service utilization](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/available-metrics.html) and task restarts. Pause new testers while investigating. |
| DBStorageAlarm | Less than 4 GiB free in three one-minute periods | Review [RDS free storage](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-metrics.html), cleanup and growth. Review a capacity change before resuming. |

The seven filters read `peak_active`, `over_5s`, `assist_settlement_failed`, `translation_interrupted`, `apple_revocation_deferred`, `apple_revocation_expired` and `apple_revocation_queue_error` from numeric summaries. Each peak includes work in progress when the interval began. A graceful stop writes one final summary after request handlers finish. A crash can lose the last interval. Verify the service image and exercise the failure counters in isolation with fictional traffic before admitting testers. There are no per-person or per-request dimensions. The stack name is part of the metric namespace, so keep it free of personal information. Restrict access to logs and metrics, especially with very few testers. The log group's seven-day retention is separate from [CloudWatch metric retention](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/cloudwatch_concepts.html), which can reach 15 months for rolled-up data.

Missing samples count as breaches for readiness, active requests and free storage. Investigate telemetry gaps as well as outages. Other alarms tolerate missing samples, so a quiet panel alone cannot establish health. [Log metric filters](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/MonitoringLogData.html) require incoming events. Check for fresh samples after startup and allow for reporting delays. Confirm a synthetic request completes and the aggregate counters advance before admitting testers. For an unresolved incident, stop the pilot using the rollback procedure above and verify recovery on synthetic data before resuming. Disabling the pilot removes these alarms and filters. Check the remaining database and load balancer manually while paused.

These pilot thresholds need calibration. A public release still needs a reviewed incident route, end-to-end availability checks, measured latency percentiles and a live failure and recovery drill.

## iOS build

Generate with `xcodegen generate --spec hosted.yml`. Use the NextBubble scheme of the resulting NextBubbleHosted project. Set `TRANSLATE_BUNDLE_BASE` to the dedicated app identifier, `NEXTBUBBLE_SERVICE_HOST` to the private DNS hostname without a scheme, and `NEXTBUBBLE_PRIVACY_URL` to a reviewed HTTPS privacy notice. Set `NEXTBUBBLE_DAILY_ALLOWANCE` to the exact output of `python3 scripts/check-release.py --print-allowance`. The app and service share [the reviewed free limits](../Service/free-allowance.json). Keep the service image and iOS settings on the same limits. The private template disallows individual environment overrides. An overall budget or service outage can still stop requests earlier.

Build from a clean checkout of the reviewed commit. Set `NEXTBUBBLE_SOURCE_REVISION` to the full lowercase Git SHA and `CURRENT_PROJECT_VERSION` to the reviewed numeric TestFlight build on all three targets. Select the correct team for each target. Confirm the shared Keychain groups, Sign in with Apple capability and Apple provisioning profiles before archiving. Keep `NEXTBUBBLE_SALES` undefined. The pilot excludes StoreKit purchases, subscription lookups and recovery even if a server mistakenly supplies a product. Staging also refuses any StoreKit environment settings and ignores historical paid grants.

Run the following on the signed distribution export. Set `APPLE_TEAM_ID` and `APPLE_BUNDLE_ID` to the values used by the private service. Supply the intended `NEXTBUBBLE_SERVICE_HOST` and `NEXTBUBBLE_PRIVACY_URL` independently of the export. Inspect the final export again after any re-signing, following [Apple’s distribution entitlement guidance](https://developer.apple.com/library/archive/qa/qa1798/_index.html).

```sh
# Use the release record, independent of the exported Info.plist.
python3 scripts/check-release.py --team "$APPLE_TEAM_ID" --bundle-id "$APPLE_BUNDLE_ID" \
  --service-host "$NEXTBUBBLE_SERVICE_HOST" --privacy-url "$NEXTBUBBLE_PRIVACY_URL" \
  --revision "$REVIEWED_GIT_SHA" --build "$REVIEWED_BUILD" \
  /path/to/NextBubble.app
```

The command above expects sponsored practice off. Only for a separately approved sponsored export, add `--sponsored-practice` and check the same build against the server’s approved list. Either mismatch blocks the archive. A match verifies signed metadata, not that the binary was built from unmodified source.

This checks local signatures, signing team, shared Keychain access, app identifiers, Apple login entitlement, extension points and endpoint consistency. It cannot verify certificate ownership, account configuration, actual networking or sign-in. The `--fixture` mode skips signing and endpoint approval for simulated builds only.

## Recovery

Rehearse on synthetic data with `bash Deployment/rehearse-recovery.sh`. A stale backup can revive deleted accounts, login grants and spent challenges. Keep restored instances quarantined. The [staging recovery runbook](recovery.md) uses a clean candidate, reconciled aggregate totals and fresh sign-ins. It is suitable only for a disposable pilot.
