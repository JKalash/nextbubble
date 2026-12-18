-- Only for an isolated, verified recovery candidate after replay to the
-- approved cutover point. Run as database owner with ON_ERROR_STOP.
-- The recorded marker is issued AFTER disabling all writers on the source.
BEGIN;
SET LOCAL lock_timeout = '5s';
DO $$
BEGIN
  IF pg_is_in_recovery() OR NOT EXISTS (
    SELECT 1 FROM pg_roles WHERE rolname='nb_runtime' AND NOT rolcanlogin
  ) OR EXISTS (
    SELECT FROM pg_stat_activity WHERE datname=current_database() AND usename='nb_runtime'
  ) THEN
    RAISE EXCEPTION 'Isolate the recovered database and disable runtime login first';
  END IF;
END $$;
LOCK TABLE accounts, bubbleprint_links, pilot_access, sessions, challenges, usage, daily_budget, pending_revocations, login_windows, practice_challenges, practice_keys, practice_budget IN ACCESS EXCLUSIVE MODE;
-- Fresh operator approval is required after recovery.
DELETE FROM pilot_access;
-- Do not restore access to expired or revoked encrypted documents.
DELETE FROM bubbleprint_links;
DELETE FROM sessions;
DELETE FROM challenges;
DELETE FROM login_windows;
DELETE FROM practice_challenges;
-- A new Apple sign-in replaces the stored grant. An existing purchase reference
-- permits rechecking with Apple. No cached subscription can authorize a request.
UPDATE accounts SET checked_at=NULL, paid_until=NULL;
COMMIT;
