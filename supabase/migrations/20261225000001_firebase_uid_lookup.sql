-- Task 4: map a verified Firebase UID to the internal users.user_id.
-- api_runtime cannot read users before app.user_id is set, so this narrow
-- SECURITY DEFINER helper returns only the UUID for a Firebase UID.

BEGIN;

CREATE OR REPLACE FUNCTION private.user_id_for_firebase_uid(p_firebase_uid text)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT u.user_id
  FROM public.users AS u
  WHERE u.firebase_uid = p_firebase_uid
  LIMIT 1;
$$;

REVOKE ALL ON FUNCTION private.user_id_for_firebase_uid(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.user_id_for_firebase_uid(text) TO api_runtime;

COMMIT;
