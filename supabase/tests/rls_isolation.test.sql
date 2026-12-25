-- Row-level security isolation tests for Task 3.
-- Runs as api_runtime (via SET LOCAL ROLE) against the local fixture set.
-- Each block sets app.user_id and app.assignment_id with set_config(..., true).
-- Everything here is rolled back.
--
-- Policy notes:
-- * Design section 7.4: every role sees its own users row and own non-revoked
--   role_assignments rows (needed by v1-me, which sets only app.user_id).
--   A user with a forged or suspended context therefore still sees their own
--   user row and own non-revoked assignment rows, but no other table rows.
-- * kyc_reviewer sees all driver_partner assignments plus its own admin row.

BEGIN;

SELECT no_plan();

-- Test-only grant so api_runtime can call pgTAP functions. Rolled back below.
GRANT USAGE ON SCHEMA extensions TO api_runtime;

SET LOCAL ROLE api_runtime;

-- ===========================================================================
-- Default deny: no settings
-- ===========================================================================

SELECT set_config('app.user_id', '', true);
SELECT set_config('app.assignment_id', '', true);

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

-- anon and authenticated have no table privileges.
RESET ROLE;

SET LOCAL ROLE anon;
SELECT throws_ok(
  format('SELECT 1 FROM public.%I', t), '42501', NULL,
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
  format('SELECT 1 FROM public.%I', t), '42501', NULL,
  format('authenticated cannot select from %s', t)
)
FROM (VALUES
  ('users'), ('merchants'), ('merchant_stores'), ('organizations'),
  ('organization_cost_centers'), ('role_assignments'), ('driver_profiles'),
  ('audit_logs')
) AS x(t);

RESET ROLE;

SET LOCAL ROLE api_runtime;

-- ===========================================================================
-- Malformed settings are treated as unset
-- ===========================================================================

SELECT set_config('app.user_id', 'not-a-uuid', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000001', true);

SELECT is_empty('SELECT 1 FROM public.users',
  'malformed app.user_id: users returns 0 rows');
SELECT is_empty('SELECT 1 FROM public.role_assignments',
  'malformed app.user_id: role_assignments returns 0 rows');
SELECT is_empty('SELECT 1 FROM public.merchants',
  'malformed app.user_id: merchants returns 0 rows');
SELECT is_empty('SELECT 1 FROM public.driver_profiles',
  'malformed app.user_id: driver_profiles returns 0 rows');

-- Valid user with a malformed assignment setting.
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000001', true);
SELECT set_config('app.assignment_id', 'not-a-uuid', true);

SELECT is((SELECT count(*)::int FROM public.users), 1,
  'malformed app.assignment_id: U_CON still reads own user row');
SELECT is_empty('SELECT 1 FROM public.merchants',
  'malformed app.assignment_id: merchants returns 0 rows');
SELECT is_empty('SELECT 1 FROM public.merchant_stores',
  'malformed app.assignment_id: stores returns 0 rows');
SELECT is_empty('SELECT 1 FROM public.driver_profiles',
  'malformed app.assignment_id: driver_profiles returns 0 rows');
SELECT is_empty('SELECT 1 FROM public.organizations',
  'malformed app.assignment_id: organizations returns 0 rows');
SELECT is_empty('SELECT 1 FROM public.organization_cost_centers',
  'malformed app.assignment_id: cost centers returns 0 rows');
SELECT is_empty('SELECT 1 FROM public.audit_logs',
  'malformed app.assignment_id: audit_logs returns 0 rows');

-- ===========================================================================
-- Forged and stale context
-- ===========================================================================

-- U_DRV2 (user 0003) with U_DRV's approved assignment (20000000-...0002).
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000003', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000002', true);

SELECT is((SELECT count(*)::int FROM public.users), 1,
  'forged context: U_DRV2 still sees only own user row');
SELECT is((SELECT count(*)::int FROM public.role_assignments), 1,
  'forged context: U_DRV2 sees only own non-revoked assignment row');
SELECT is_empty('SELECT 1 FROM public.driver_profiles',
  'forged context: U_DRV2 sees no driver profiles');
SELECT is_empty('SELECT 1 FROM public.merchants',
  'forged context: U_DRV2 sees no merchants');
