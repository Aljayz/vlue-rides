-- Registers the API login role api_runtime.
--
-- Local and CI: the guarded block in the migration creates the role without a
-- password so tests can SET ROLE api_runtime. Run this script on a hosted
-- project (staging or production) to set a strong password:
--
--   psql "$DATABASE_URL" -v api_password='<strong-password>' -f scripts/create-api-role.sql
--
-- The role is NOSUPERUSER and NOBYPASSRLS. Row-level security is the second
-- line of defense; grants are controlled by migrations.

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'api_runtime') THEN
    CREATE ROLE api_runtime LOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE;
  END IF;
END
$$;

-- NOSUPERUSER is set at creation and is never removed. Do not repeat it here:
-- PostgreSQL rejects NOSUPERUSER in ALTER ROLE for non-superuser callers.
ALTER ROLE api_runtime WITH LOGIN NOBYPASSRLS NOCREATEDB NOCREATEROLE;

-- Lets the migration owner (postgres) switch to api_runtime in pgTAP tests.
-- This adds no privileges beyond what the owner already has.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_auth_members am
    JOIN pg_roles r ON r.oid = am.roleid
    JOIN pg_roles m ON m.oid = am.member
    WHERE r.rolname = 'api_runtime' AND m.rolname = 'postgres'
  ) THEN
    EXECUTE 'GRANT api_runtime TO postgres WITH SET TRUE';
  END IF;
EXCEPTION
  WHEN insufficient_privilege THEN
    NULL;
END
$$;

\if :{?api_password}
ALTER ROLE api_runtime WITH PASSWORD :'api_password';
\else
\echo 'No api_password variable set. The api_runtime password is unchanged.'
\endif
