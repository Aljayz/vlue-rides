-- Constraint, default-deny, and privilege tests for Task 2.
-- Runs as the database owner (postgres) for setup and inserts, then switches
-- roles to verify default-deny RLS and missing table privileges.
-- Fixture rows come from supabase/seed.sql. Everything here is rolled back.

BEGIN;

SELECT no_plan();

-- Fixed fixture IDs (see supabase/seed.sql).
-- U_CON   10000000-0000-4000-8000-000000000001
-- U_DRV   10000000-0000-4000-8000-000000000002
-- U_SUSP  10000000-0000-4000-8000-000000000004
-- U_OWNER 10000000-0000-4000-8000-000000000006
-- U_MGR   10000000-0000-4000-8000-000000000007
-- U_ORG   10000000-0000-4000-8000-000000000010
-- U_EMP   10000000-0000-4000-8000-000000000011
-- U_KYC   10000000-0000-4000-8000-000000000012
-- U_SA    10000000-0000-4000-8000-000000000014
-- M1 30000000-...0001, M2 30000000-...0002
-- S1 40000000-...0001, S3 40000000-...0003
-- O1 50000000-...0001, C1 60000000-...0001, C2 60000000-...0002, C3 60000000-...0003

-- ===========================================================================
-- Users: contact requirement and uniqueness (23514, 23505)
-- ===========================================================================

SELECT throws_ok(
  $$INSERT INTO public.users (firebase_uid) VALUES ('test-no-contact')$$,
  '23514',
  NULL,
  'user with null phone and null email is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.users (firebase_uid, phone)
    VALUES ('firebase-u-con', '+639179999901')$$,
  '23505',
  NULL,
  'duplicate firebase_uid is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.users (firebase_uid, phone)
    VALUES ('test-dup-phone', '+639170000001')$$,
  '23505',
  NULL,
  'duplicate phone is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.users (firebase_uid, email)
    VALUES ('test-dup-email', 'KYC@EXAMPLE.TEST')$$,
  '23505',
  NULL,
  'duplicate email is rejected regardless of letter case'
);

-- ===========================================================================
-- role_assignments shape and status checks (23514)
-- ===========================================================================

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, sub_role, merchant_id, status)
    VALUES ('10000000-0000-4000-8000-000000000012', 'admin', 'super_admin',
            '30000000-0000-4000-8000-000000000001', 'pending')$$,
  '23514',
  NULL,
  'admin with merchant_id is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, sub_role, merchant_id, store_id, status)
    VALUES ('10000000-0000-4000-8000-000000000006', 'merchant_staff', 'owner',
            '30000000-0000-4000-8000-000000000001',
            '40000000-0000-4000-8000-000000000001', 'pending')$$,
  '23514',
  NULL,
  'owner with store_id is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, sub_role, status)
    VALUES ('10000000-0000-4000-8000-000000000012', 'consumer', 'kyc_reviewer', 'pending')$$,
  '23514',
  NULL,
  'consumer with sub_role is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, sub_role, status)
    VALUES ('10000000-0000-4000-8000-000000000012', 'admin', 'root', 'pending')$$,
  '23514',
  NULL,
  'admin with unknown sub_role is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, status)
    VALUES ('10000000-0000-4000-8000-000000000012', 'admin', 'pending')$$,
  '23514',
  NULL,
  'admin without sub_role is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, sub_role, merchant_id, status)
    VALUES ('10000000-0000-4000-8000-000000000009', 'merchant_staff', 'manager',
            '30000000-0000-4000-8000-000000000002', 'pending')$$,
  '23514',
  NULL,
  'manager without store_id is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, sub_role, store_id, status)
    VALUES ('10000000-0000-4000-8000-000000000009', 'merchant_staff', 'manager',
            '40000000-0000-4000-8000-000000000003', 'pending')$$,
  '23514',
  NULL,
  'merchant_staff without merchant_id is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, sub_role, organization_id, cost_center_id, status)
    VALUES ('10000000-0000-4000-8000-000000000010', 'enterprise_member', 'org_admin',
            '50000000-0000-4000-8000-000000000001',
            '60000000-0000-4000-8000-000000000002', 'pending')$$,
  '23514',
  NULL,
  'org_admin with cost_center_id is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments
      (user_id, role, sub_role, organization_id, cost_center_id, spending_limit_centavos, status)
    VALUES ('10000000-0000-4000-8000-000000000011', 'enterprise_member', 'employee',
            '50000000-0000-4000-8000-000000000001',
            '60000000-0000-4000-8000-000000000001', -1, 'pending')$$,
  '23514',
  NULL,
  'employee with negative spending limit is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, status)
    VALUES ('10000000-0000-4000-8000-000000000001', 'driver_partner', 'approved')$$,
  '23514',
  NULL,
  'approved assignment without approved_at is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, sub_role, status)
    VALUES ('10000000-0000-4000-8000-000000000001', 'admin', 'support_agent', 'suspended')$$,
  '23514',
  NULL,
  'suspended assignment without status_reason is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, sub_role, status)
    VALUES ('10000000-0000-4000-8000-000000000001', 'admin', 'kyc_reviewer', 'revoked')$$,
  '23514',
  NULL,
  'revoked assignment without status_reason is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, sub_role, status, status_reason)
    VALUES ('10000000-0000-4000-8000-000000000001', 'admin', 'kyc_reviewer', 'revoked', '   ')$$,
  '23514',
  NULL,
  'revoked assignment with blank status_reason is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, status)
    VALUES ('10000000-0000-4000-8000-000000000001', 'rider', 'pending')$$,
  '23514',
  NULL,
  'unknown role is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, status)
    VALUES ('10000000-0000-4000-8000-000000000001', 'consumer', 'paused')$$,
  '23514',
  NULL,
  'unknown assignment status is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.organization_cost_centers (organization_id, code, name, monthly_limit_centavos)
    VALUES ('50000000-0000-4000-8000-000000000001', 'CC-NEG', 'Negative limit', -1)$$,
  '23514',
  NULL,
  'negative cost center monthly limit is rejected'
);