SELECT is_empty('SELECT 1 FROM public.merchant_stores',
  'forged context: U_DRV2 sees no stores');
SELECT is_empty('SELECT 1 FROM public.organizations',
  'forged context: U_DRV2 sees no organizations');
SELECT is_empty('SELECT 1 FROM public.organization_cost_centers',
  'forged context: U_DRV2 sees no cost centers');
SELECT is_empty('SELECT 1 FROM public.audit_logs',
  'forged context: U_DRV2 sees no audit rows');

-- Suspended context: U_SUSP (user 0004, assignment 20000000-...0004).
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000004', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000004', true);

SELECT is((SELECT count(*)::int FROM public.users), 1,
  'suspended context: U_SUSP still sees only own user row');
SELECT is((SELECT count(*)::int FROM public.role_assignments), 1,
  'suspended context: U_SUSP still sees only own non-revoked assignment row');
SELECT is_empty('SELECT 1 FROM public.driver_profiles',
  'suspended context: U_SUSP sees no driver profiles');
SELECT is_empty('SELECT 1 FROM public.merchants',
  'suspended context: U_SUSP sees no merchants');
SELECT is_empty('SELECT 1 FROM public.merchant_stores',
  'suspended context: U_SUSP sees no stores');
SELECT is_empty('SELECT 1 FROM public.organizations',
  'suspended context: U_SUSP sees no organizations');
SELECT is_empty('SELECT 1 FROM public.organization_cost_centers',
  'suspended context: U_SUSP sees no cost centers');
SELECT is_empty('SELECT 1 FROM public.audit_logs',
  'suspended context: U_SUSP sees no audit rows');

-- Unset app.assignment_id: U_OWNER (user 0006) with no assignment setting.
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000006', true);
SELECT set_config('app.assignment_id', '', true);

SELECT is((SELECT count(*)::int FROM public.users), 1,
  'unset assignment: U_OWNER sees own user row');
SELECT is((SELECT count(*)::int FROM public.role_assignments), 1,
  'unset assignment: U_OWNER sees own non-revoked assignment row');
SELECT is_empty('SELECT 1 FROM public.merchants',
  'unset assignment: role-owned merchants returns 0 rows');
SELECT is_empty('SELECT 1 FROM public.merchant_stores',
  'unset assignment: role-owned merchant_stores returns 0 rows');
SELECT is_empty('SELECT 1 FROM public.organizations',
  'unset assignment: role-owned organizations returns 0 rows');
SELECT is_empty('SELECT 1 FROM public.organization_cost_centers',
  'unset assignment: role-owned organization_cost_centers returns 0 rows');
SELECT is_empty('SELECT 1 FROM public.driver_profiles',
  'unset assignment: role-owned driver_profiles returns 0 rows');
SELECT is_empty('SELECT 1 FROM public.audit_logs',
  'unset assignment: role-owned audit_logs returns 0 rows');

-- Extra client-controlled settings must be ignored.
-- U_MGR (user 0007, assignment 20000000-...0008): manager of S1 in M1.
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000007', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000008', true);
SELECT set_config('app.role', 'super_admin', true);
SELECT set_config('app.sub_role', 'super_admin', true);
SELECT set_config('app.merchant_id', '30000000-0000-4000-8000-000000000002', true);
SELECT set_config('app.store_id', '40000000-0000-4000-8000-000000000002', true);
SELECT set_config('app.organization_id', '50000000-0000-4000-8000-000000000002', true);
SELECT set_config('app.cost_center_id', '60000000-0000-4000-8000-000000000003', true);

SELECT is((SELECT count(*)::int FROM public.users), 1,
  'extra app.role setting: U_MGR still sees only own user row');
SELECT is((SELECT count(*)::int FROM public.role_assignments), 1,
  'extra app.role setting: U_MGR still sees only own assignment row');
SELECT is((SELECT count(*)::int FROM public.merchants), 1,
  'extra app.merchant_id setting: U_MGR still sees only M1');
SELECT is_empty($$SELECT 1 FROM public.merchants
  WHERE merchant_id = '30000000-0000-4000-8000-000000000002'$$,
  'extra app.merchant_id setting: U_MGR cannot see M2');
SELECT is((SELECT count(*)::int FROM public.merchant_stores), 1,
  'extra app.store_id setting: U_MGR still sees only S1');
