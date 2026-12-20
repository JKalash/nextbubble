# NextBubble App Store 1.0 — Production Billing & Cutover Runbook

Zero-mistake cutover procedure to move `nextbubble-api` (`nextbubble-api.onrender.com`) from the free TestFlight beta to App Store 1.0 `revenuecat-production` (Weekly €4.99 + Annual €39.99, sponsored live Maya, and App Review sandbox receipt fallback) and build/verify the first App Store 1.0 binary.

Execute the steps **in order**: Neon SQL → RevenueCat setup → `service_binding` check → Render env flip → Live API verification → `ship.py` build & verify.

---

## 1. Neon Production SQL (Single Idempotent Block)

Run the following block **as the Neon database owner** (Neon SQL Editor or `psql` with `ON_ERROR_STOP=1`) **after** [`Service/schema.sql`](../Service/schema.sql) and [`Deployment/runtime.sql`](../Deployment/runtime.sql) have been applied.

It is 100% idempotent and safe to run while the free beta API is still live. It creates/upgrades `rc_access` (with the `weekly`/`monthly`/`annual` `CHECK` constraint), `rc_events`, `rc_limits` (seeded with both required domains), and `rc_erasures`, backfills any existing `accounts` with `connected = false`, and grants every table privilege verified at startup by `Service/revenuecat.mjs` (`bind()`).

```sql
BEGIN;

-- 1. rc_access: maps each account incarnation (profile) to a random RevenueCat customer UUID
CREATE TABLE IF NOT EXISTS rc_access (
  profile uuid PRIMARY KEY REFERENCES accounts(incarnation) ON DELETE CASCADE,
  customer uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
  subscription text UNIQUE,
  plan text CHECK (plan IN ('weekly','monthly','annual')),
  period text CHECK (period IN ('trial','paid','grace')),
  renews boolean,
  expires_at timestamptz,
  checked_at timestamptz,
  attempted_at timestamptz,
  attempt bigint NOT NULL DEFAULT 0,
  applied bigint NOT NULL DEFAULT 0,
  CHECK (applied <= attempt),
  CHECK ((subscription IS NULL AND expires_at IS NULL AND period IS NULL AND plan IS NULL AND renews IS NULL)
    OR (subscription IS NOT NULL AND isfinite(expires_at) AND expires_at IS NOT NULL
      AND plan IS NOT NULL AND period IS NOT NULL AND checked_at IS NOT NULL))
);

-- Upgrade columns idempotently (preserves Service/revenuecat.sql migration semantics)
ALTER TABLE rc_access ADD COLUMN IF NOT EXISTS connected boolean NOT NULL DEFAULT true;
ALTER TABLE rc_access ALTER COLUMN connected SET DEFAULT false;
ALTER TABLE rc_access ADD COLUMN IF NOT EXISTS checking boolean NOT NULL DEFAULT false;
ALTER TABLE rc_access ADD COLUMN IF NOT EXISTS renewal_retry_until timestamptz;

-- Ensure plan CHECK allows weekly alongside monthly and annual on upgraded databases
ALTER TABLE rc_access DROP CONSTRAINT IF EXISTS rc_access_plan_check;
ALTER TABLE rc_access ADD CONSTRAINT rc_access_plan_check CHECK (plan IN ('weekly','monthly','annual'));

-- Backfill existing accounts (no-op on an empty DB; keeps free-beta profiles disconnected)
INSERT INTO rc_access(profile)
SELECT incarnation FROM accounts
ON CONFLICT (profile) DO NOTHING;

-- 2. rc_events: webhook deduplication & lease table (no webhook bodies or customer IDs)
CREATE TABLE IF NOT EXISTS rc_events (
  digest bytea PRIMARY KEY CHECK (octet_length(digest)=32),
  lease uuid NOT NULL DEFAULT gen_random_uuid(),
  complete boolean NOT NULL DEFAULT false,
  expires_at timestamptz NOT NULL DEFAULT clock_timestamp()+interval '60 seconds'
);
CREATE INDEX IF NOT EXISTS rc_event_expiry ON rc_events(expires_at);

-- 3. rc_limits: shared RevenueCat v2 rate-limit schedule (exactly 2 rows required at startup)
CREATE TABLE IF NOT EXISTS rc_limits (
  domain text PRIMARY KEY CHECK(domain IN ('customer','catalogue')),
  scheduled_until timestamptz NOT NULL DEFAULT '-infinity',
  paused_until timestamptz NOT NULL DEFAULT '-infinity'
);
INSERT INTO rc_limits(domain) VALUES ('customer'), ('catalogue') ON CONFLICT DO NOTHING;

-- 4. rc_erasures: sealed customer erasure queue on account deletion / Apple revocation
CREATE TABLE IF NOT EXISTS rc_erasures (
  job uuid PRIMARY KEY,
  sealed bytea NOT NULL CHECK(octet_length(sealed)=64),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  retry_at timestamptz NOT NULL DEFAULT clock_timestamp()+interval '1 minute',
  attempt integer NOT NULL DEFAULT 0 CHECK(attempt>=0),
  state text NOT NULL DEFAULT 'pending' CHECK(state IN ('pending','queued','review'))
);
CREATE INDEX IF NOT EXISTS rc_erasure_retry ON rc_erasures(retry_at) WHERE state <> 'review';

-- 5. Least-privilege runtime grants for nb_runtime (exact set checked in Service/revenuecat.mjs:bind())
GRANT USAGE ON SCHEMA public TO nb_runtime;
REVOKE ALL ON rc_access, rc_events, rc_limits, rc_erasures FROM PUBLIC;
GRANT SELECT, INSERT, UPDATE, DELETE ON rc_access, rc_events, rc_erasures TO nb_runtime;
REVOKE ALL ON rc_limits FROM nb_runtime;
GRANT SELECT, UPDATE ON rc_limits TO nb_runtime;

COMMIT;
```

