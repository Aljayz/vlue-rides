-- Audit log access and append-only tests for Task 3.
-- Runs as api_runtime unless noted; fixture rows come from supabase/seed.sql.
-- Everything here is rolled back.

BEGIN;

SELECT no_plan();

-- Test-only grant so api_runtime can call pgTAP functions. Rolled back below.
GRANT USAGE ON SCHEMA extensions TO api_runtime;

SET LOCAL ROLE api_runtime;

-- ===========================================================================
-- INSERT policy: matching actor succeeds, forged actor fails
-- ===========================================================================

-- U_CON context (user 0001, assignment 20000000-...0001)
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000001', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000001', true);

SELECT lives_ok(
  $$INSERT INTO public.audit_logs
      (actor_user_id, actor_role, assignment_id, action, target_type, target_id, request_id)
    VALUES ('10000000-0000-4000-8000-000000000001', 'consumer',
            '20000000-0000-4000-8000-000000000001', 'context.switched',
            'role_assignment', '20000000-0000-4000-8000-000000000001', gen_random_uuid())$$,
  'INSERT with actor matching actor_user_id() succeeds (U_CON)'
);

-- U_DRV context (user 0002, assignment 20000000-...0002)
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000002', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000002', true);

SELECT lives_ok(
  $$INSERT INTO public.audit_logs
      (actor_user_id, actor_role, assignment_id, action, target_type, target_id, request_id)
    VALUES ('10000000-0000-4000-8000-000000000002', 'driver_partner',
            '20000000-0000-4000-8000-000000000002', 'context.switched',
            'role_assignment', '20000000-0000-4000-8000-000000000002', gen_random_uuid())$$,
  'INSERT with actor matching actor_user_id() succeeds (U_DRV)'
);

-- U_CON context: wrong actor fails the INSERT policy.
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000001', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000001', true);

SELECT throws_ok(
  $$INSERT INTO public.audit_logs (actor_user_id, action)
    VALUES ('10000000-0000-4000-8000-000000000002', 'forged.actor')$$,
  '42501',
  NULL,
  'INSERT with another actor fails the policy'
);

SELECT throws_ok(
  $$INSERT INTO public.audit_logs (action) VALUES ('null.actor')$$,
  '42501',
  NULL,
  'INSERT with a null actor fails the policy'
);

-- U_CON context: null action fails the NOT NULL constraint.
SELECT throws_ok(
  $$INSERT INTO public.audit_logs (actor_user_id, action)
    VALUES ('10000000-0000-4000-8000-000000000001', NULL)$$,
  '23502',
  NULL,
  'INSERT with a null action fails with 23502'
);

-- anon cannot INSERT.
RESET ROLE;
SET LOCAL ROLE anon;
SELECT throws_ok(
  $$INSERT INTO public.audit_logs (actor_user_id, action)
    VALUES ('10000000-0000-4000-8000-000000000001', 'anon.insert')$$,
  '42501',
  NULL,
  'INSERT as anon fails with 42501'
);

RESET ROLE;
SET LOCAL ROLE api_runtime;

-- ===========================================================================
-- SELECT: only super_admin sees rows
-- ===========================================================================

-- No context: 0 rows
SELECT set_config('app.user_id', '', true);
SELECT set_config('app.assignment_id', '', true);
SELECT is_empty('SELECT 1 FROM public.audit_logs',
  'no context: audit_logs reads 0 rows');

-- Non-super-admin roles: 0 rows each
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000012', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000013', true);
SELECT is_empty('SELECT 1 FROM public.audit_logs',
  'U_KYC (kyc_reviewer) reads 0 audit rows');

SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000013', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000014', true);
SELECT is_empty('SELECT 1 FROM public.audit_logs',
  'U_SUP (support_agent) reads 0 audit rows');

SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000001', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000001', true);
SELECT is_empty('SELECT 1 FROM public.audit_logs',
  'U_CON (consumer) reads 0 audit rows');

SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000002', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000002', true);
SELECT is_empty('SELECT 1 FROM public.audit_logs',
  'U_DRV (driver_partner) reads 0 audit rows');

SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000006', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000007', true);
SELECT is_empty('SELECT 1 FROM public.audit_logs',
  'U_OWNER (merchant_staff) reads 0 audit rows');

SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000010', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000011', true);
SELECT is_empty('SELECT 1 FROM public.audit_logs',
  'U_ORG (enterprise_member) reads 0 audit rows');

-- U_SA (super_admin) sees all rows
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000014', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000015', true);
SELECT is((SELECT count(*)::int FROM public.audit_logs), 2,
  'U_SA (super_admin) reads all 2 audit rows');

-- ===========================================================================
-- UPDATE and DELETE: denied for U_SA and for the table owner
-- ===========================================================================

-- U_SA context as api_runtime: no UPDATE or DELETE privilege.
SELECT throws_ok(
  $$UPDATE public.audit_logs SET action = 'tampered'$$,
  '42501',
  NULL,
  'U_SA cannot update audit_logs'
);

SELECT throws_ok(
  'DELETE FROM public.audit_logs',
  '42501',
  NULL,
  'U_SA cannot delete from audit_logs'
);

-- Table owner (postgres): no UPDATE or DELETE privilege.
RESET ROLE;

SELECT throws_ok(
  $$UPDATE public.audit_logs SET action = 'tampered'$$,
  '42501',
  NULL,
  'owner cannot update audit_logs'
);

SELECT throws_ok(
  'DELETE FROM public.audit_logs',
  '42501',
  NULL,
  'owner cannot delete from audit_logs'
);

SELECT is((SELECT count(*)::int FROM public.audit_logs), 2,
  'audit row count is unchanged after UPDATE and DELETE attempts');
SELECT is_empty($$SELECT 1 FROM public.audit_logs WHERE action = 'tampered'$$,
  'audit row content is unchanged after UPDATE attempts');

-- ===========================================================================
-- A failed transaction leaves no new audit row
-- ===========================================================================

-- Helper runs as its caller (api_runtime), inserts one allowed audit row,
-- then raises an error. pgTAP wraps the call in a subtransaction, so the
-- insert must be rolled back with the error.
CREATE FUNCTION private._test_audit_insert_then_fail()
RETURNS void
LANGUAGE plpgsql
AS $$
BEGIN
  INSERT INTO public.audit_logs (actor_user_id, actor_role, action)
  VALUES (current_setting('app.user_id')::uuid, 'consumer', 'test.tx_then_error');
  RAISE EXCEPTION 'forced error after audit insert';
END;
$$;

GRANT EXECUTE ON FUNCTION private._test_audit_insert_then_fail() TO api_runtime;

SET LOCAL ROLE api_runtime;
SELECT set_config('app.user_id', '10000000-0000-4000-8000-000000000001', true);
SELECT set_config('app.assignment_id', '20000000-0000-4000-8000-000000000001', true);

SELECT throws_ok(
  'SELECT private._test_audit_insert_then_fail()',
  'P0001',
  NULL,
  'forced error after audit insert is raised'
);

RESET ROLE;

SELECT is((SELECT count(*)::int FROM public.audit_logs), 2,
  'failed transaction leaves zero new audit rows');
SELECT is_empty($$SELECT 1 FROM public.audit_logs WHERE action = 'test.tx_then_error'$$,
  'no audit row from the failed transaction remains');

SELECT * FROM finish();

ROLLBACK;