SELECT is_empty($$SELECT 1 FROM public.merchant_stores
  WHERE store_id = '40000000-0000-4000-8000-000000000002'$$,
  'extra app.store_id setting: U_MGR cannot see S2');
SELECT is_empty('SELECT 1 FROM public.organizations',
  'extra app.organization_id setting: U_MGR cannot see organizations');
SELECT is_empty('SELECT 1 FROM public.organization_cost_centers',
  'extra app.cost_center_id setting: U_MGR cannot see cost centers');
SELECT is_empty('SELECT 1 FROM public.driver_profiles',
  'extra settings: U_MGR cannot see driver profiles');
SELECT is_empty('SELECT 1 FROM public.audit_logs',
  'extra app.role setting: U_MGR cannot see audit rows');

SELECT set_config('app.role', '', true);
SELECT set_config('app.sub_role', '', true);
SELECT set_config('app.merchant_id', '', true);
SELECT set_config('app.store_id', '', true);
SELECT set_config('app.organization_id', '', true);
SELECT set_config('app.cost_center_id', '', true);

-- ===========================================================================
-- Users: own row only; super_admin sees all 14
-- ===========================================================================

-- U_CON
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000001', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000001', true);
SELECT is((SELECT count(*)::int FROM public.users), 1,
  'U_CON sees own user row only');
SELECT is((SELECT user_id::text FROM public.users), '10000000-0000-4000-8000-000000000001',
  'U_CON sees the correct user row');

-- U_DRV
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000002', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000002', true);
SELECT is((SELECT count(*)::int FROM public.users), 1,
  'U_DRV sees own user row only');

-- U_DRV2
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000003', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000003', true);
SELECT is((SELECT count(*)::int FROM public.users), 1,
  'U_DRV2 sees own user row only');

-- U_MULTI (consumer context)
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000005', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000005', true);
SELECT is((SELECT count(*)::int FROM public.users), 1,
  'U_MULTI sees own user row only');

-- U_OWNER
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000006', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000007', true);
SELECT is((SELECT count(*)::int FROM public.users), 1,
  'U_OWNER sees own user row only');

-- U_MGR
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000007', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000008', true);
SELECT is((SELECT count(*)::int FROM public.users), 1,
  'U_MGR sees own user row only');

-- U_CASH
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000008', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000009', true);
SELECT is((SELECT count(*)::int FROM public.users), 1,
  'U_CASH sees own user row only');

-- U_MGR3
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000009', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000010', true);
SELECT is((SELECT count(*)::int FROM public.users), 1,
  'U_MGR3 sees own user row only');

-- U_ORG
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000010', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000011', true);
SELECT is((SELECT count(*)::int FROM public.users), 1,
  'U_ORG sees own user row only');

-- U_EMP
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000011', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000012', true);
SELECT is((SELECT count(*)::int FROM public.users), 1,
  'U_EMP sees own user row only');

-- U_KYC (admin/kyc_reviewer)
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000012', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000013', true);
SELECT is((SELECT count(*)::int FROM public.users), 1,
  'U_KYC sees own user row only');
SELECT is((SELECT user_id::text FROM public.users), '10000000-0000-4000-8000-000000000012',
  'U_KYC sees the correct user row');

-- U_SUP (admin/support_agent)
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000013', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000014', true);
SELECT is((SELECT count(*)::int FROM public.users), 1,
  'U_SUP sees own user row only');

-- U_SA (admin/super_admin)
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000014', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000015', true);
SELECT is((SELECT count(*)::int FROM public.users), 14,
  'U_SA sees all 14 users');

-- ===========================================================================
-- role_assignments visibility
-- ===========================================================================

-- U_CON: own 1
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000001', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000001', true);
SELECT is((SELECT count(*)::int FROM public.role_assignments), 1,
  'U_CON sees own 1 assignment');

-- U_OWNER: owner + U_MGR + U_CASH = 3 (all M1 staff)
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000006', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000007', true);
SELECT is((SELECT count(*)::int FROM public.role_assignments), 3,
  'U_OWNER sees 3 merchant staff rows');
SELECT is_empty($$SELECT 1 FROM public.role_assignments
  WHERE merchant_id = '30000000-0000-4000-8000-000000000002'$$,
  'U_OWNER sees no assignments of M2');

