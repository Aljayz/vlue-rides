-- Task 2: identity, tenant, role, driver, and audit tables.
-- Constraints, indexes, updated_at triggers, RLS enabled with default deny,
-- and the api_runtime login role with SELECT only (until policies arrive).

BEGIN;

-- ===========================================================================
-- API role
-- ===========================================================================

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'api_runtime') THEN
    EXECUTE 'CREATE ROLE api_runtime LOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE';
  END IF;

  -- Lets the migration owner (postgres) switch to api_runtime in pgTAP tests.
  -- On hosted projects where postgres cannot administer the role, skip it:
  -- scripts/create-api-role.sql grants this when run by the role owner.
  BEGIN
    EXECUTE 'GRANT api_runtime TO postgres WITH SET TRUE';
  EXCEPTION
    WHEN insufficient_privilege THEN
      NULL;
  END;
END
$$;

-- ===========================================================================
-- Private helper schema and updated_at trigger function
-- ===========================================================================

CREATE SCHEMA IF NOT EXISTS private;

REVOKE ALL ON SCHEMA private FROM PUBLIC;
REVOKE ALL ON SCHEMA private FROM anon, authenticated;
GRANT USAGE ON SCHEMA private TO api_runtime;

CREATE OR REPLACE FUNCTION private.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.set_updated_at() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.set_updated_at() TO api_runtime;

-- ===========================================================================
-- Tables
-- ===========================================================================