### Verify Grants & Schema Before Touching Render

Run this read-only check as `nb_runtime` (or inside a transaction with `SET LOCAL ROLE nb_runtime;`). It mirrors the exact assertions in `Service/revenuecat.mjs` (`bind()`):

```sql
BEGIN;
SET LOCAL ROLE nb_runtime;

SELECT NOT EXISTS (
  SELECT FROM unnest(ARRAY['rc_access','rc_events','rc_erasures']) AS x(rel)
  CROSS JOIN unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE']) AS y(priv)
  WHERE NOT has_table_privilege(rel, priv)
) AS rc_crud_ready,
(
  SELECT count(*) = 2 FROM rc_limits WHERE has_table_privilege('rc_limits', 'UPDATE')
) AS rc_limits_ready;

SELECT profile,customer,connected,subscription,plan,period,renews,expires_at,checked_at,attempted_at,attempt,applied,checking,renewal_retry_until FROM rc_access LIMIT 0;
SELECT digest,lease,complete,expires_at FROM rc_events LIMIT 0;
SELECT job,sealed,created_at,retry_at,attempt,state FROM rc_erasures LIMIT 0;

ROLLBACK;
```

Both `rc_crud_ready` and `rc_limits_ready` **must** return `true`, and all three column checks must succeed with 0 errors.

---

## 2. Handle `service_binding` (Prevents `Database binding mismatch`)

At startup, `Service/store.mjs` (`bind()`) computes an HMAC-SHA256 tag over:

```text
[NB_STAGE, APPLE_TEAM_ID, APPLE_BUNDLE_ID, mode, projectID, appID, entitlementID, products]
```

Free beta stored the 3-element binding `["global","43S54AHEMG","com.jkalash.nextbubble"]`. Switching to `NB_BILLING=revenuecat-production` changes that tag, and `nb_runtime` cannot update `service_binding` (it only has `SELECT, INSERT`, and `INSERT` only runs when `accounts` and `pending_revocations` are empty).

Choose **one** path:

### Path A — Fresh Neon Production Database (Recommended)
1. Provision a clean Neon database in Frankfurt.
2. Run [`Service/schema.sql`](../Service/schema.sql), [`Deployment/runtime.sql`](../Deployment/runtime.sql) (and set a freshly generated password for `nb_runtime` via `\password`), then run the **Section 1 SQL block**.
3. Update `DATABASE_URL` in Render during Step 4. Because `accounts`, `pending_revocations`, and `service_binding` are empty, the API automatically writes the production binding tag on first boot.

