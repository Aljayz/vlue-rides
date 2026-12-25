-- Local test fixtures for Milestone 1 constraint, RLS, and API tests.
-- Dev and test only.
-- Do not run this file against staging or production.
--
-- Aliases:
--   Users:        U_CON, U_DRV, U_DRV2, U_SUSP, U_MULTI, U_OWNER, U_MGR, U_CASH,
--                 U_MGR3, U_ORG, U_EMP, U_KYC, U_SUP, U_SA
--   Tenants:      M1 (S1, S2), M2 (S3), O1 (C1, C2), O2 (C3)
--   Assignments:  A_CON, A_DRV, A_DRV2, A_SUSP, A_MULTI_CON, A_MULTI_DRV,
--                 A_OWNER, A_MGR, A_CASH, A_MGR3, A_ORG, A_EMP, A_KYC, A_SUP, A_SA
--   Driver rows:  U_DRV, U_DRV2, U_SUSP, U_MULTI
--
-- Fixed ID prefixes:
--   users 10000000-...  role_assignments 20000000-...  merchants 30000000-...
--   stores 40000000-...  organizations 50000000-...  cost_centers 60000000-...
-- Totals: 14 users, 15 assignments, 4 driver profiles, 2 merchants, 3 stores,
--         2 organizations, 3 cost centers.

-- Users (14)
INSERT INTO public.users (user_id, firebase_uid, phone, email, full_name, phone_verified_at, email_verified_at, status) VALUES
  ('10000000-0000-4000-8000-000000000001', 'firebase-u-con',   '+639170000001', NULL,                    'Consumer One',        now(), NULL,  'active'), -- U_CON
  ('10000000-0000-4000-8000-000000000002', 'firebase-u-drv',   '+639170000002', NULL,                    'Driver One',          now(), NULL,  'active'), -- U_DRV
  ('10000000-0000-4000-8000-000000000003', 'firebase-u-drv2',  '+639170000003', NULL,                    'Driver Two',          now(), NULL,  'active'), -- U_DRV2
  ('10000000-0000-4000-8000-000000000004', 'firebase-u-susp',  '+639170000004', NULL,                    'Suspended Driver',    now(), NULL,  'active'), -- U_SUSP
  ('10000000-0000-4000-8000-000000000005', 'firebase-u-multi', '+639170000005', NULL,                    'Multi Role',          now(), NULL,  'active'), -- U_MULTI
  ('10000000-0000-4000-8000-000000000006', 'firebase-u-owner', '+639170000006', NULL,                    'Merchant Owner',      now(), NULL,  'active'), -- U_OWNER
  ('10000000-0000-4000-8000-000000000007', 'firebase-u-mgr',   '+639170000007', NULL,                    'Store Manager',       now(), NULL,  'active'), -- U_MGR
  ('10000000-0000-4000-8000-000000000008', 'firebase-u-cash',  '+639170000008', NULL,                    'Store Cashier',       now(), NULL,  'active'), -- U_CASH
  ('10000000-0000-4000-8000-000000000009', 'firebase-u-mgr3',  '+639170000009', NULL,                    'Other Store Manager', now(), NULL,  'active'), -- U_MGR3
  ('10000000-0000-4000-8000-000000000010', 'firebase-u-org',   '+639170000010', NULL,                    'Org Admin',           now(), NULL,  'active'), -- U_ORG
  ('10000000-0000-4000-8000-000000000011', 'firebase-u-emp',   '+639170000011', NULL,                    'Org Employee',        now(), NULL,  'active'), -- U_EMP
  ('10000000-0000-4000-8000-000000000012', 'firebase-u-kyc',   '+639170000012', 'kyc@example.test',      'KYC Reviewer',        now(), now(), 'active'), -- U_KYC
  ('10000000-0000-4000-8000-000000000013', 'firebase-u-sup',   '+639170000013', 'support@example.test',  'Support Agent',       now(), now(), 'active'), -- U_SUP
  ('10000000-0000-4000-8000-000000000014', 'firebase-u-sa',    NULL,            'superadmin@example.test','Super Admin',        NULL,  now(), 'active'); -- U_SA

