-- Run as the database owner against a dedicated staging database after schema.sql.
-- Set a freshly generated password for nb_runtime privately with psql's \password.
BEGIN;
DO $$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='nb_runtime') THEN
   CREATE ROLE nb_runtime LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION;
 END IF;
END $$;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO nb_runtime;
GRANT SELECT, INSERT ON service_binding TO nb_runtime;
REVOKE ALL ON pilot_access FROM PUBLIC, nb_runtime;
GRANT SELECT ON pilot_access TO nb_runtime;
GRANT SELECT, INSERT, UPDATE, DELETE ON accounts, sessions, challenges, usage, daily_budget, pending_revocations, login_windows, practice_budget, practice_challenges, practice_keys TO nb_runtime;
GRANT SELECT, INSERT, DELETE ON bubbleprint_links TO nb_runtime;
COMMIT;