### Path B — In-Place Cutover of Existing `nextbubble-api` Neon Database
- **If `accounts` and `pending_revocations` are both empty:** run `DELETE FROM service_binding;` as DB owner right before triggering the Render cutover deploy.
- **If `accounts` or `pending_revocations` has rows to preserve:** compute the exact new binding tag locally using the production `MASTER_KEY` and `REVENUECAT_*` values (using `Service/revenuecat.mjs` directly so JSON key insertion order matches runtime byte-for-byte):

```sh
node --input-type=module -e "
  import { createHmac } from 'node:crypto'
  import { decodeSecret } from './Service/config.mjs'
  import { revenueCatConfig } from './Service/revenuecat.mjs'
  const env = process.env
  const rc = revenueCatConfig(env)
  const payload = JSON.stringify([
    env.NB_STAGE, env.APPLE_TEAM_ID, env.APPLE_BUNDLE_ID,
    rc.mode, rc.projectID, rc.appID, rc.entitlementID, rc.products
  ])
  const tag = createHmac('sha256', decodeSecret(env.MASTER_KEY, 'MASTER_KEY'))
    .update('service-binding:v1:').update(payload).digest('hex')
  console.log('UPDATE service_binding SET tag = decode(\'' + tag + '\', \'hex\') WHERE singleton;')
"
```

Run the printed `UPDATE service_binding ...` statement **as DB owner** immediately before saving the Render environment changes in Step 4. (The running free-beta process does not re-read `service_binding`; the incoming `revenuecat-production` deploy will validate against the updated tag and start cleanly.)

---

## 3. RevenueCat Production Dashboard & Webhook Checklist

Before flipping Render env vars, confirm in the **Production** RevenueCat project:

1. **Apple App (`com.jkalash.nextbubble`):**
   - App Store Connect API key + In-App Purchase key uploaded and verified.
   - Note the internal App ID (`app...`) and Project ID (`proj...`).
   - Copy the **Apple Public SDK Key (`appl_...`)** for Step 6 (never use `test_...` or `sk_...` in the iOS binary).
2. **Products, Entitlement & Current Offering:**
   - Import both App Store Connect auto-renewable subscriptions (**Weekly €4.99** and **Annual €39.99**) under the Apple app (not Test Store).
   - Both products must be in the **same Apple Subscription Group**, auto-renewable, **Family Sharing OFF**, **Installments OFF**, standard `1 week` and `1 year` durations (enforced client-side in `Hosted/App/RevenueCatSandbox.swift`).
   - Attach both Apple products to entitlement **`nextbubble_pro`** and record its internal ID (`entl...`).
   - Add them to the **Current Offering** under `$rc_weekly` and `$rc_annual`.
   - Record each internal RevenueCat Product ID (`prod...`) and exact Apple Store Product ID (SKU, case-sensitive).
3. **Secret API v2 Key (`sk_...`):**
   - Create a dedicated Secret v2 key scoped **read-only** to `project_configuration:products:read` and `customer_information:subscriptions:read`.
4. **Webhook:**
   - Generate an independent webhook secret: `openssl rand -hex 32` (64 hex chars, must differ from `REVENUECAT_SECRET_KEY`).
   - URL: `https://nextbubble-api.onrender.com/v1/revenuecat-events`
   - Authorization header: `Bearer <REVENUECAT_WEBHOOK_SECRET>`
   - App filter: NextBubble Apple app (`app...`)
   - Environment: **Production and Sandbox** while `REVENUECAT_ALLOW_SANDBOX_REVIEW=1` is enabled for Apple App Review (optionally switch to Production-only after App Review approval).

---

## 4. Render `nextbubble-api` Environment Variable Table

Apply all additions, updates, and deletions in **one atomic Save & Deploy** on the `nextbubble-api` service in Render.

### A. Production Billing Variables (Add)

