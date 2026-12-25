-- Task 3: assignment-derived RLS helpers, row policies, and append-only audit log.
-- Helpers read only transaction-local app.user_id and app.assignment_id.
-- Role, sub-role, and tenant values always come from the matching approved
-- role_assignments row, never from client-controlled settings.

BEGIN;

-- ===========================================================================
-- Private helper schema
-- ===========================================================================

CREATE SCHEMA IF NOT EXISTS private;

REVOKE ALL ON SCHEMA private FROM PUBLIC;
REVOKE ALL ON SCHEMA private FROM anon, authenticated;
GRANT USAGE ON SCHEMA private TO api_runtime;

-- ===========================================================================
-- Helper functions (SECURITY DEFINER so RLS policies can read the assignment
-- row without recursing through role_assignments policies)
-- ===========================================================================

CREATE OR REPLACE FUNCTION private.actor_user_id()
RETURNS uuid
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user text;
BEGIN
  v_user := current_setting('app.user_id', true);
  IF v_user IS NULL OR btrim(v_user) = '' THEN
    RETURN NULL;
  END IF;
  RETURN v_user::uuid;
EXCEPTION
  WHEN invalid_text_representation THEN
    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION private.active_assignment()
RETURNS SETOF public.role_assignments
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
  v_assignment text;
  v_assignment_id uuid;
BEGIN
  v_user_id := private.actor_user_id();
  IF v_user_id IS NULL THEN
    RETURN;
  END IF;

  v_assignment := current_setting('app.assignment_id', true);
  IF v_assignment IS NULL OR btrim(v_assignment) = '' THEN
    RETURN;
  END IF;

  BEGIN
    v_assignment_id := v_assignment::uuid;
  EXCEPTION
    WHEN invalid_text_representation THEN
      RETURN;
  END;

  RETURN QUERY
    SELECT ra.*
    FROM public.role_assignments AS ra
    WHERE ra.assignment_id = v_assignment_id
      AND ra.user_id = v_user_id
      AND ra.status = 'approved';
END;
$$;

CREATE OR REPLACE FUNCTION private.actor_role()
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT ra.role FROM private.active_assignment() AS ra LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION private.actor_sub_role()
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT ra.sub_role FROM private.active_assignment() AS ra LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION private.actor_merchant_id()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT ra.merchant_id FROM private.active_assignment() AS ra LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION private.actor_store_id()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT ra.store_id FROM private.active_assignment() AS ra LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION private.actor_org_id()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT ra.organization_id FROM private.active_assignment() AS ra LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION private.actor_cost_center()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT ra.cost_center_id FROM private.active_assignment() AS ra LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION private.is_super_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM private.active_assignment() AS ra
    WHERE ra.role = 'admin'
      AND ra.sub_role = 'super_admin'
  );
$$;

REVOKE ALL ON FUNCTION private.actor_user_id() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.active_assignment() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.actor_role() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.actor_sub_role() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.actor_merchant_id() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.actor_store_id() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.actor_org_id() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.actor_cost_center() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.is_super_admin() FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION private.actor_user_id() TO api_runtime;
GRANT EXECUTE ON FUNCTION private.active_assignment() TO api_runtime;
GRANT EXECUTE ON FUNCTION private.actor_role() TO api_runtime;
GRANT EXECUTE ON FUNCTION private.actor_sub_role() TO api_runtime;
GRANT EXECUTE ON FUNCTION private.actor_merchant_id() TO api_runtime;
GRANT EXECUTE ON FUNCTION private.actor_store_id() TO api_runtime;
GRANT EXECUTE ON FUNCTION private.actor_org_id() TO api_runtime;
GRANT EXECUTE ON FUNCTION private.actor_cost_center() TO api_runtime;
GRANT EXECUTE ON FUNCTION private.is_super_admin() TO api_runtime;

-- ===========================================================================
-- Row-level security policies (design section 7.4)
-- ===========================================================================

-- users: own row, or super_admin sees all.
CREATE POLICY users_select_own_or_super_admin
  ON public.users
  FOR SELECT
  TO api_runtime
  USING (user_id = private.actor_user_id() OR private.is_super_admin());