-- ===========================================================================
-- driver_profiles checks (23514)
-- ===========================================================================

SELECT throws_ok(
  $$INSERT INTO public.driver_profiles (user_id, assigned_municipality, capabilities)
    VALUES ('10000000-0000-4000-8000-000000000014', 'Trento', ARRAY['ride_hail'])$$,
  '23514',
  NULL,
  'driver capability ride_hail is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.driver_profiles (user_id, assigned_municipality, capabilities)
    VALUES ('10000000-0000-4000-8000-000000000014', 'Trento', ARRAY['parcel_express', 'ride_hail'])$$,
  '23514',
  NULL,
  'driver capability list with an unknown capability is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.driver_profiles (user_id, assigned_municipality, capabilities)
    VALUES ('10000000-0000-4000-8000-000000000014', 'Trento', ARRAY[]::text[])$$,
  '23514',
  NULL,
  'driver with empty capabilities is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.driver_profiles (user_id, assigned_municipality, capabilities)
    VALUES ('10000000-0000-4000-8000-000000000014', 'Butuan', ARRAY['parcel_express'])$$,
  '23514',
  NULL,
  'driver municipality outside the four towns is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.driver_profiles (user_id, assigned_municipality, capabilities, last_lat)
    VALUES ('10000000-0000-4000-8000-000000000014', 'Trento', ARRAY['parcel_express'], 91)$$,
  '23514',
  NULL,
  'driver latitude outside -90..90 is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.driver_profiles (user_id, assigned_municipality, capabilities, last_lng)
    VALUES ('10000000-0000-4000-8000-000000000014', 'Trento', ARRAY['parcel_express'], 181)$$,
  '23514',
  NULL,
  'driver longitude outside -180..180 is rejected'
);