| Variable | Value | Enforced Invariant (`Service/config.mjs` & `Service/revenuecat.mjs`) |
| --- | --- | --- |
| `NB_BILLING` | `revenuecat-production` | Exact string. Requires `NB_STAGE=global` and zero direct Apple billing variables. |
| `REVENUECAT_PROJECT_ID` | `proj...` | Must match `/^proj[A-Za-z0-9]{4,80}$/`. |
| `REVENUECAT_APP_ID` | `app...` | Must match `/^app[A-Za-z0-9]{4,80}$/` (Apple App Store app, not Test Store). |
| `REVENUECAT_ENTITLEMENT_ID` | `entl...` | Must match `/^entl[A-Za-z0-9]{4,80}$/` (`nextbubble_pro`). |
| `REVENUECAT_SECRET_KEY` | `sk_...` | Must match `/^sk_[A-Za-z0-9_-]{20,250}$/`. Must **not** equal `REVENUECAT_WEBHOOK_SECRET`. |
| `REVENUECAT_WEBHOOK_SECRET` | 64-char hex (`openssl rand -hex 32`) | Must match `/^[A-Za-z0-9_-]{32,160}$/`. Must **not** equal `REVENUECAT_SECRET_KEY`. |
| `REVENUECAT_WEEKLY_SKU` | Exact Weekly Apple Product ID (e.g. `com.jkalash.nextbubble.pro.weekly`) | Must match `/^[a-zA-Z0-9_.-]{1,100}$/`. Must be paired with `REVENUECAT_WEEKLY_PRODUCT_ID`; unique across plans. |
| `REVENUECAT_WEEKLY_PRODUCT_ID` | `prod...` (Weekly €4.99 RC product ID) | Must match `/^prod[A-Za-z0-9]{4,80}$/`. Must be paired with `REVENUECAT_WEEKLY_SKU`; unique across plans. |
| `REVENUECAT_ANNUAL_SKU` | Exact Annual Apple Product ID (e.g. `com.jkalash.nextbubble.pro.yearly`) | Must match `/^[a-zA-Z0-9_.-]{1,100}$/`. Must be paired with `REVENUECAT_ANNUAL_PRODUCT_ID`; unique across plans. |
| `REVENUECAT_ANNUAL_PRODUCT_ID` | `prod...` (Annual €39.99 RC product ID) | Must match `/^prod[A-Za-z0-9]{4,80}$/`. Must be paired with `REVENUECAT_ANNUAL_SKU`; unique across plans. |
| `REVENUECAT_MONTHLY_SKU` & `REVENUECAT_MONTHLY_PRODUCT_ID` | **OMIT BOTH** (Weekly + Annual launch) | Optional in `revenuecat-production`. **Never set only one of the pair** — setting one without the other crashes startup with `Invalid REVENUECAT_MONTHLY_...`. |
| `REVENUECAT_ALLOW_SANDBOX_REVIEW` | `1` | Enables Sandbox receipt/webhook fallback during Apple App Review (Apple tests production binaries with Sandbox receipts). Delete after App Review approval if you want Production-only receipts. |
| `REVENUECAT_CUSTOMER_RPM` | **OMIT** (defaults to `480`) | Optional integer `1`–`24000` (`/^[1-9][0-9]{0,4}$/`). Leave unset unless RevenueCat confirms a higher quota. |

### B. Paywall Policy, Daily Allowances & Sponsored Practice (Add / Update)