-- U_MGR
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000007', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000008', true);
SELECT is((SELECT count(*)::int FROM public.role_assignments), 1,
  'U_MGR sees own 1 assignment');

-- U_CASH
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000008', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000009', true);
SELECT is((SELECT count(*)::int FROM public.role_assignments), 1,
  'U_CASH sees own 1 assignment');

-- U_MGR3
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000009', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000010', true);
SELECT is((SELECT count(*)::int FROM public.role_assignments), 1,
  'U_MGR3 sees own 1 assignment');

-- U_EMP
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000011', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000012', true);
SELECT is((SELECT count(*)::int FROM public.role_assignments), 1,
  'U_EMP sees own 1 assignment');

-- U_ORG: own org_admin + U_EMP employee = 2
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000010', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000011', true);
SELECT is((SELECT count(*)::int FROM public.role_assignments), 2,
  'U_ORG sees 2 organization member rows');
SELECT is_empty($$SELECT 1 FROM public.role_assignments
  WHERE organization_id = '50000000-0000-4000-8000-000000000002'$$,
  'U_ORG sees no assignments of O2');

-- U_KYC: 4 driver_partner rows plus own admin row
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000012', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000013', true);
SELECT is((SELECT count(*)::int FROM public.role_assignments WHERE role = 'driver_partner'), 4,
  'U_KYC sees all 4 driver_partner assignments');
SELECT is((SELECT count(*)::int FROM public.role_assignments WHERE role = 'admin'), 1,
  'U_KYC sees own admin assignment');
SELECT is_empty($$SELECT 1 FROM public.role_assignments
  WHERE role IN ('consumer', 'merchant_staff', 'enterprise_member')$$,
  'U_KYC sees no non-admin, non-driver assignments');

-- U_SUP: own admin row only
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000013', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000014', true);
SELECT is((SELECT count(*)::int FROM public.role_assignments), 1,
  'U_SUP sees own 1 admin assignment');

-- U_SA: all 15
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000014', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000015', true);
SELECT is((SELECT count(*)::int FROM public.role_assignments), 15,
  'U_SA sees all 15 assignments');

-- U_MULTI sees own 2 rows in either context
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000005', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000005', true);
SELECT is((SELECT count(*)::int FROM public.role_assignments), 2,
  'U_MULTI sees own 2 rows in consumer context');
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000006', true);
SELECT is((SELECT count(*)::int FROM public.role_assignments), 2,
  'U_MULTI sees own 2 rows in driver context');

-- ===========================================================================
-- driver_profiles visibility
-- ===========================================================================

-- U_DRV: own 1
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000002', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000002', true);
SELECT is((SELECT count(*)::int FROM public.driver_profiles), 1,
  'U_DRV sees own 1 driver profile');
SELECT is((SELECT user_id::text FROM public.driver_profiles),
  '10000000-0000-4000-8000-000000000002',
  'U_DRV sees the correct driver profile');

-- U_CON: 0
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000001', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000001', true);
SELECT is_empty('SELECT 1 FROM public.driver_profiles',
  'U_CON sees 0 driver profiles');

-- U_KYC: all 4
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000012', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000013', true);
SELECT is((SELECT count(*)::int FROM public.driver_profiles), 4,
  'U_KYC sees all 4 driver profiles');

-- U_SUP: 0
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000013', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000014', true);
SELECT is_empty('SELECT 1 FROM public.driver_profiles',
  'U_SUP sees 0 driver profiles');

-- U_SA: all 4
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000014', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000015', true);
SELECT is((SELECT count(*)::int FROM public.driver_profiles), 4,
  'U_SA sees all 4 driver profiles');

-- U_MULTI: 0 in consumer context, 1 in driver context
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000005', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000005', true);
SELECT is_empty('SELECT 1 FROM public.driver_profiles',
  'U_MULTI sees 0 driver profiles in consumer context');
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000006', true);
SELECT is((SELECT count(*)::int FROM public.driver_profiles), 1,
  'U_MULTI sees own 1 driver profile in driver context');
SELECT is((SELECT user_id::text FROM public.driver_profiles),
  '10000000-0000-4000-8000-000000000005',
  'U_MULTI sees the correct driver profile in driver context');