-- Merchants (2)
INSERT INTO public.merchants (merchant_id, legal_name, display_name, tin, status, approved_by, approved_at) VALUES
  ('30000000-0000-4000-8000-000000000001', 'Merchant One Corp', 'Merchant One', '100-000-000-001', 'approved', '10000000-0000-4000-8000-000000000014', now()), -- M1
  ('30000000-0000-4000-8000-000000000002', 'Merchant Two Corp', 'Merchant Two', '100-000-000-002', 'approved', '10000000-0000-4000-8000-000000000014', now()); -- M2

-- Stores (3)
INSERT INTO public.merchant_stores (store_id, merchant_id, name, phone, address_line, status, is_accepting_orders) VALUES
  ('40000000-0000-4000-8000-000000000001', '30000000-0000-4000-8000-000000000001', 'Store One',   '+639180000001', 'Poblacion, Trento',        'active', true),  -- S1 in M1
  ('40000000-0000-4000-8000-000000000002', '30000000-0000-4000-8000-000000000001', 'Store Two',   '+639180000002', 'Poblacion, Bunawan',       'active', true),  -- S2 in M1
  ('40000000-0000-4000-8000-000000000003', '30000000-0000-4000-8000-000000000002', 'Store Three', '+639180000003', 'Poblacion, Santa Josefa',  'active', false); -- S3 in M2

-- Organizations (2)
INSERT INTO public.organizations (organization_id, name, legal_name, tin, billing_email, billing_address, status, created_by) VALUES
  ('50000000-0000-4000-8000-000000000001', 'Org One', 'Org One Inc', '200-000-000-001', 'billing@org1.test', 'Trento, Agusan del Sur',       'approved', '10000000-0000-4000-8000-000000000010'), -- O1
  ('50000000-0000-4000-8000-000000000002', 'Org Two', 'Org Two Inc', '200-000-000-002', 'billing@org2.test', 'Loreto, Agusan del Sur',       'approved', '10000000-0000-4000-8000-000000000014'); -- O2

-- Cost centers (3)
INSERT INTO public.organization_cost_centers (cost_center_id, organization_id, code, name, monthly_limit_centavos) VALUES
  ('60000000-0000-4000-8000-000000000001', '50000000-0000-4000-8000-000000000001', 'CC-1', 'Cost Center One',   500000), -- C1 in O1
  ('60000000-0000-4000-8000-000000000002', '50000000-0000-4000-8000-000000000001', 'CC-2', 'Cost Center Two',   100000), -- C2 in O1
  ('60000000-0000-4000-8000-000000000003', '50000000-0000-4000-8000-000000000002', 'CC-3', 'Cost Center Three', NULL);   -- C3 in O2

