-- Run interactively as owner with psql -X -f Deployment/pilot-access.sql
-- against the private pilot writer. Keep identifiers out of command history.
\set ON_ERROR_STOP on
\prompt 'Private pilot profile UUID: ' profile
\prompt 'Days from now (1 to 90, or 0 to revoke): ' days
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL TIME ZONE 'UTC';
-- Require exactly one current profile and a valid duration before any change.
SELECT incarnation AS target, (:'days'::integer = 0) AS revoke
  FROM public.accounts
  WHERE incarnation = :'profile'::uuid AND :'days'::integer BETWEEN 0 AND 90
  FOR UPDATE
\gset
\if :revoke
  DELETE FROM public.pilot_access WHERE profile=:'target'::uuid;
\else
  INSERT INTO public.pilot_access(profile, expires_at)
    VALUES (:'target'::uuid, statement_timestamp() + :'days'::integer * interval '24 hours')
    ON CONFLICT (profile) DO UPDATE SET granted_at=EXCLUDED.granted_at, expires_at=EXCLUDED.expires_at
    RETURNING expires_at AS access_ends_utc;
\endif
COMMIT;