-- ===========================================================================
-- Foreign keys and tenant ownership (23503)
-- ===========================================================================

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, sub_role, merchant_id, store_id, status)
    VALUES ('10000000-0000-4000-8000-000000000007', 'merchant_staff', 'manager',
            '30000000-0000-4000-8000-000000000001',
            '40000000-0000-4000-8000-000000000003', 'pending')$$,
  '23503',
  NULL,
  'manager assignment with a store from another merchant is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, sub_role, organization_id, cost_center_id, status)
    VALUES ('10000000-0000-4000-8000-000000000006', 'enterprise_member', 'employee',
            '50000000-0000-4000-8000-000000000001',
            '60000000-0000-4000-8000-000000000003', 'pending')$$,
  '23503',
  NULL,
  'employee assignment with a cost center from another organization is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, status)
    VALUES ('99999999-9999-4999-8999-999999999999', 'consumer', 'pending')$$,
  '23503',
  NULL,
  'role assignment with a missing user is rejected'
);

-- ===========================================================================
-- Partial unique indexes for active contexts (23505)
-- ===========================================================================

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, status)
    VALUES ('10000000-0000-4000-8000-000000000001', 'consumer', 'pending')$$,
  '23505',
  NULL,
  'second non-revoked consumer assignment for one user is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, status)
    VALUES ('10000000-0000-4000-8000-000000000002', 'driver_partner', 'pending')$$,
  '23505',
  NULL,
  'second non-revoked driver assignment for one user is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, sub_role, status)
    VALUES ('10000000-0000-4000-8000-000000000014', 'admin', 'super_admin', 'pending')$$,
  '23505',
  NULL,
  'second non-revoked admin assignment for one user is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, sub_role, merchant_id, status)
    VALUES ('10000000-0000-4000-8000-000000000006', 'merchant_staff', 'owner',
            '30000000-0000-4000-8000-000000000001', 'pending')$$,
  '23505',
  NULL,
  'second owner row for one user and merchant is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, sub_role, merchant_id, store_id, status)
    VALUES ('10000000-0000-4000-8000-000000000007', 'merchant_staff', 'cashier',
            '30000000-0000-4000-8000-000000000001',
            '40000000-0000-4000-8000-000000000001', 'pending')$$,
  '23505',
  NULL,
  'second manager or cashier row for one user and store is rejected'
);

SELECT throws_ok(
  $$INSERT INTO public.role_assignments (user_id, role, sub_role, organization_id, status)
    VALUES ('10000000-0000-4000-8000-000000000010', 'enterprise_member', 'org_admin',
            '50000000-0000-4000-8000-000000000001', 'pending')$$,
  '23505',
  NULL,
  'second organization membership row for one user is rejected'
);

-- A revoked row does not block a new row for the same context.
INSERT INTO public.users (user_id, firebase_uid, phone, full_name)
VALUES ('70000000-0000-4000-8000-000000000001', 'firebase-test-revoked',
        '+639179999902', 'Revoked Test User');

INSERT INTO public.role_assignments (assignment_id, user_id, role, status, status_reason)
VALUES ('70000000-0000-4000-8000-000000000002', '70000000-0000-4000-8000-000000000001',
        'consumer', 'revoked', 'Replaced by a new sign-up');

SELECT lives_ok(
  $$INSERT INTO public.role_assignments (user_id, role, status)
    VALUES ('70000000-0000-4000-8000-000000000001', 'consumer', 'pending')$$,
  'revoked consumer row does not block a new consumer row'
);

-- ===========================================================================
-- Role attributes and RLS enabled on every table
-- ===========================================================================

SELECT ok(
  (SELECT NOT rolsuper AND NOT rolbypassrls AND rolcanlogin
   FROM pg_roles WHERE rolname = 'api_runtime'),
  'api_runtime is a login role with NOSUPERUSER and NOBYPASSRLS'
);

SELECT is(
  (SELECT count(*)::int
   FROM pg_tables
   WHERE schemaname = 'public'
     AND rowsecurity
     AND tablename IN ('users', 'merchants', 'merchant_stores', 'organizations',
                       'organization_cost_centers', 'role_assignments',
                       'driver_profiles', 'audit_logs')),
  8,
  'row-level security is enabled on all 8 tables'
);

-- ===========================================================================
-- Default deny as api_runtime with no context set
-- ===========================================================================

-- Test-only grant so api_runtime can call pgTAP functions. Rolled back below.
GRANT USAGE ON SCHEMA extensions TO api_runtime;

SET LOCAL ROLE api_runtime;