-- Role assignments (15)
INSERT INTO public.role_assignments (assignment_id, user_id, role, sub_role, merchant_id, store_id, organization_id, cost_center_id, spending_limit_centavos, status, status_reason, approved_by, approved_at) VALUES
  -- U_CON: approved consumer (system auto-approval, approved_by null)
  ('20000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001', 'consumer', NULL, NULL, NULL, NULL, NULL, NULL, 'approved', NULL, NULL, now()), -- A_CON
  -- Drivers: U_DRV, U_DRV2 approved; U_SUSP suspended; U_MULTI approved
  ('20000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000002', 'driver_partner', NULL, NULL, NULL, NULL, NULL, NULL, 'approved', NULL, '10000000-0000-4000-8000-000000000014', now()), -- A_DRV
  ('20000000-0000-4000-8000-000000000003', '10000000-0000-4000-8000-000000000003', 'driver_partner', NULL, NULL, NULL, NULL, NULL, NULL, 'approved', NULL, '10000000-0000-4000-8000-000000000014', now()), -- A_DRV2
  ('20000000-0000-4000-8000-000000000004', '10000000-0000-4000-8000-000000000004', 'driver_partner', NULL, NULL, NULL, NULL, NULL, NULL, 'suspended', 'Documents under review', '10000000-0000-4000-8000-000000000014', now()), -- A_SUSP
  ('20000000-0000-4000-8000-000000000005', '10000000-0000-4000-8000-000000000005', 'consumer', NULL, NULL, NULL, NULL, NULL, NULL, 'approved', NULL, NULL, now()), -- A_MULTI_CON
  ('20000000-0000-4000-8000-000000000006', '10000000-0000-4000-8000-000000000005', 'driver_partner', NULL, NULL, NULL, NULL, NULL, NULL, 'approved', NULL, '10000000-0000-4000-8000-000000000014', now()), -- A_MULTI_DRV
  -- Merchant staff: owner of M1, manager and cashier of S1 in M1, manager of S3 in M2
  ('20000000-0000-4000-8000-000000000007', '10000000-0000-4000-8000-000000000006', 'merchant_staff', 'owner', '30000000-0000-4000-8000-000000000001', NULL, NULL, NULL, NULL, 'approved', NULL, '10000000-0000-4000-8000-000000000014', now()), -- A_OWNER
  ('20000000-0000-4000-8000-000000000008', '10000000-0000-4000-8000-000000000007', 'merchant_staff', 'manager', '30000000-0000-4000-8000-000000000001', '40000000-0000-4000-8000-000000000001', NULL, NULL, NULL, 'approved', NULL, '10000000-0000-4000-8000-000000000014', now()), -- A_MGR
  ('20000000-0000-4000-8000-000000000009', '10000000-0000-4000-8000-000000000008', 'merchant_staff', 'cashier', '30000000-0000-4000-8000-000000000001', '40000000-0000-4000-8000-000000000001', NULL, NULL, NULL, 'approved', NULL, '10000000-0000-4000-8000-000000000014', now()), -- A_CASH
  ('20000000-0000-4000-8000-000000000010', '10000000-0000-4000-8000-000000000009', 'merchant_staff', 'manager', '30000000-0000-4000-8000-000000000002', '40000000-0000-4000-8000-000000000003', NULL, NULL, NULL, 'approved', NULL, '10000000-0000-4000-8000-000000000014', now()), -- A_MGR3
  -- Enterprise members: org_admin of O1, employee of O1 with cost center C1
  ('20000000-0000-4000-8000-000000000011', '10000000-0000-4000-8000-000000000010', 'enterprise_member', 'org_admin', NULL, NULL, '50000000-0000-4000-8000-000000000001', NULL, NULL, 'approved', NULL, '10000000-0000-4000-8000-000000000014', now()), -- A_ORG
  ('20000000-0000-4000-8000-000000000012', '10000000-0000-4000-8000-000000000011', 'enterprise_member', 'employee', NULL, NULL, '50000000-0000-4000-8000-000000000001', '60000000-0000-4000-8000-000000000001', 50000, 'approved', NULL, '10000000-0000-4000-8000-000000000014', now()), -- A_EMP
  -- Admins: one sub-role each
  ('20000000-0000-4000-8000-000000000013', '10000000-0000-4000-8000-000000000012', 'admin', 'kyc_reviewer', NULL, NULL, NULL, NULL, NULL, 'approved', NULL, '10000000-0000-4000-8000-000000000014', now()), -- A_KYC
  ('20000000-0000-4000-8000-000000000014', '10000000-0000-4000-8000-000000000013', 'admin', 'support_agent', NULL, NULL, NULL, NULL, NULL, 'approved', NULL, '10000000-0000-4000-8000-000000000014', now()), -- A_SUP
  ('20000000-0000-4000-8000-000000000015', '10000000-0000-4000-8000-000000000014', 'admin', 'super_admin', NULL, NULL, NULL, NULL, NULL, 'approved', NULL, NULL, now()); -- A_SA

-- Driver profiles (4)
INSERT INTO public.driver_profiles (user_id, assigned_municipality, vehicle_type, plate_no, capabilities) VALUES
  ('10000000-0000-4000-8000-000000000002', 'Trento',       'motorcycle', 'ABC-1234', ARRAY['parcel_express']), -- U_DRV
  ('10000000-0000-4000-8000-000000000003', 'Bunawan',      'motorcycle', 'DEF-5678', ARRAY['parcel_express']), -- U_DRV2
  ('10000000-0000-4000-8000-000000000004', 'Santa Josefa', 'motorcycle', 'GHI-9012', ARRAY['parcel_express']), -- U_SUSP
  ('10000000-0000-4000-8000-000000000005', 'Loreto',       'motorcycle', 'JKL-3456', ARRAY['parcel_express']); -- U_MULTI
