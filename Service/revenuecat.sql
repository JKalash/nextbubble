-- Only for a separate, empty RevenueCat sandbox after schema.sql. The private
-- pilot and direct StoreKit builds have no need for these tables or grants.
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
-- No webhook bodies, customer IDs or transaction details.
CREATE TABLE IF NOT EXISTS rc_events (
  digest bytea PRIMARY KEY CHECK (octet_length(digest)=32),
  lease uuid NOT NULL DEFAULT gen_random_uuid(),
  complete boolean NOT NULL DEFAULT false,
  expires_at timestamptz NOT NULL DEFAULT clock_timestamp()+interval '60 seconds'
);
CREATE INDEX IF NOT EXISTS rc_event_expiry ON rc_events(expires_at);

-- Shared across all workers using the dedicated QA key. A row holds the
-- scheduled end of the current burst and any provider-requested pause.
CREATE TABLE IF NOT EXISTS rc_limits (
  domain text PRIMARY KEY CHECK(domain IN ('customer','catalogue')),
  scheduled_until timestamptz NOT NULL DEFAULT '-infinity',
  paused_until timestamptz NOT NULL DEFAULT '-infinity'
);
INSERT INTO rc_limits(domain) VALUES ('customer'), ('catalogue') ON CONFLICT DO NOTHING;

-- Prior sandbox versions could have opened the SDK without recording it.
ALTER TABLE rc_access ADD COLUMN IF NOT EXISTS connected boolean NOT NULL DEFAULT true;
ALTER TABLE rc_access ALTER COLUMN connected SET DEFAULT false;

-- Distinguish an in-progress check on another worker from a completed
-- failure during the same cooldown. A crashed claim expires with that cooldown.
ALTER TABLE rc_access ADD COLUMN IF NOT EXISTS checking boolean NOT NULL DEFAULT false;
-- A short retry deadline on a lapsed auto-renewal is never proof of access.
ALTER TABLE rc_access ADD COLUMN IF NOT EXISTS renewal_retry_until timestamptz;

-- No account, Apple subject, subscription or chat data survives here.
-- Only a project-bound sealed customer ID, a random job ID and retry state.
CREATE TABLE IF NOT EXISTS rc_erasures (
  job uuid PRIMARY KEY,
  sealed bytea NOT NULL CHECK(octet_length(sealed)=64),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  retry_at timestamptz NOT NULL DEFAULT clock_timestamp()+interval '1 minute',
  attempt integer NOT NULL DEFAULT 0 CHECK(attempt>=0),
  state text NOT NULL DEFAULT 'pending' CHECK(state IN ('pending','queued','review'))
);
-- Allow weekly plans alongside monthly and annual on upgraded databases.
ALTER TABLE rc_access DROP CONSTRAINT IF EXISTS rc_access_plan_check;
ALTER TABLE rc_access ADD CONSTRAINT rc_access_plan_check CHECK (plan IN ('weekly','monthly','annual'));

CREATE INDEX IF NOT EXISTS rc_erasure_retry ON rc_erasures(retry_at) WHERE state <> 'review';
