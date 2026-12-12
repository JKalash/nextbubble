-- Apply once per database before starting the API. No chat, examples or response columns.
-- Single persistent binding. No identities, grants, or credentials.
CREATE TABLE IF NOT EXISTS service_binding (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
  tag bytea NOT NULL CHECK (octet_length(tag) = 32)
);
CREATE TABLE IF NOT EXISTS accounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  subject bytea NOT NULL UNIQUE,
  encrypted_refresh bytea NOT NULL,
  original_id text UNIQUE,
  paid_until timestamptz,
  checked_at timestamptz
);
CREATE TABLE IF NOT EXISTS challenges (
  digest bytea PRIMARY KEY,
  expires timestamptz NOT NULL DEFAULT now() + interval '5 minutes'
);
CREATE TABLE IF NOT EXISTS sessions (
  digest bytea PRIMARY KEY,
  account uuid NOT NULL REFERENCES accounts ON DELETE CASCADE,
  expires timestamptz NOT NULL DEFAULT now() + interval '30 days'
);
CREATE INDEX IF NOT EXISTS session_account ON sessions(account);
CREATE INDEX IF NOT EXISTS challenge_expiry ON challenges(expires);
CREATE TABLE IF NOT EXISTS usage (
  account uuid NOT NULL REFERENCES accounts ON DELETE CASCADE,
  request uuid NOT NULL,
  kind text NOT NULL CHECK (kind IN ('reply','guidance','translation')),
  started timestamptz NOT NULL DEFAULT now(),
  billable boolean NOT NULL DEFAULT true,
  PRIMARY KEY (account, request)
);
CREATE INDEX IF NOT EXISTS account_usage ON usage(account,started);
CREATE INDEX IF NOT EXISTS usage_expiry ON usage(started);
CREATE TABLE IF NOT EXISTS daily_budget (
  day date PRIMARY KEY,
  requests integer NOT NULL
);

ALTER TABLE accounts ADD COLUMN IF NOT EXISTS authorized_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS verified_at timestamptz NOT NULL DEFAULT now();

-- Distinguish later sign-ins after deletion from the former account sharing
-- the same stable Apple appAccountToken.
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS incarnation uuid NOT NULL DEFAULT gen_random_uuid();

-- Order overlapping StoreKit checks across replicas without holding a lock
-- while waiting on Apple. Failed attempts never advance the applied counter.
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS subscription_attempt bigint NOT NULL DEFAULT 0;
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS subscription_applied bigint NOT NULL DEFAULT 0;

-- Prior session issue times are unknown. Only new sessions get an issue time.
-- Re-running the schema must not make a legacy token look newly authorized.
ALTER TABLE sessions ADD COLUMN IF NOT EXISTS issued_at timestamptz;
ALTER TABLE sessions ALTER COLUMN issued_at SET DEFAULT now();

-- Prior charges and refunds are final, including requests from older workers
-- during rollout. Only new code marks work pending before contacting AI.
ALTER TABLE usage ADD COLUMN IF NOT EXISTS pending boolean NOT NULL DEFAULT false;
CREATE INDEX IF NOT EXISTS usage_pending ON usage(started) WHERE pending;
