-- Firebase UID to user_id lookup helper tests for Task 4.
-- Fixture rows come from supabase/seed.sql. Everything here is rolled back.

BEGIN;

SELECT no_plan();

-- Test-only grant so api_runtime can call pgTAP functions. Rolled back below.
GRANT USAGE ON SCHEMA extensions TO api_runtime;

SET LOCAL ROLE api_runtime;

SELECT is(
  private.user_id_for_firebase_uid('firebase-u-con'),
  '10000000-0000-4000-8000-000000000001'::uuid,
  'api_runtime maps a known Firebase UID to the internal user_id'
);

SELECT ok(
  private.user_id_for_firebase_uid('firebase-does-not-exist') IS NULL,
  'unknown Firebase UID returns null'
);

RESET ROLE;
SET LOCAL ROLE anon;

SELECT throws_ok(
  $$SELECT private.user_id_for_firebase_uid('firebase-u-con')$$,
  '42501',
  NULL,
  'anon cannot call the Firebase UID lookup helper'
);

RESET ROLE;
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT private.user_id_for_firebase_uid('firebase-u-con')$$,
  '42501',
  NULL,
  'authenticated cannot call the Firebase UID lookup helper'
);

RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