SELECT is_empty('SELECT 1 FROM public.users',
  'default deny: api_runtime reads 0 rows from users');
SELECT is_empty('SELECT 1 FROM public.merchants',
  'default deny: api_runtime reads 0 rows from merchants');
SELECT is_empty('SELECT 1 FROM public.merchant_stores',
  'default deny: api_runtime reads 0 rows from merchant_stores');
SELECT is_empty('SELECT 1 FROM public.organizations',
  'default deny: api_runtime reads 0 rows from organizations');
SELECT is_empty('SELECT 1 FROM public.organization_cost_centers',
  'default deny: api_runtime reads 0 rows from organization_cost_centers');
SELECT is_empty('SELECT 1 FROM public.role_assignments',
  'default deny: api_runtime reads 0 rows from role_assignments');
SELECT is_empty('SELECT 1 FROM public.driver_profiles',
  'default deny: api_runtime reads 0 rows from driver_profiles');
SELECT is_empty('SELECT 1 FROM public.audit_logs',
  'default deny: api_runtime reads 0 rows from audit_logs');

-- api_runtime has no INSERT grant on these tables. After Task 3 it has
-- INSERT on audit_logs, but the insert policy still rejects a row without
-- an actor context. Updates and deletes have no grants at all.
SELECT throws_ok(
  format('INSERT INTO public.%I DEFAULT VALUES', t),
  '42501',
  NULL,
  format('api_runtime cannot insert into %s without a context', t)
)
FROM (VALUES
  ('users'), ('merchants'), ('merchant_stores'), ('organizations'),
  ('organization_cost_centers'), ('role_assignments'), ('driver_profiles'),
  ('audit_logs')
) AS x(t);

SELECT throws_ok(
  format('UPDATE public.%I SET %I = %I', t, pk, pk),
  '42501',
  NULL,
  format('api_runtime cannot update %s', t)
)
FROM (VALUES
  ('users', 'user_id'),
  ('merchants', 'merchant_id'),
  ('merchant_stores', 'store_id'),
  ('organizations', 'organization_id'),
  ('organization_cost_centers', 'cost_center_id'),
  ('role_assignments', 'assignment_id'),
  ('driver_profiles', 'user_id'),
  ('audit_logs', 'action')
) AS x(t, pk);

SELECT throws_ok(
  format('DELETE FROM public.%I', t),
  '42501',
  NULL,
  format('api_runtime cannot delete from %s', t)
)
FROM (VALUES
  ('users'), ('merchants'), ('merchant_stores'), ('organizations'),
  ('organization_cost_centers'), ('role_assignments'), ('driver_profiles'),
  ('audit_logs')
) AS x(t);

RESET ROLE;

-- ===========================================================================
-- anon, authenticated, and service_role have no table privileges
-- ===========================================================================

SET LOCAL ROLE anon;

SELECT throws_ok(
  format('SELECT 1 FROM public.%I', t),
  '42501',
  NULL,
  format('anon cannot select from %s', t)
)
FROM (VALUES
  ('users'), ('merchants'), ('merchant_stores'), ('organizations'),
  ('organization_cost_centers'), ('role_assignments'), ('driver_profiles'),
  ('audit_logs')
) AS x(t);

RESET ROLE;

SET LOCAL ROLE authenticated;

SELECT throws_ok(
  format('SELECT 1 FROM public.%I', t),
  '42501',
  NULL,
  format('authenticated cannot select from %s', t)
)
FROM (VALUES
  ('users'), ('merchants'), ('merchant_stores'), ('organizations'),
  ('organization_cost_centers'), ('role_assignments'), ('driver_profiles'),
  ('audit_logs')
) AS x(t);

RESET ROLE;

SET LOCAL ROLE service_role;

SELECT throws_ok(
  format('SELECT 1 FROM public.%I', t),
  '42501',
  NULL,
  format('service_role cannot select from %s', t)
)
FROM (VALUES
  ('users'), ('merchants'), ('merchant_stores'), ('organizations'),
  ('organization_cost_centers'), ('role_assignments'), ('driver_profiles'),
  ('audit_logs')
) AS x(t);

RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