| Variable | Value | Enforced Invariant (`Service/config.mjs`, `Service/server.mjs`, iOS client) |
| --- | --- | --- |
| `NB_PRO_REQUIRED` | **UNSET (DELETE)** for freemium launch — **OR** `1` for Pro-only hard gate | **STARTUP TRAP (`Service/config.mjs:53-57`):** Setting `NB_PRO_REQUIRED=0` (or `""` or `false`) **crashes startup** with `NB_PRO_REQUIRED must be 1 and requires global RevenueCat billing`. Delete the key for freemium; set `1` only for zero-free-tier Pro-only gating. |
| `FREE_TRANSLATIONS` | `10` | Positive safe integer `>= 1` (`Service/config.mjs:11-15`). Overrides default `200` in `Service/free-allowance.json`. |
| `FREE_REPLIES` | Optional (default `60`) | Positive safe integer `>= 1`. Must be `<= PLUS_REPLIES` (default `100`). |
| `FREE_GUIDANCE` | Optional (default `15`) | Positive safe integer `>= 1`. **See `PLUS_GUIDANCE` trap below.** |
| `PLUS_GUIDANCE` | **`30`** (any integer `>= FREE_GUIDANCE`) | **CLIENT PAYWALL TRAP (`Hosted/App/RevenueCatSandbox.swift:222-225`):** Server defaults are `FREE_GUIDANCE=15` vs `PLUS_GUIDANCE=10`. In freemium mode (`NB_PRO_REQUIRED` unset), the iOS app blocks checkout with `Issue.changedOffer` if `paid.guidance < free.guidance`! Always ensure `PLUS_GUIDANCE >= FREE_GUIDANCE`, `PLUS_REPLIES >= FREE_REPLIES`, `PLUS_TRANSLATIONS >= FREE_TRANSLATIONS`, and `plus != free`. |
| `PLUS_REPLIES` / `PLUS_TRANSLATIONS` | Optional (defaults `100` / `300`) | Positive safe integers `>= 1`. |
| `NB_SPONSORED_PRACTICE` | `1` | **STARTUP TRAP (`Service/config.mjs:98-102`):** Must be `'1'` (never `'0'`). Requires `NB_BILLING=revenuecat-production`, `NB_STAGE=global`, `APPLE_BUNDLE_ID=com.jkalash.nextbubble`, `MAX_DAILY_PRACTICE >= 1`, `MAX_DAILY_PRACTICE <= MAX_DAILY_REQUESTS`, and no `APPLE_PRODUCT_ID`. |
| `MAX_DAILY_PRACTICE` | Positive integer `<= MAX_DAILY_REQUESTS` (e.g. `200` or `500`) | Required (`>= 1` and `<= MAX_DAILY_REQUESTS`) whenever `NB_SPONSORED_PRACTICE=1`. |
| `PRACTICE_BUILDS` | `305+` (or `<N>+`) | Required whenever `MAX_DAILY_PRACTICE > 0` (`Service/practice-proof.mjs:48-52`). Must match `/^[1-9]\d{0,8}\+$/` or up to 10 comma-separated build numbers. `305+` keeps existing TestFlight builds and App Store build `<N>` working. |

### C. Existing Core Variables (Keep from `render.yaml`)

| Variable | Value | Startup Invariant |
| --- | --- | --- |
| `NB_STAGE` | `global` | Managed in [`render.yaml`](../render.yaml). Required explicitly for `revenuecat-production` and `NB_SPONSORED_PRACTICE`. |
| `APPLE_BUNDLE_ID` | `com.jkalash.nextbubble` | Managed in [`render.yaml`](../render.yaml). Exact match required by `checkPracticeBudget`. |
| `APPLE_TEAM_ID` | `43S54AHEMG` | Managed in [`render.yaml`](../render.yaml). |
| `MAX_DAILY_REQUESTS` | `2000` (or higher positive int) | Managed in [`render.yaml`](../render.yaml). Must be `>= MAX_DAILY_PRACTICE`. |
| `MAX_IN_FLIGHT` | `6` | Managed in [`render.yaml`](../render.yaml). Positive integer. |
| `DB_POOL` | `4` | Managed in [`render.yaml`](../render.yaml). Positive integer. |
| `DATABASE_URL` | `postgresql://nb_runtime:<url-encoded-pw>@<neon-direct-host>/<db>` | Secret. **No `?query` parameters (no `?sslmode=require`) and no `#fragment`** — `Service/server.mjs:33` rejects query strings and enforces verified TLS automatically. |
| `MASTER_KEY` | Canonical single-line base64 of 32 bytes | Secret. Preserve across deploys (`Service/store.mjs:43`). |
| `OPENAI_API_KEY` | `sk-...` | Secret. |
| `APPLE_SIGN_IN_KEY_ID` | 10-char Key ID | Secret. |
| `APPLE_SIGN_IN_KEY_BASE64` | Single-line base64 `.p8` key | Secret. Do **not** also set `APPLE_SIGN_IN_KEY_FILE`. |

