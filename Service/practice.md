# OpenAI practice

The public client never contains an OpenAI credential. The server uses its existing OPENAI_API_KEY and the existing regional provider. The personal development build uses its own Keychain setting. Generative practice always requires an explicit Start action. Offline practice and the five guided lessons use no model.

## Private pilot

The unauthenticated route is off by default. To rehearse it in the private EU pilot, apply schema.sql and Deployment/runtime.sql first, then set MAX_DAILY_PRACTICE to a positive integer no greater than MAX_DAILY_REQUESTS. Existing private load balancer and EU project checks still apply. Build the matching app with NEXTBUBBLE_SPONSORED_PRACTICE=YES. Keep sales disabled. Removing the server variable closes the endpoint without an app update.

POST /v1/practice accepts only the five fixed practice operations. Admission consumes one of twelve attempts per random Keychain installation ID over 30 days, up to 120 per source per UTC day and the configured global budgets. Failed provider calls consume attempts. PostgreSQL holds keyed counters with expiry, without message text. The regional provider receives the practice scene, practice history, requested draft and session style hints. Never attach saved chats, practice installation headers or credentials to the model input.

An installation UUID is replaceable. These are pilot cost limits, not verified per-device identity. Keep anonymous access private until device attestation, abuse testing and data disclosures are complete. Verify practice routing through the ingress before enabling the app switch. For signed-in accounts with live replies allowed the regular authenticated endpoint accepts practice at one reply per request when the subsidised pilot is off.