-- ===========================================================================
-- merchants and merchant_stores visibility
-- ===========================================================================

-- U_OWNER: M1 + S1, S2
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000006', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000007', true);
SELECT is((SELECT count(*)::int FROM public.merchants), 1,
  'U_OWNER sees 1 merchant (M1)');
SELECT is((SELECT merchant_id::text FROM public.merchants),
  '30000000-0000-4000-8000-000000000001',
  'U_OWNER sees M1');
SELECT is((SELECT count(*)::int FROM public.merchant_stores), 2,
  'U_OWNER sees 2 stores (S1, S2)');
SELECT is_empty($$SELECT 1 FROM public.merchant_stores
  WHERE merchant_id = '30000000-0000-4000-8000-000000000002'$$,
  'U_OWNER sees no stores of M2');

-- U_MGR: M1 + S1 only
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000007', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000008', true);
SELECT is((SELECT count(*)::int FROM public.merchants), 1,
  'U_MGR sees 1 merchant (M1)');
SELECT is((SELECT count(*)::int FROM public.merchant_stores), 1,
  'U_MGR sees 1 store (S1)');
SELECT is((SELECT store_id::text FROM public.merchant_stores),
  '40000000-0000-4000-8000-000000000001',
  'U_MGR sees S1');

-- U_CASH: M1 + S1 only
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000008', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000009', true);
SELECT is((SELECT count(*)::int FROM public.merchants), 1,
  'U_CASH sees 1 merchant (M1)');
SELECT is((SELECT count(*)::int FROM public.merchant_stores), 1,
  'U_CASH sees 1 store (S1)');
SELECT is((SELECT store_id::text FROM public.merchant_stores),
  '40000000-0000-4000-8000-000000000001',
  'U_CASH sees S1');

-- U_MGR3: M2 + S3 only
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000009', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000010', true);
SELECT is((SELECT count(*)::int FROM public.merchants), 1,
  'U_MGR3 sees 1 merchant (M2)');
SELECT is((SELECT merchant_id::text FROM public.merchants),
  '30000000-0000-4000-8000-000000000002',
  'U_MGR3 sees M2');
SELECT is((SELECT count(*)::int FROM public.merchant_stores), 1,
  'U_MGR3 sees 1 store (S3)');
SELECT is((SELECT store_id::text FROM public.merchant_stores),
  '40000000-0000-4000-8000-000000000003',
  'U_MGR3 sees S3');

-- consumer: 0 and 0
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000001', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000001', true);
SELECT is_empty('SELECT 1 FROM public.merchants',
  'U_CON sees 0 merchants');
SELECT is_empty('SELECT 1 FROM public.merchant_stores',
  'U_CON sees 0 stores');

-- driver: 0 and 0
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000002', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000002', true);
SELECT is_empty('SELECT 1 FROM public.merchants',
  'U_DRV sees 0 merchants');
SELECT is_empty('SELECT 1 FROM public.merchant_stores',
  'U_DRV sees 0 stores');

-- U_KYC: 0 and 0
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000012', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000013', true);
SELECT is_empty('SELECT 1 FROM public.merchants',
  'U_KYC sees 0 merchants');
SELECT is_empty('SELECT 1 FROM public.merchant_stores',
  'U_KYC sees 0 stores');

-- U_SUP: 0 and 0
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000013', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000014', true);
SELECT is_empty('SELECT 1 FROM public.merchants',
  'U_SUP sees 0 merchants');
SELECT is_empty('SELECT 1 FROM public.merchant_stores',
  'U_SUP sees 0 stores');

-- U_SA: 2 merchants and 3 stores
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000014', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000015', true);
SELECT is((SELECT count(*)::int FROM public.merchants), 2,
  'U_SA sees all 2 merchants');
SELECT is((SELECT count(*)::int FROM public.merchant_stores), 3,
  'U_SA sees all 3 stores');

-- ===========================================================================
-- organizations and organization_cost_centers visibility
-- ===========================================================================

-- U_ORG: O1 + C1, C2
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000010', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000011', true);
SELECT is((SELECT count(*)::int FROM public.organizations), 1,
  'U_ORG sees 1 organization (O1)');
SELECT is((SELECT organization_id::text FROM public.organizations),
  '50000000-0000-4000-8000-000000000001',
  'U_ORG sees O1');