CREATE TABLE public.users (
  user_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  firebase_uid text NOT NULL UNIQUE,
  phone text UNIQUE,
  email text UNIQUE,
  full_name text,
  photo_object_key text,
  phone_verified_at timestamptz,
  email_verified_at timestamptz,
  status text NOT NULL DEFAULT 'active'
    CONSTRAINT users_status_check CHECK (status IN ('active', 'suspended', 'deleted')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT users_phone_or_email_required CHECK (phone IS NOT NULL OR email IS NOT NULL)
);

CREATE UNIQUE INDEX users_email_lower_key ON public.users (lower(email))
  WHERE email IS NOT NULL;

CREATE TABLE public.merchants (
  merchant_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  legal_name text NOT NULL,
  display_name text,
  tin text,
  status text NOT NULL DEFAULT 'pending'
    CONSTRAINT merchants_status_check CHECK (status IN ('pending', 'approved', 'suspended', 'closed')),
  approved_by uuid REFERENCES public.users (user_id),
  approved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX merchants_approved_by_idx ON public.merchants (approved_by);

CREATE TABLE public.merchant_stores (
  store_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id uuid NOT NULL REFERENCES public.merchants (merchant_id),
  name text NOT NULL,
  phone text,
  address_line text,
  zone_id uuid, -- FK to zones_barangays added in Task 11
  operating_hours jsonb,
  status text NOT NULL DEFAULT 'active'
    CONSTRAINT merchant_stores_status_check CHECK (status IN ('active', 'closed', 'suspended')),
  is_accepting_orders boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT merchant_stores_store_merchant_key UNIQUE (store_id, merchant_id)
);

CREATE INDEX merchant_stores_merchant_id_idx ON public.merchant_stores (merchant_id);

CREATE TABLE public.organizations (
  organization_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  legal_name text,
  tin text,
  billing_email text,
  billing_address text,
  status text NOT NULL DEFAULT 'pending'
    CONSTRAINT organizations_status_check CHECK (status IN ('pending', 'approved', 'suspended', 'closed')),
  created_by uuid REFERENCES public.users (user_id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX organizations_created_by_idx ON public.organizations (created_by);

CREATE TABLE public.organization_cost_centers (
  cost_center_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.organizations (organization_id),
  code text NOT NULL,
  name text NOT NULL,
  monthly_limit_centavos bigint
    CONSTRAINT organization_cost_centers_monthly_limit_check CHECK (monthly_limit_centavos >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT organization_cost_centers_org_code_key UNIQUE (organization_id, code),
  CONSTRAINT organization_cost_centers_center_org_key UNIQUE (cost_center_id, organization_id)
);

CREATE TABLE public.role_assignments (
  assignment_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.users (user_id),
  role text NOT NULL,
  sub_role text,
  merchant_id uuid REFERENCES public.merchants (merchant_id),
  store_id uuid,
  organization_id uuid REFERENCES public.organizations (organization_id),
  cost_center_id uuid,
  spending_limit_centavos bigint,
  status text NOT NULL DEFAULT 'pending',
  status_reason text,
  approved_by uuid REFERENCES public.users (user_id),
  approved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT role_assignments_role_check
    CHECK (role IN ('consumer', 'driver_partner', 'merchant_staff', 'enterprise_member', 'admin')),
  CONSTRAINT role_assignments_status_check
    CHECK (status IN ('pending', 'approved', 'suspended', 'revoked')),
  CONSTRAINT role_assignments_sub_role_shape CHECK (
    (role IN ('consumer', 'driver_partner') AND sub_role IS NULL)
    OR (role = 'admin' AND sub_role IS NOT NULL
      AND sub_role IN ('super_admin', 'kyc_reviewer', 'support_agent'))
    OR (role = 'merchant_staff' AND sub_role IS NOT NULL
      AND sub_role IN ('owner', 'manager', 'cashier'))
    OR (role = 'enterprise_member' AND sub_role IS NOT NULL
      AND sub_role IN ('org_admin', 'employee'))
  ),
  CONSTRAINT role_assignments_tenant_shape CHECK (
    (role IN ('consumer', 'driver_partner', 'admin')
      AND merchant_id IS NULL
      AND store_id IS NULL
      AND organization_id IS NULL
      AND cost_center_id IS NULL
      AND spending_limit_centavos IS NULL)
    OR (role = 'merchant_staff'
      AND sub_role IS NOT NULL
      AND merchant_id IS NOT NULL
      AND organization_id IS NULL
      AND cost_center_id IS NULL
      AND spending_limit_centavos IS NULL
      AND ((sub_role = 'owner' AND store_id IS NULL)
        OR (sub_role IN ('manager', 'cashier') AND store_id IS NOT NULL)))
    OR (role = 'enterprise_member'
      AND sub_role IS NOT NULL
      AND organization_id IS NOT NULL
      AND merchant_id IS NULL
      AND store_id IS NULL
      AND ((sub_role = 'org_admin'
          AND cost_center_id IS NULL
          AND spending_limit_centavos IS NULL)
        OR (sub_role = 'employee'
          AND (spending_limit_centavos IS NULL OR spending_limit_centavos >= 0))))
  ),
  CONSTRAINT role_assignments_approved_at_required
    CHECK (status <> 'approved' OR approved_at IS NOT NULL),
  CONSTRAINT role_assignments_status_reason_required CHECK (
    status NOT IN ('suspended', 'revoked')
    OR (status_reason IS NOT NULL AND btrim(status_reason) <> '')
  ),
  CONSTRAINT role_assignments_store_merchant_fkey
    FOREIGN KEY (store_id, merchant_id)
    REFERENCES public.merchant_stores (store_id, merchant_id),
  CONSTRAINT role_assignments_cost_center_org_fkey
    FOREIGN KEY (cost_center_id, organization_id)
    REFERENCES public.organization_cost_centers (cost_center_id, organization_id)
);

CREATE INDEX role_assignments_user_id_idx ON public.role_assignments (user_id);
CREATE INDEX role_assignments_merchant_id_idx ON public.role_assignments (merchant_id);
CREATE INDEX role_assignments_store_id_idx ON public.role_assignments (store_id);
CREATE INDEX role_assignments_organization_id_idx ON public.role_assignments (organization_id);
CREATE INDEX role_assignments_cost_center_id_idx ON public.role_assignments (cost_center_id);
CREATE INDEX role_assignments_approved_by_idx ON public.role_assignments (approved_by);

CREATE UNIQUE INDEX role_assignments_active_consumer_key
  ON public.role_assignments (user_id)
  WHERE role = 'consumer' AND status <> 'revoked';

CREATE UNIQUE INDEX role_assignments_active_driver_key
  ON public.role_assignments (user_id)
  WHERE role = 'driver_partner' AND status <> 'revoked';

CREATE UNIQUE INDEX role_assignments_active_admin_key
  ON public.role_assignments (user_id)
  WHERE role = 'admin' AND status <> 'revoked';

CREATE UNIQUE INDEX role_assignments_active_owner_key
  ON public.role_assignments (user_id, merchant_id)
  WHERE role = 'merchant_staff' AND sub_role = 'owner' AND status <> 'revoked';

CREATE UNIQUE INDEX role_assignments_active_store_staff_key
  ON public.role_assignments (user_id, store_id)
  WHERE role = 'merchant_staff' AND sub_role IN ('manager', 'cashier') AND status <> 'revoked';

CREATE UNIQUE INDEX role_assignments_active_org_member_key
  ON public.role_assignments (user_id, organization_id)
  WHERE role = 'enterprise_member' AND status <> 'revoked';

CREATE TABLE public.driver_profiles (
  user_id uuid PRIMARY KEY REFERENCES public.users (user_id),
  assigned_municipality text
    CONSTRAINT driver_profiles_municipality_check CHECK (
      assigned_municipality IS NULL
      OR assigned_municipality IN ('Trento', 'Bunawan', 'Santa Josefa', 'Loreto')
    ),
  vehicle_type text,
  plate_no text,
  capabilities text[] NOT NULL DEFAULT ARRAY['parcel_express']::text[]
    CONSTRAINT driver_profiles_capabilities_check CHECK (
      cardinality(capabilities) > 0
      AND capabilities <@ ARRAY['parcel_express']::text[]
      AND array_position(capabilities, NULL) IS NULL
    ),
  kyc_document_keys jsonb,
  is_online boolean NOT NULL DEFAULT false,
  last_lat numeric(9, 6)
    CONSTRAINT driver_profiles_last_lat_check CHECK (last_lat IS NULL OR last_lat BETWEEN -90 AND 90),
  last_lng numeric(9, 6)
    CONSTRAINT driver_profiles_last_lng_check CHECK (last_lng IS NULL OR last_lng BETWEEN -180 AND 180),
  last_location_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.audit_logs (
  audit_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  occurred_at timestamptz NOT NULL DEFAULT now(),
  actor_user_id uuid REFERENCES public.users (user_id),
  actor_role text,
  actor_sub_role text,
  assignment_id uuid,
  scope_type text,
  scope_id uuid,
  action text NOT NULL,
  target_type text,
  target_id uuid,
  old_values jsonb,
  new_values jsonb,
  request_id uuid
);

CREATE INDEX audit_logs_target_idx ON public.audit_logs (target_type, target_id);
CREATE INDEX audit_logs_actor_idx ON public.audit_logs (actor_user_id, occurred_at);
CREATE INDEX audit_logs_action_idx ON public.audit_logs (action, occurred_at);

-- ===========================================================================
-- updated_at triggers
-- ===========================================================================

CREATE TRIGGER users_set_updated_at
  BEFORE UPDATE ON public.users
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

CREATE TRIGGER merchants_set_updated_at
  BEFORE UPDATE ON public.merchants
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

CREATE TRIGGER merchant_stores_set_updated_at
  BEFORE UPDATE ON public.merchant_stores
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

CREATE TRIGGER organizations_set_updated_at
  BEFORE UPDATE ON public.organizations
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

CREATE TRIGGER organization_cost_centers_set_updated_at
  BEFORE UPDATE ON public.organization_cost_centers
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

CREATE TRIGGER role_assignments_set_updated_at
  BEFORE UPDATE ON public.role_assignments
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

CREATE TRIGGER driver_profiles_set_updated_at
  BEFORE UPDATE ON public.driver_profiles
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

-- ===========================================================================
-- Row-level security (default deny: no policies yet) and grants
-- ===========================================================================

GRANT USAGE ON SCHEMA public TO api_runtime;

ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.users FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.users TO api_runtime;

ALTER TABLE public.merchants ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.merchants FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.merchants TO api_runtime;

ALTER TABLE public.merchant_stores ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.merchant_stores FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.merchant_stores TO api_runtime;

ALTER TABLE public.organizations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.organizations FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.organizations TO api_runtime;

ALTER TABLE public.organization_cost_centers ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.organization_cost_centers FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.organization_cost_centers TO api_runtime;

ALTER TABLE public.role_assignments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.role_assignments FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.role_assignments TO api_runtime;

ALTER TABLE public.driver_profiles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.driver_profiles FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.driver_profiles TO api_runtime;

ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.audit_logs FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.audit_logs TO api_runtime;
REVOKE ALL ON SEQUENCE public.audit_logs_audit_id_seq FROM PUBLIC, anon, authenticated;

COMMIT;
