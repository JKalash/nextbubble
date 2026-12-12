# Private EU staging

This is a deployment template for a small, free pilot. No resources are provisioned by repository tests. Creating the stack incurs costs even with zero tasks. The defaults keep the API stopped until the environment is reviewed.

## Boundaries

- AWS eu-west-1 in Ireland. A private Route 53 alias resolves to an internal HTTPS application load balancer. Only the private VPN ingress security group may connect. Fargate tasks have no public IP. TLS terminates at the load balancer. The isolated hop from that balancer to the task uses HTTP on port 8080. [AWS load balancing for ECS](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/alb.html)
- RDS PostgreSQL 17 uses encrypted storage, private subnets, verified TLS, seven days of backups and deletion protection. This single-instance deployment is for staging only. Use separate production credentials, capacity, redundancy and restore drills before public traffic.
- The service refuses to start in EU staging if a subscription product ID is present. No App Store subscription credentials are supplied. The trial permits 10 reply requests, 2 guidance requests and 40 language previews per account per UTC day. The entire staging service is limited to 100 requests a day by default. These are configurable test values. A limit on requests does not cap the dollar cost of long prompts.
- Only a confirmed European project can be used. The application sends model requests exclusively to `eu.api.openai.com`. Before setting the confirmation flag, verify project residency, model access, data controls, retention and any applicable pricing. The provider defines Europe as the EEA and Switzerland and excludes some system data from its residency commitment. Apple authentication and network metadata need separate review. There is no promise that all data stays in Ireland. [OpenAI data residency](https://developers.openai.com/api/docs/guides/data-residency) and [API data controls](https://developers.openai.com/api/docs/guides/your-data)
- Apple cannot call a VPN-only endpoint directly. On the first authenticated use after 24 hours, the service [revalidates the Apple grant](https://developer.apple.com/documentation/signinwithapple/verifying-a-user). A failed check ends the sessions and requires a new sign-in. This leaves a revocation delay of up to a day for active users. Test notification signatures locally. Verify external deletion delivery through a reviewed relay before public release. An account deletion initiated in the app revokes the Apple token.

## Prerequisites and rollout

1. Select the nonproduction AWS account and a VPC in Ireland with private DNS, VPN access from a test iPhone, two distinct private subnets in different zones, controlled HTTPS egress for ECR, CloudWatch, Secrets Manager, Apple and OpenAI, and an isolated operator host. Use a private hosted zone and a matching certificate trusted by iOS. Check security group membership and zone visibility before creating a change set.
2. Run `cfn-lint -r eu-west-1 -t Deployment/eu-staging.yaml`, then the service and bundle checks in [release readiness](../docs/release-readiness.md). Build the image from the Service directory for linux/amd64. Review its dependency and vulnerability report and publish only to the intended private ECR repository after approval. Supply its immutable SHA-256 digest.
3. Prepare one dedicated JSON secret in Secrets Manager under `nextbubble/staging/`. Pass the ARN as `RuntimeSecret` and keep all values out of the template and source control. Use the Secrets Manager default encryption key. The execution role can fetch only this secret. Restart tasks after any secret rotation. [AWS secret injection](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/secrets-envvar-secrets-manager.html)
4. Review the CloudFormation change set including IAM, networking, costs, snapshots and backups. On an approved initial creation, leave `EnableAfterReview=no` and `EuropeanProjectVerified=false`. The output gives the private database host. Retrieve the RDS-managed administrator password only on the operator host. Using psql with verified TLS, apply `Service/schema.sql`, then `Deployment/runtime.sql` to the dedicated nextbubble database. Set the runtime role's password interactively with `\password nb_runtime`.
5. Populate the secret. Use the table below and [Apple setup](../Service/Apple.md). Never place credentials on the command line. Supply values as strings, with standard base64 on a single line where indicated.
6. Once reviewed, enable both flags. Confirm `GET /ready` succeeds through the VPN and is unreachable outside it. Check the TLS hostname, no public DNS record or ingress, login and deletion, disabled purchases, and the behavior of limits. Use synthetic content only until the privacy and pilot review is complete. A service health check never generates an AI request.
7. For rollback, return to the last verified image digest or set `EnableAfterReview=no`. Verify draining has finished. No automatic down migration runs. Keep deletion protection on until retention, costs and deletion are reviewed. Pausing Fargate does not stop RDS or load balancer charges.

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

## iOS build

Generate with `xcodegen generate --spec hosted.yml`. Use the NextBubble scheme of the resulting NextBubbleHosted project. Set `TRANSLATE_BUNDLE_BASE` to the dedicated app identifier, `NEXTBUBBLE_SERVICE_HOST` to the private DNS hostname without a scheme, and `NEXTBUBBLE_PRIVACY_URL` to a reviewed HTTPS privacy notice. Select the correct team for each target. Confirm the shared Keychain groups, Sign in with Apple capability and Apple provisioning profiles before archiving. Run `python3 scripts/check-release.py /path/to/NextBubble.app` on the actual archive. A passing structural check cannot verify ownership of a host or the Apple capabilities.