SELECT is((SELECT count(*)::int FROM public.organization_cost_centers), 2,
  'U_ORG sees 2 cost centers (C1, C2)');
SELECT is_empty($$SELECT 1 FROM public.organization_cost_centers
  WHERE organization_id = '50000000-0000-4000-8000-000000000002'$$,
  'U_ORG sees no cost centers of O2');

-- U_EMP: O1 + C1 only
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000011', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000012', true);
SELECT is((SELECT count(*)::int FROM public.organizations), 1,
  'U_EMP sees 1 organization (O1)');
SELECT is((SELECT count(*)::int FROM public.organization_cost_centers), 1,
  'U_EMP sees 1 cost center (C1)');
SELECT is((SELECT cost_center_id::text FROM public.organization_cost_centers),
  '60000000-0000-4000-8000-000000000001',
  'U_EMP sees C1');

-- U_OWNER: 0 and 0
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000006', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000007', true);
SELECT is_empty('SELECT 1 FROM public.organizations',
  'U_OWNER sees 0 organizations');
SELECT is_empty('SELECT 1 FROM public.organization_cost_centers',
  'U_OWNER sees 0 cost centers');

-- consumer, driver, U_KYC, U_SUP: 0 and 0
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000001', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000001', true);
SELECT is_empty('SELECT 1 FROM public.organizations',
  'U_CON sees 0 organizations');
SELECT is_empty('SELECT 1 FROM public.organization_cost_centers',
  'U_CON sees 0 cost centers');

SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000002', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000002', true);
SELECT is_empty('SELECT 1 FROM public.organizations',
  'U_DRV sees 0 organizations');
SELECT is_empty('SELECT 1 FROM public.organization_cost_centers',
  'U_DRV sees 0 cost centers');

SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000012', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000013', true);
SELECT is_empty('SELECT 1 FROM public.organizations',
  'U_KYC sees 0 organizations');
SELECT is_empty('SELECT 1 FROM public.organization_cost_centers',
  'U_KYC sees 0 cost centers');

SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000013', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000014', true);
SELECT is_empty('SELECT 1 FROM public.organizations',
  'U_SUP sees 0 organizations');
SELECT is_empty('SELECT 1 FROM public.organization_cost_centers',
  'U_SUP sees 0 cost centers');

-- U_SA: 2 organizations and 3 cost centers
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000014', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000015', true);
SELECT is((SELECT count(*)::int FROM public.organizations), 2,
  'U_SA sees all 2 organizations');
SELECT is((SELECT count(*)::int FROM public.organization_cost_centers), 3,
  'U_SA sees all 3 cost centers');

-- ===========================================================================
-- Private helper functions are not executable by anon or authenticated
-- ===========================================================================

RESET ROLE;

SET LOCAL ROLE anon;
SELECT throws_ok('SELECT private.actor_user_id()', '42501', NULL,
  'anon cannot execute private.actor_user_id()');
SELECT throws_ok('SELECT private.is_super_admin()', '42501', NULL,
  'anon cannot execute private.is_super_admin()');

RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT throws_ok('SELECT private.actor_user_id()', '42501', NULL,
  'authenticated cannot execute private.actor_user_id()');
SELECT throws_ok('SELECT private.is_super_admin()', '42501', NULL,
  'authenticated cannot execute private.is_super_admin()');

RESET ROLE;

SET LOCAL ROLE api_runtime;

-- ===========================================================================
-- Write denial: api_runtime cannot update or delete these tables
-- ===========================================================================

SELECT throws_ok(
  format('UPDATE public.%I SET %I = %I', t, pk, pk), '42501', NULL,
  format('api_runtime cannot update %s', t)
)
FROM (VALUES
  ('users', 'full_name'),
  ('merchants', 'display_name'),
  ('merchant_stores', 'name'),
  ('role_assignments', 'status_reason'),
  ('driver_profiles', 'vehicle_type')
) AS x(t, pk);

SELECT throws_ok(
  format('DELETE FROM public.%I', t), '42501', NULL,
  format('api_runtime cannot delete from %s', t)
)
FROM (VALUES
  ('users'), ('merchants'), ('merchant_stores'), ('role_assignments'),
  ('driver_profiles')
) AS x(t);

RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
