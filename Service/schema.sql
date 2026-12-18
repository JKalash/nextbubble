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
-- The deletion transaction transfers the sealed grant and its authenticated
-- subject digest here. No foreign key, session, usage or purchase data survives.
CREATE TABLE IF NOT EXISTS pending_revocations (
  subject bytea PRIMARY KEY CHECK (octet_length(subject) = 32),
  encrypted_refresh bytea NOT NULL,
  queued_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  retry_at timestamptz NOT NULL DEFAULT clock_timestamp() + interval '1 minute',
  attempt integer NOT NULL DEFAULT 1 CHECK (attempt > 0)
);
CREATE INDEX IF NOT EXISTS revocation_due ON pending_revocations(retry_at);
-- Short-lived, shared across tasks on the same writer. Never link to an
-- account, challenge or session. A database crash may reset the current minute.
CREATE UNLOGGED TABLE IF NOT EXISTS login_windows (
  minute bigint NOT NULL,
  source_tag bytea NOT NULL CHECK (octet_length(source_tag)=32),
  attempts integer NOT NULL CHECK (attempts>0),
  PRIMARY KEY (minute,source_tag)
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

-- Operator-issued free pilot access ends with this specific profile.
CREATE UNIQUE INDEX IF NOT EXISTS account_profile ON accounts(incarnation);
CREATE TABLE IF NOT EXISTS pilot_access (
  profile uuid PRIMARY KEY REFERENCES accounts(incarnation) ON DELETE CASCADE,
  granted_at timestamptz NOT NULL DEFAULT statement_timestamp(),
  expires_at timestamptz NOT NULL,
  CHECK (isfinite(granted_at) AND expires_at > granted_at
    AND expires_at <= granted_at + interval '2160 hours')
);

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

-- No text, installation IDs, account links or raw addresses.
CREATE TABLE IF NOT EXISTS practice_budget (
  tag bytea PRIMARY KEY CHECK (octet_length(tag)=32),
  expires timestamptz NOT NULL,
  attempts integer NOT NULL CHECK (attempts>0)
);
CREATE INDEX IF NOT EXISTS practice_expiry ON practice_budget(expires);

-- No account link or messages. Registration is scoped to the service's
-- bundle and team via service_binding. A restart may invalidate challenges.
CREATE UNLOGGED TABLE IF NOT EXISTS practice_challenges (
  digest bytea PRIMARY KEY CHECK (octet_length(digest)=32),
  key_tag bytea NOT NULL CHECK (octet_length(key_tag)=32),
  expires timestamptz NOT NULL DEFAULT (now()+interval '2 minutes')
);
CREATE INDEX IF NOT EXISTS practice_nonce_expiry ON practice_challenges(expires);
CREATE TABLE IF NOT EXISTS practice_keys (
  tag bytea PRIMARY KEY CHECK (octet_length(tag)=32),
  public_key text NOT NULL CHECK (length(public_key) BETWEEN 1 AND 1024),
  build text NOT NULL CHECK (build ~ '^[1-9][0-9]{0,8}$'),
  sign_count bigint NOT NULL CHECK (sign_count BETWEEN 1 AND 4294967295),
  expires timestamptz NOT NULL DEFAULT (now()+interval '30 days')
);
CREATE INDEX IF NOT EXISTS practice_key_expiry ON practice_keys(expires);

-- Opaque AES-GCM envelopes only. The client keeps the decryption key in the
-- fragment of a share URL. Cascade on the current account incarnation.
CREATE TABLE IF NOT EXISTS bubbleprint_links (
  id text PRIMARY KEY CHECK (id ~ '^[A-Za-z0-9_-]{22}$'),
  owner uuid NOT NULL REFERENCES accounts(incarnation) ON DELETE CASCADE,
  ciphertext bytea NOT NULL CHECK (octet_length(ciphertext) BETWEEN 29 AND 262144),
  created timestamptz NOT NULL DEFAULT statement_timestamp(),
  expires timestamptz NOT NULL CHECK (isfinite(created) AND expires > created
    AND expires <= created + interval '720 hours')
);
CREATE INDEX IF NOT EXISTS bubbleprint_owner ON bubbleprint_links(owner);
CREATE INDEX IF NOT EXISTS bubbleprint_expiry ON bubbleprint_links(expires);
