-- Least-privilege roles for the reporting layer. Apply manually as a superuser:
--   psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -f sql/reporting/security.sql
--
-- The lab's default connection still uses the configured superuser; these roles
-- exist so a production deployment can connect as the right identity instead.
--
-- Both roles are NOLOGIN permission holders: they own the grants, and no password
-- is stored here. Create the login accounts separately at deployment, through
-- the hospital's credential process, and grant membership, for example:
--   CREATE ROLE reporting_loader LOGIN;          -- password set interactively
--   GRANT healthtech_loader TO reporting_loader;
--   CREATE ROLE reporting_reader LOGIN;
--   GRANT healthtech_reader TO reporting_reader;
-- A password must never be committed, in this file or anywhere else.

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'healthtech_loader') THEN
        CREATE ROLE healthtech_loader NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'healthtech_reader') THEN
        CREATE ROLE healthtech_reader NOLOGIN;
    END IF;
END $$;

-- Idempotent hardening for roles created by an earlier version of this file.
ALTER ROLE healthtech_loader NOLOGIN;
ALTER ROLE healthtech_reader NOLOGIN;

-- Loader: reads the clinical extract and owns the reporting build objects.
GRANT USAGE ON SCHEMA clinical TO healthtech_loader;
GRANT SELECT ON ALL TABLES IN SCHEMA clinical TO healthtech_loader;
ALTER DEFAULT PRIVILEGES IN SCHEMA clinical GRANT SELECT ON TABLES TO healthtech_loader;

GRANT USAGE, CREATE ON SCHEMA reporting TO healthtech_loader;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA reporting TO healthtech_loader;
ALTER DEFAULT PRIVILEGES IN SCHEMA reporting GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO healthtech_loader;

-- Reader: read-only access to published reporting objects.
GRANT USAGE ON SCHEMA reporting TO healthtech_reader;
GRANT SELECT ON ALL TABLES IN SCHEMA reporting TO healthtech_reader;
ALTER DEFAULT PRIVILEGES IN SCHEMA reporting GRANT SELECT ON TABLES TO healthtech_reader;

-- The reader must never see the clinical schema or write to reporting.
REVOKE ALL ON SCHEMA clinical FROM healthtech_reader;
REVOKE CREATE ON SCHEMA reporting FROM healthtech_reader;

-- Verification (run as healthtech_reader):
--   SELECT count(*) FROM clinical.encounters;   -- must fail: permission denied
--   INSERT INTO reporting.fact_encounter ...;   -- must fail: permission denied
--   SELECT count(*) FROM reporting.fact_encounter; -- must succeed