### D. Variables That MUST Be UNSET (Delete Completely in Render)

Leaving any of these set — even to `0` or an empty string `""` — will crash startup:

- `NB_BETA_PRACTICE` — Delete when switching to `NB_SPONSORED_PRACTICE=1` (setting `NB_BETA_PRACTICE=0` or `""` throws `NB_BETA_PRACTICE requires a capped free NextBubble beta or production app`).
- `NB_QA_PRO_REQUIRED` — Delete (throws outside `NB_BILLING=revenuecat-sandbox`).
- `APPLE_PRODUCT_ID` — Delete (even `""` throws `RevenueCat requires global billing without direct Apple billing`).
- Any `APPLE_STORE_*` variable — Delete all (any key starting with `APPLE_STORE_` throws).
- `NB_EU_PROJECT_CONFIRMED` — Delete (throws when `NB_STAGE=global`).
- `NB_LOGIN_INGRESS` — Delete (throws when `NB_STAGE=global`).
- `NB_QA_ERASURE_KEY_FILE` — Delete (`Service/server.mjs:10` refuses startup if present on the web service).
- `NODE_TLS_REJECT_UNAUTHORIZED` — Must never be `0` (`Service/config.mjs:65`).

---

## 5. Verify the Live Production API

Once Render reports the deploy live, run from the clean `main` checkout (replace `<N>` with the planned build number):

```sh
python3 scripts/ship.py check-server HEAD --build <N> --require-maya
curl -fsS "https://nextbubble-api.onrender.com/v1/capabilities?build=<N>"
```

Expected `/v1/capabilities` output:

```json
{"voiceStudy":1,"sponsoredPractice":true,"billing":"revenuecat-production"}
```

Also send a **Test Webhook** from the RevenueCat dashboard and confirm HTTP `200 {"ok":true}` on `POST https://nextbubble-api.onrender.com/v1/revenuecat-events`.

---

## 6. Build, Verify, Upload & Tag the First App Store 1.0 Binary (`ship.py`)

Preconditions:
- Working tree is completely clean (`git status --porcelain` is empty) and `HEAD` is pushed with green CI on `main`.
- Check the next unused build number `<N>` (strictly higher than all local builds/tags and unused in App Store Connect):

```sh
python3 scripts/ship.py plan
```

### 1-Line Build (+ Automatic Verification)

Builds from the clean `HEAD` commit via `revenuecat-production.yml`, locks SwiftPM against `Config/PurchaseQA.resolved`, points to `nextbubble-api.onrender.com`, enables sponsored Maya, exports `build/Release/<N>/Export/NextBubble.ipa` + `build/Release/<N>/release.json`, and immediately runs full offline verification:

```sh
NEXTBUBBLE_RC_PUBLIC_KEY=appl_... python3 scripts/ship.py build release <N> --sponsored-practice
```

### 1-Line Standalone Offline Verify

Re-verifies the exported IPA SHA-256, `release.json`, `ExportOptions.plist` (`method=app-store-connect`, `testFlightInternalTestingOnly=False`), codesign entitlements, RevenueCat SDK linkage, privacy manifests, and both extensions:

```sh
python3 scripts/ship.py verify release <N>
```

### Upload to App Store Connect & Tag After Processing

```sh
# 1. Confirm offline verification + green CI on main
python3 scripts/ship.py check release <N>

# 2. Check export encryption and upload IPA via Fastlane Pilot (does not auto-submit)
python3 scripts/ship.py upload release <N>

# 3. After App Store Connect finishes processing build <N>, push the annotated tag (ios/v1.0-release.<N>)
python3 scripts/ship.py finish release <N> --processed
```

*(Alternatively, `NEXTBUBBLE_RC_PUBLIC_KEY=appl_... python3 scripts/ship.py submit release <N> --sponsored-practice` performs green CI check, build, verify, and upload in one command.)*