-- role_assignments: own non-revoked rows, org admin own organization rows,
-- merchant owner staff rows of own merchant, kyc_reviewer driver assignments,
-- super_admin all.
CREATE POLICY role_assignments_select
  ON public.role_assignments
  FOR SELECT
  TO api_runtime
  USING (
    private.is_super_admin()
    OR (user_id = private.actor_user_id() AND status <> 'revoked')
    OR (
      private.actor_role() = 'enterprise_member'
      AND private.actor_sub_role() = 'org_admin'
      AND organization_id = private.actor_org_id()
    )
    OR (
      private.actor_role() = 'merchant_staff'
      AND private.actor_sub_role() = 'owner'
      AND merchant_id = private.actor_merchant_id()
    )
    OR (
      private.actor_role() = 'admin'
      AND private.actor_sub_role() = 'kyc_reviewer'
      AND role = 'driver_partner'
    )
  );

-- driver_profiles: own row when active assignment is driver_partner,
-- kyc_reviewer all, super_admin all.
CREATE POLICY driver_profiles_select
  ON public.driver_profiles
  FOR SELECT
  TO api_runtime
  USING (
    private.is_super_admin()
    OR (private.actor_role() = 'driver_partner' AND user_id = private.actor_user_id())
    OR (private.actor_role() = 'admin' AND private.actor_sub_role() = 'kyc_reviewer')
  );

-- merchants: owner, manager, and cashier see their merchant; super_admin all.
CREATE POLICY merchants_select
  ON public.merchants
  FOR SELECT
  TO api_runtime
  USING (
    private.is_super_admin()
    OR (
      private.actor_role() = 'merchant_staff'
      AND merchant_id = private.actor_merchant_id()
    )
  );

-- merchant_stores: owner sees all stores of own merchant; manager and cashier
-- see only their assigned store; super_admin all.
CREATE POLICY merchant_stores_select
  ON public.merchant_stores
  FOR SELECT
  TO api_runtime
  USING (
    private.is_super_admin()
    OR (
      private.actor_role() = 'merchant_staff'
      AND (
        (private.actor_sub_role() = 'owner' AND merchant_id = private.actor_merchant_id())
        OR (
          private.actor_sub_role() IN ('manager', 'cashier')
          AND store_id = private.actor_store_id()
        )
      )
    )
  );

-- organizations: org_admin and employee see their organization; super_admin all.
CREATE POLICY organizations_select
  ON public.organizations
  FOR SELECT
  TO api_runtime
  USING (
    private.is_super_admin()
    OR (
      private.actor_role() = 'enterprise_member'
      AND organization_id = private.actor_org_id()
    )
  );

-- organization_cost_centers: org_admin sees all cost centers of own
-- organization; employee sees only own cost center; super_admin all.
CREATE POLICY organization_cost_centers_select
  ON public.organization_cost_centers
  FOR SELECT
  TO api_runtime
  USING (
    private.is_super_admin()
    OR (
      private.actor_role() = 'enterprise_member'
      AND (
        (private.actor_sub_role() = 'org_admin' AND organization_id = private.actor_org_id())
        OR (
          private.actor_sub_role() = 'employee'
          AND cost_center_id = private.actor_cost_center()
        )
      )
    )
  );

-- audit_logs: only super_admin reads; the API inserts rows for the matching
-- actor. No UPDATE or DELETE policies exist.
CREATE POLICY audit_logs_select_super_admin
  ON public.audit_logs
  FOR SELECT
  TO api_runtime
  USING (private.is_super_admin());

CREATE POLICY audit_logs_insert_own_actor
  ON public.audit_logs
  FOR INSERT
  TO api_runtime
  WITH CHECK (actor_user_id = private.actor_user_id());

-- ===========================================================================
-- Audit log grants: append-only, no UPDATE or DELETE for any role
-- ===========================================================================

REVOKE ALL ON TABLE public.audit_logs FROM PUBLIC, anon, authenticated, service_role;
REVOKE UPDATE, DELETE, TRUNCATE ON TABLE public.audit_logs FROM postgres;
REVOKE ALL ON SEQUENCE public.audit_logs_audit_id_seq
  FROM PUBLIC, anon, authenticated, service_role;

GRANT SELECT, INSERT ON TABLE public.audit_logs TO api_runtime;

COMMIT;
