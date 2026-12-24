# Milestone 1 and Walking Skeleton Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver a verified walking skeleton (one account reaches the staging API, database, and audit log through strict row rules; admin portal and landing page deploy) and the Milestone 1 foundation: full role and tenant schema, private file storage, the 54-barangay seed, and phone OTP sign-in on a live staging stack.

**Architecture:** One npm-workspace repo holds an Expo app (consumer and driver roles), a React admin portal, an Astro landing page, and shared TypeScript packages. Supabase Edge Functions form the API layer. Every route verifies the Firebase token, resolves the active role assignment (`X-Context-Id`), and runs database work in one transaction. RLS policies resolve role and tenant from the approved assignment row in the database, never from client input. Private storage buckets are reached only through short-lived signed URLs made by the API.

**Tech Stack:** Node LTS (24), npm workspaces, TypeScript strict, Expo (latest stable SDK) + Expo Router, React + Vite, Astro, Supabase (Postgres, Edge Functions, Storage), Firebase Auth, Semaphore SMS, Vitest, pgTAP, Cloudflare Pages.

**Specs:**
- Design: `docs/superpowers/specs/2026-12-24-regional-courier-platform-design.md`
- Setup: `docs/superpowers/specs/2026-12-24-pre-development-architecture-and-setup-plan.md`
- Schema proposal: role schema review, 2026-12-24. Refinements kept here: one admin sub-role per user; `approved` requires `approved_at`; `approved_by` is null for system auto-approval; RLS derives role and tenant from the approved assignment row.

## Global Constraints

- Version 1 is parcel-only. Merchant and enterprise tables exist; no screens.
- Money is integer centavos.
- All client traffic goes through API routes in the `v1-*` Edge Functions. Only `services/` and `packages/server` may import vendor SDKs.
- Firebase Auth is the only identity source. Do not use Firebase Phone Auth, Cloud Functions, or Cloud Storage (Spark plan limits). No production email/password sign-in for customers or drivers; the temporary skeleton sign-in is removed in Task 13.
- Every table has RLS enabled. The API connects as `api_runtime` (NOSUPERUSER, NOBYPASSRLS). Migrations run as the owner role.
- The API sets transaction-local `app.user_id` and `app.assignment_id` only. RLS helpers derive role, sub-role, and tenant columns from the matching approved `role_assignments` row. Raw role or tenant values from the client or GUCs are never trusted.
- All writes go through the API with shared Zod validation.
- No hard deletes for assignments, money, or audit rows: assignments go to `suspended` or `revoked`, users are soft-deleted.
- Audit rows are written in the same transaction as the change. No role may update or delete `audit_logs`. Only `super_admin` may read it.
- Storage buckets are private. Store relative object keys only. Never use Storage image transforms.
- Limits copied from the spec: client timeout 10 seconds; OTP 6 digits, 5-minute expiry, one active code per phone, 3 requests per 15 minutes per phone, hourly IP cap, 5 tries per code; upload URL 300 seconds; download URL 600 seconds; POD photo at most 300 KB and 1280 px on the long edge (enforced from Milestone 2).
- No in-app map. Booking needs a live connection. Tracking is FCM push plus a 15-second poll while the screen is visible; no Realtime subscriptions in v1.
- Node in `.nvmrc` = `24`. TypeScript strict everywhere.
- Secrets never start with `EXPO_PUBLIC_` and never enter git.
- Milestone 1 is weeks 1–4. Tasks 1–9 finish the walking skeleton before Task 10 starts.

## Review Focus

- A valid Firebase token belongs to a soft-deleted or suspended user: `me` and `context-switch` must return 403 and reveal no data. Tests in Task 4.
- An assignment is suspended after the context list loads, or a client forges a user and assignment pair: the schema check returns zero rows and the API returns 403. Tests in Tasks 3 and 4.
- A file request carries a key with `..`, a leading slash, or another driver's prefix: the key builder rejects it or rebuilds it, never signs it. Tests in Task 10.
- Two verify calls use the same valid OTP code at the same moment: exactly one succeeds and the other gets 401. Test in Task 12.
- The zones seed runs twice with one changed coordinate and one unknown municipality row: count stays 54, the coordinate updates, and the unknown row is rejected. Test in Task 11.

## Test Fixtures (Tasks 3 and 4)

| Alias | Assignment(s) |
|---|---|
| `U_CON` | consumer (approved) |
| `U_DRV`, `U_DRV2` | driver_partner (approved) each, with profile |
| `U_SUSP` | driver_partner (suspended), with profile |
| `U_MULTI` | consumer + driver_partner (approved), with profile |
| `U_OWNER` | merchant_staff / owner of `M1` |
| `U_MGR`, `U_CASH` | manager and cashier of store `S1` in `M1` |
| `U_MGR3` | manager of store `S3` in `M2` |
| `U_ORG` | enterprise_member / org_admin of `O1` |
| `U_EMP` | enterprise_member / employee of `O1`, cost center `C1` |
| `U_KYC`, `U_SUP`, `U_SA` | admin / `kyc_reviewer`, `support_agent`, `super_admin` |

Tenants: `M1` → stores `S1`, `S2`; `M2` → `S3`; `O1` → `C1`, `C2`; `O2` → `C3`. Totals: 14 users, 15 assignments, 4 driver profiles, 2 merchants, 3 stores, 2 organizations, 3 cost centers.

---

## Walking Skeleton (Tasks 1–9)

### Task 1: Workspace, role contracts, and permission map

**Files:**
- Create: `package.json`, `.nvmrc`, `.gitignore`, `packages/config/tsconfig.base.json`, `packages/config/eslint.config.mjs`, `packages/config/.env.example`
- Create: `packages/contracts/package.json`, `packages/contracts/src/roles.ts`, `packages/contracts/src/phone.ts`, `packages/contracts/src/errors.ts`, `packages/contracts/src/index.ts`
- Create: `packages/domain/package.json`, `packages/domain/src/permissions.ts`
- Create: `packages/contracts/src/phone.test.ts`, `packages/domain/src/permissions.test.ts`

**Interfaces:**
- Consumes: nothing.
- Produces:
  - `ROLE_NAMES = ['consumer','driver_partner','merchant_staff','enterprise_member','admin'] as const`
  - `RoleName`, `AssignmentStatus` (`pending|approved|suspended|revoked`), `AdminSubRole`
  - `PermissionAction`: `delivery.create`, `delivery.readOwn`, `delivery.readPending`, `delivery.claim`, `delivery.updateAssigned`, `delivery.readAll`, `delivery.reassign`, `delivery.cancel`, `gcash.verify`, `cod.settle`, `driver.readKyc`, `driver.approve`, `driver.suspend`, `fare.edit`, `admin.manage`, `audit.read`
  - `AUDIT_ACTIONS = ['context.switched','file.url_issued','role.approved','role.suspended','role.revoked','kyc.submitted']`
  - `normalizePhPhone(input: string): string | null` → E.164 `+639XXXXXXXXX`
  - `permissionsFor(assignment: { role; subRole: string | null; status: AssignmentStatus }): PermissionAction[]`, `can(assignment, action): boolean`
  - Error codes `UNAUTHENTICATED`, `FORBIDDEN`, `ACCOUNT_DISABLED`, `VALIDATION_ERROR`, `NOT_FOUND`, `CONFLICT`, `RATE_LIMITED`, `SMS_FAILED`, `INTERNAL`

- [ ] **Step 1: Write the failing tests**

```ts
// phone.test.ts
expect(normalizePhPhone("09171234567")).toBe("+639171234567");
expect(normalizePhPhone("+63 917 123 4567")).toBe("+639171234567");
expect(normalizePhPhone("639171234567")).toBe("+639171234567");
expect(normalizePhPhone("0917123456")).toBeNull();
expect(normalizePhPhone("091712345678")).toBeNull();
expect(normalizePhPhone("0917-abc-4567")).toBeNull();

// permissions.test.ts
// approved consumer -> ['delivery.create','delivery.readOwn']
// approved driver_partner -> ['delivery.readPending','delivery.claim','delivery.updateAssigned']
// approved admin/super_admin -> all 11 admin actions, not 'delivery.create'
// approved admin/kyc_reviewer -> ['driver.readKyc','driver.approve','driver.suspend']
// approved admin/support_agent -> ['delivery.readAll','delivery.reassign','delivery.cancel','gcash.verify','cod.settle']
// any suspended assignment -> []
// merchant_staff and enterprise_member -> []
```

- [ ] **Step 2: Run tests and verify failure**

Run: `npm test -w @courier/contracts -w @courier/domain`
Expected: FAIL (modules missing).

- [ ] **Step 3: Set up workspace and implement**

Root `package.json` defines workspaces `apps/*` and `packages/*`, scripts `typecheck`, `lint`, `test`, `build`. Add `packages/config` with strict base config and Vitest. Implement contracts and permission map. Admin actions are the 11 admin actions. Status must be `approved` to grant anything.

- [ ] **Step 4: Run tests and verify pass**

Run: `npm test -w @courier/contracts -w @courier/domain && npm run typecheck && npm run lint`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add package.json .nvmrc .gitignore packages/
git commit -m "chore: scaffold workspace with role contracts and permission map"
```

---

### Task 2: Schema tables, constraints, API role, and default-deny RLS

**Files:**
- Create: `supabase/config.toml`, `supabase/migrations/20261224000001_identity_roles_tenants.sql`, `supabase/tests/constraints.test.sql`
- Create: `scripts/create-api-role.sql`, `supabase/seed.sql` (local test data only)
- Modify: `package.json` (`db:start`, `db:reset`, `db:test`)

**Interfaces:**
- Consumes: nothing.
- Produces tables `users`, `merchants`, `merchant_stores`, `organizations`, `organization_cost_centers`, `role_assignments`, `driver_profiles`, `audit_logs`.
- Produces login role `api_runtime` (NOSUPERUSER, NOBYPASSRLS). `anon` and `authenticated` get no table privileges. RLS enabled on every table with no policies yet (default deny).

- [ ] **Step 1: Write the failing constraint tests**

`supabase/tests/constraints.test.sql` (pgTAP, runs as owner for inserts, then checks default deny as `api_runtime`):
- `23514`: admin with `merchant_id`; owner with `store_id`; consumer with `sub_role`; unknown admin `sub_role`; employee with negative spending limit; `approved` without `approved_at`; `suspended` or `revoked` without `status_reason`; driver capabilities containing `ride_hail` or empty; driver municipality outside `Trento, Bunawan, Santa Josefa, Loreto`; user with null phone and null email.
- `23503`: manager assignment with a store from another merchant; employee with a cost center from another organization; role row with a missing user.
- `23505`: second non-revoked consumer, driver, or admin for one user; second owner row for one user and merchant; second manager or cashier row for one user and store; second organization member row; duplicate `firebase_uid`, `phone`, or `email`.
- Default deny: as `api_runtime` with no context, select from each of the 8 tables returns 0 rows. `api_runtime` cannot insert, update, or delete any table in this task (`42501`).

- [ ] **Step 2: Run tests and verify failure**

Run: `npx supabase start && npx supabase db reset && npx supabase test db`
Expected: FAIL (tables and role missing).

- [ ] **Step 3: Implement the migration**

- `users`: `user_id uuid PK`, `firebase_uid text UNIQUE NOT NULL`, `phone text UNIQUE`, `email text UNIQUE`, `full_name`, `photo_object_key`, `phone_verified_at`, `email_verified_at`, `status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','suspended','deleted'))`, `created_at`, `updated_at`, `deleted_at`. Check phone or email not null; unique email on lower(email).
- `merchants`: `merchant_id uuid PK`, `legal_name NOT NULL`, `display_name`, `tin`, `status` (`pending|approved|suspended|closed`), `approved_by` FK users, `approved_at`, timestamps.
- `merchant_stores`: `store_id uuid PK`, `merchant_id NOT NULL FK`, `name`, `phone`, `address_line`, `zone_id uuid` (FK added in Task 11), `operating_hours jsonb`, `status` (`active|closed|suspended`), `is_accepting_orders boolean NOT NULL DEFAULT false`, timestamps, `UNIQUE (store_id, merchant_id)`.
- `organizations`: `organization_id uuid PK`, `name NOT NULL`, `legal_name`, `tin`, `billing_email`, `billing_address`, `status`, `created_by` FK users, timestamps.
- `organization_cost_centers`: `cost_center_id uuid PK`, `organization_id NOT NULL FK`, `code`, `name`, `monthly_limit_centavos bigint CHECK >= 0`, timestamps, `UNIQUE (organization_id, code)`, `UNIQUE (cost_center_id, organization_id)`.
- `role_assignments`: `assignment_id uuid PK`, `user_id NOT NULL FK`, `role`, `sub_role`, `merchant_id` FK, `store_id` FK, `organization_id` FK, `cost_center_id` FK, `spending_limit_centavos bigint`, `status text NOT NULL DEFAULT 'pending'`, `status_reason`, `approved_by` FK users, `approved_at`, timestamps. Shape checks per design §7.2 and §7.4. Composite FKs `(store_id, merchant_id)` → `merchant_stores` and `(cost_center_id, organization_id)` → `organization_cost_centers`. `approved` requires `approved_at`; `suspended`/`revoked` require non-blank `status_reason`. Partial unique indexes for active contexts as listed in the constraints.
- `driver_profiles`: `user_id uuid PK FK users`, `assigned_municipality`, `vehicle_type`, `plate_no`, `capabilities text[] NOT NULL DEFAULT '{parcel_express}'`, `kyc_document_keys jsonb`, `is_online boolean NOT NULL DEFAULT false`, `last_lat numeric(9,6)`, `last_lng numeric(9,6)`, `last_location_at`, timestamps. Check capabilities subset `{parcel_express}` and non-empty; lat/lng ranges.
- `audit_logs`: `audit_id bigint GENERATED ALWAYS AS IDENTITY PK`, `occurred_at timestamptz NOT NULL DEFAULT now()`, `actor_user_id uuid FK users`, `actor_role`, `actor_sub_role`, `assignment_id uuid`, `scope_type`, `scope_id uuid`, `action text NOT NULL`, `target_type`, `target_id uuid`, `old_values jsonb`, `new_values jsonb`, `request_id uuid`. Indexes `(target_type, target_id)`, `(actor_user_id, occurred_at)`, `(action, occurred_at)`.
- Add `updated_at` triggers, indexes on all foreign keys and partial unique indexes. Enable RLS on all 8 tables. Grant only `SELECT` on all 8 tables to `api_runtime` for now. `audit_logs` never gets UPDATE or DELETE grants. `supabase/seed.sql` holds the Task 3 fixture set for local use.

- [ ] **Step 4: Run tests and verify pass**

Run: `npx supabase db reset && npx supabase test db`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add supabase/ scripts/ package.json
git commit -m "feat(db): add identity, tenant, role, driver, and audit tables"
```

---

### Task 3: RLS helpers derived from the approved assignment, policies, and isolation tests

**Files:**
- Create: `supabase/migrations/20261224000002_rls_policies.sql`, `supabase/tests/rls_isolation.test.sql`, `supabase/tests/audit_log.test.sql`

**Interfaces:**
- Consumes: all tables from Task 2.
- Produces helper functions in schema `private`:
  - `private.actor_user_id() returns uuid` reads `current_setting('app.user_id', true)` and returns null when unset or malformed
  - `private.active_assignment() returns setof role_assignments` — the single row where `assignment_id = current_setting('app.assignment_id', true)::uuid`, `user_id = private.actor_user_id()`, and `status = 'approved'`
  - `private.actor_role()`, `private.actor_sub_role()`, `private.actor_merchant_id()`, `private.actor_store_id()`, `private.actor_org_id()`, `private.actor_cost_center()` — read from `active_assignment()`, return null when no approved assignment matches
  - `private.is_super_admin() returns boolean` — true only when `active_assignment()` is `role = 'admin'` and `sub_role = 'super_admin'`
  - No helper reads `app.role`, `app.sub_role`, or tenant values from client-controlled settings.
- Adds `INSERT` grant and policy for `audit_logs` to `api_runtime` with check `actor_user_id = private.actor_user_id()`.

- [ ] **Step 1: Write the failing RLS and audit tests**

`rls_isolation.test.sql` (pgTAP, runs as `api_runtime`; seeds the fixture set inside a rolled-back transaction; each block sets `app.user_id` and `app.assignment_id` with `set_config(..., true)`):
- **Default deny:** no settings → 0 rows on all 8 tables. `anon` or `authenticated` select → `42501`.
- **Forged and stale context:** user `U_DRV2` with `U_DRV`'s assignment → 0 rows everywhere; suspended `U_SUSP` assignment → 0 rows; unset `app.assignment_id` → role-owned tables return 0; setting extra `app.role = 'super_admin'` or `app.store_id = S2` settings changes nothing.
- **Users:** each user sees own row only; `U_KYC` and `U_SUP` see 0; `U_SA` sees 14.
- **Role assignments:** `U_CON` own 1; `U_OWNER` 3 (owner + `U_MGR` + `U_CASH`); `U_MGR`, `U_CASH`, `U_MGR3`, `U_EMP` own 1 each; `U_ORG` 2 (own + `U_EMP`); `U_KYC` 4 `driver_partner` rows and no other roles; `U_SUP` own admin row 1; `U_SA` 15; `U_MULTI` sees own 2 rows.
- **Driver profiles:** `U_DRV` own 1; `U_CON` 0; `U_KYC` 4; `U_SUP` 0; `U_SA` 4; `U_MULTI` 0 in consumer context and 1 in driver context.
- **Merchants and stores:** `U_OWNER` sees `M1` + `S1`, `S2`; `U_MGR` and `U_CASH` see `M1` + `S1` only; `U_MGR3` sees `M2` + `S3` only; consumer, driver, `U_KYC`, `U_SUP` see 0; `U_SA` sees 2 merchants and 3 stores.
- **Organizations and cost centers:** `U_ORG` sees `O1` + `C1`, `C2`; `U_EMP` sees `O1` + `C1` only; `U_OWNER` and the four roles above see 0; `U_SA` sees 2 + 3.
- **Write denial:** `api_runtime` cannot update or delete merchants, stores, users, role_assignments, or driver_profiles (`42501`).

`audit_log.test.sql` (pgTAP, as `api_runtime` unless noted):
- No context or any non-super-admin role (`U_KYC`, `U_SUP`, `U_CON`, `U_DRV`, `U_OWNER`, `U_ORG`) selects 0 rows.
- `U_SA` selects all rows.
- `U_SA` (and owner) attempt UPDATE or DELETE → `42501`; row content and count unchanged.
- INSERT with actor matching `private.actor_user_id()` succeeds; INSERT with another actor fails the policy; INSERT with null `action` fails `23502`; INSERT as `anon` fails `42501`.
- A transaction that inserts an audit row and then raises an error leaves zero new rows.

- [ ] **Step 2: Run tests and verify failure**

Run: `npx supabase db reset && npx supabase test db`
Expected: FAIL (helpers and policies missing; reads see 0 rows under default deny).

- [ ] **Step 3: Implement helpers and policies**

- Create schema `private`; revoke from `PUBLIC`, `anon`, `authenticated`; grant usage and execute to `api_runtime`. Create the helper functions above.
- Policies exactly matching the isolation rules in design §7.4. `users` select: own row or `private.is_super_admin()`. `role_assignments` select: own rows, org admin own organization rows, merchant owner staff rows of own merchant, `kyc_reviewer` rows with `role = 'driver_partner'`, super admin all. `driver_profiles` select: own row when active assignment is `driver_partner`, `kyc_reviewer` all, super admin all. `merchants`, `merchant_stores`: owner own merchant and stores; manager and cashier own assigned store; super admin all. `organizations`, `organization_cost_centers`: org admin own organization; employee own organization and own cost center; super admin all. `audit_logs` select: `private.is_super_admin()` only; insert policy per the interface.
- Revoke all unnecessary grants; ensure `audit_logs` keeps no UPDATE/DELETE privileges for any role.

- [ ] **Step 4: Run tests and verify pass**

Run: `npx supabase db reset && npx supabase test db`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add supabase/
git commit -m "feat(db): add assignment-based RLS helpers, policies, and isolation tests"
```

---

### Task 4: API core: health, me, context switch, and audit

**Files:**
- Create: `packages/server/package.json`, `packages/server/src/errors.ts`, `packages/server/src/token-verifier.ts`, `packages/server/src/context.ts`, `packages/server/src/audit.ts`, `packages/server/src/handlers/health.ts`, `packages/server/src/handlers/me.ts`, `packages/server/src/handlers/context-switch.ts`
- Create: `supabase/functions/v1-health/index.ts`, `supabase/functions/v1-me/index.ts`, `supabase/functions/v1-context-switch/index.ts`, `supabase/functions/_shared/runtime.ts`, `supabase/functions/_shared/firebase-verifier.ts`, `supabase/functions/deno.json`
- Create tests `packages/server/src/context.test.ts`, `packages/server/src/handlers/handlers.test.ts`

**Interfaces:**
- Consumes: contracts (Task 1), schema and RLS helpers (Tasks 2–3).
- Produces:
  - `TokenVerifier { verify(idToken: string): Promise<{ uid: string }> }`
  - `verifyContext(assignment, userId): ActiveContext` = `{ assignmentId, userId, role, subRole, merchantId, storeId, organizationId, permissions }`
  - `writeAudit(client, { actorUserId, actorRole, actorSubRole, assignmentId, scopeType, scopeId?, action, targetType, targetId, oldValues?, newValues?, requestId })`
  - Error envelope `{ error: { code, message, requestId } }` using codes from Task 1
  - `GET v1-health` → 200 `{ ok: true, environment }` (no auth)
  - `GET v1-me` (Bearer token) → 200 `{ user: { userId, fullName, phone, email, status }, assignments: [{ assignmentId, role, subRole, status, merchantId, storeId, organizationId }] }` (non-revoked rows only)
  - `POST v1-context-switch` (Bearer token, body `{ assignmentId }`) → 200 `ActiveContext`
  - Every authenticated request runs in one transaction and sets only `app.user_id`; routes with `X-Context-Id` set `app.assignment_id` after the API confirms the row belongs to the user and is approved

- [ ] **Step 1: Write the failing tests**

```ts
// context.test.ts
// approved owned assignment -> ActiveContext with permissions
// pending, suspended, revoked, or other user's assignment -> FORBIDDEN
// assignment suspended after /me returned it -> verifyContext FORBIDDEN
// handlers.test.ts (stub TokenVerifier + test DB)
// health without token -> 200 { ok: true }
// me without token -> 401 UNAUTHENTICATED
// me with valid token for missing, suspended, or deleted user -> 403 ACCOUNT_DISABLED, no data
// me returns only non-revoked assignments for that user
// context-switch to foreign, pending, suspended, or revoked assignment -> 403 + zero audit rows
// context-switch success -> 200 ActiveContext + exactly one audit row:
//   action 'context.switched', actor_user_id, actor_role, actor_sub_role, assignment_id,
//   target_type 'role_assignment', target_id assignmentId, request_id set
// forced error after writeAudit -> zero new audit rows
// protected route with missing, malformed, or unknown X-Context-Id -> 403
```

- [ ] **Step 2: Run tests and verify failure**

Run: `npm test -w @courier/server`
Expected: FAIL.

- [ ] **Step 3: Implement the server core**

- `resolveActor(client, uid)`: one query joining `users` and non-revoked `role_assignments`; reject when user is missing or status is not `active`. Parameterized queries only.
- Every request: parse request ID (valid `X-Request-Id` UUID or new), verify token via Google RS256 public keys cached for `FIREBASE_PROJECT_ID` (check issuer, audience, expiry, `sub`), set `app.user_id`, load context when `X-Context-Id` is present. Reject missing/invalid context with 403. Only `app.user_id` and `app.assignment_id` are set as GUCs.
- `v1-me` uses `app.user_id` only and returns assignments from the RLS own-row policy.
- `v1-context-switch` validates the body with Zod, re-reads the assignment, sets `app.assignment_id`, returns `ActiveContext`, and writes the audit row in the same transaction.
- Structured JSON logs include request ID and exclude phone, email, and tokens. Responses use no-store cache headers. Shared runtime reads `SUPABASE_URL`, `API_DATABASE_URL` (api_runtime via pooler), `FIREBASE_PROJECT_ID`, `ENVIRONMENT`.

- [ ] **Step 4: Run tests and verify pass**

Run: `npm test -w @courier/server && npm run typecheck`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add packages/server supabase/functions
git commit -m "feat(api): add health, me, context switch, and audit handling"
```

---

### Task 5: Typed API client with timeout, retry, and context header

**Files:**
- Create: `packages/api-client/package.json`, `packages/api-client/src/client.ts`, `packages/api-client/src/errors.ts`, `packages/api-client/src/retry.ts`, `packages/api-client/src/client.test.ts`

**Interfaces:**
- Consumes: error codes and schemas from `@courier/contracts`.
- Produces: `createApiClient({ baseUrl, getToken, getContextId?, fetchImpl?, timeoutMs = 10000, retries = 2, sleep?, random? })` with `get<T>(path, schema)` and `post<T>(path, body, schema)`. Path map: `health` → `v1-health`, `me` → `v1-me`, `context-switch` → `v1-context-switch`; later tasks add `file-upload-url`, `file-download-url`, `otp-request`, `otp-verify`. `ApiError { code, message, status, requestId }`.

- [ ] **Step 1: Write the failing tests**

```ts
// client.test.ts (fake fetch)
// adds Authorization only when getToken returns a token; health works without one
// adds X-Context-Id only when getContextId returns a value; adds UUID X-Request-Id always
// request hanging 10s -> ApiError NETWORK_ERROR (timeout)
// GET 503, 503, 200 -> succeeds after 2 retries with 1s, 2s (+ jitter) delays via injected sleep
// GET 503 three times -> throws; POST 503 -> no retry (one fetch call)
// GET 429 Retry-After: 3 -> waits 3s then retries; 400 -> throws ApiError with same code, requestId, no retry
// response failing Zod schema -> ApiError VALIDATION_ERROR
```

- [ ] **Step 2: Run tests and verify failure**

Run: `npm test -w @courier/api-client`
Expected: FAIL.

- [ ] **Step 3: Implement**

Timeout with `AbortController`. Retry only GET and network errors; delays 1, 2, 4 seconds times 1–1.5 jitter; 429 honors `Retry-After` (seconds, cap 30); no retry for other 4xx or POST. Parse error envelope. Generate request ID with `crypto.randomUUID()`.

- [ ] **Step 4: Run tests and verify pass**

Run: `npm test -w @courier/api-client && npm run typecheck`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add packages/api-client
git commit -m "feat(client): add typed API client with retries, timeout, and context header"
```

---

### Task 6: Mobile walking skeleton with temporary test sign-in and context gate

**Files:**
- Create: `apps/mobile` (Expo TypeScript app via `npx create-expo-app@latest apps/mobile`), `apps/mobile/eas.json`, `apps/mobile/app.config.ts`
- Create routes: `src/app/_layout.tsx`, `sign-in.tsx`, `context.tsx`, `pending.tsx`, `(consumer)/_layout.tsx`, `(consumer)/home.tsx`, `(driver)/_layout.tsx`, `(driver)/home.tsx`
- Create services: `src/services/firebase.ts`, `secure-store.ts`, `api.ts`; theme: `src/theme/colors.ts`, `spacing.ts`
- Create tests: `src/__tests__/sign-in.test.tsx`, `context-gate.test.tsx`

**Interfaces:**
- Consumes: contracts, domain, `@courier/api-client`, API routes from Task 4, Firebase Auth through an internal `auth-service` module.
- Produces:
  - Temporary walking-skeleton sign-in: email + password for staged test users only. This path is deleted in Task 13.
  - Session flow: Firebase sign-in → ID token → `me` → one approved consumer/driver assignment opens its home; two or more approved assignments open the context picker → `context-switch`, store assignment ID in Zustand and SecureStore; only pending/suspended shows pending screen; no assignments shows error with request ID; admin assignments are ignored on mobile.
  - Driver route group reachable only when the stored active context role is `driver_partner`.
  - Theme uses semantic colors from `expo-router` `Color` with `Platform.select` fallbacks; light and dark supported; inline styles.
  - `eas.json` profiles `development` (dev client), `preview`, `production`; scheme `regionalcourier`.
  - Env: `EXPO_PUBLIC_API_URL`, `EXPO_PUBLIC_FIREBASE_API_KEY`, `EXPO_PUBLIC_FIREBASE_PROJECT_ID`, `EXPO_PUBLIC_FIREBASE_APP_ID`, `EXPO_PUBLIC_ENVIRONMENT`

- [ ] **Step 1: Write the failing tests**

```tsx
// sign-in.test.tsx (mock auth service and api client)
// invalid email or empty password shows inline error, no API call
// failed sign-in shows inline error and keeps email draft
// sign-out clears stored context and returns to sign-in
// context-gate.test.tsx
// two approved assignments -> picker lists both; choosing driver calls context-switch and opens driver home
// one approved consumer assignment -> skips picker, lands on consumer home
// only pending assignment -> pending screen, no route to home
// no non-revoked assignments -> error screen with request ID visible
// consumer context active -> navigating to driver route is blocked
```

- [ ] **Step 2: Run tests and verify failure**

Run: `npm test -w apps/mobile`
Expected: FAIL.

- [ ] **Step 3: Implement the mobile skeleton**

Install with `npx expo install`: `expo-router`, `expo-secure-store`, `expo-dev-client`, `expo-status-bar`, `react-native-safe-area-context`, `react-native-screens`; Firebase through `@react-native-firebase/app` and `@react-native-firebase/auth`; TanStack Query; Zustand; React Native Testing Library with Jest Expo. Screens have loading, error, and content states; errors show request ID. Home placeholders show user name and active role from `me` with the context header. Do not build booking, job list, maps, or POD in this task.

- [ ] **Step 4: Run tests and build check**

Run: `npm test -w apps/mobile && npx expo export --platform android`
Expected: PASS; Android bundle exports.

- [ ] **Step 5: Commit**

```bash
git add apps/mobile
git commit -m "feat(mobile): add walking skeleton with test sign-in and context gate"
```

---

### Task 7: Admin portal skeleton with role gate

**Files:**
- Create: `apps/admin` (Vite React TypeScript via `npm create vite@latest apps/admin -- --template react-ts`)
- Create: `src/lib/firebase.ts`, `api.ts`, `auth-gate.tsx`, pages `sign-in.tsx`, `waiting.tsx`, `unauthorized.tsx`, `dashboard.tsx`, router, layout shell
- Create tests: `src/__tests__/auth-gate.test.tsx`

**Interfaces:**
- Consumes: `can` and contracts (Task 1), API client (Task 5), API routes (Task 4), Firebase email/password (admin users).
- Produces: email/password sign-in → `me` → `context-switch` with approved admin assignment. Gate by `can()`: `kyc_reviewer` sees KYC nav only; `support_agent` sees Operations nav only; `super_admin` sees KYC, Operations, and Audit log nav. Consumer-only user sees unauthorized screen with no shell; pending admin sees waiting screen. Shell shows sub-role and sign-out.

- [ ] **Step 1: Write the failing tests**

```tsx
// auth-gate.test.tsx (mock api client and firebase auth)
// consumer with no admin assignment -> unauthorized screen, no nav
// approved kyc_reviewer -> KYC nav only
// approved support_agent -> Operations nav only
// approved super_admin -> KYC, Operations, Audit log nav
// pending admin -> waiting screen, no nav
// sign-out clears context and returns to sign-in
```

- [ ] **Step 2: Run tests and verify failure**

Run: `npm test -w apps/admin`
Expected: FAIL.

- [ ] **Step 3: Implement**

Add `firebase`, `react-router-dom`, `@tanstack/react-query`, Tailwind, Vitest, Testing Library. Auth provider subscribes to Firebase auth state, calls `me`, switches to the admin assignment, exposes `{ user, context, permissions }`. Sign-in is restricted to admin accounts by the gate, not by hiding the form. Placeholder pages hold titles only; KYC queue, GCash verification, COD settlement, and audit viewer are Milestone 2.

- [ ] **Step 4: Run tests and build check**

Run: `npm test -w apps/admin && npm run build -w apps/admin`
Expected: PASS; production build succeeds.

- [ ] **Step 5: Commit**

```bash
git add apps/admin
git commit -m "feat(admin): add React admin skeleton with email sign-in and role gate"
```

---

### Task 8: Landing page skeleton

**Files:**
- Create: `apps/landing` (Astro minimal TypeScript via `npm create astro@latest apps/landing -- --template minimal --typescript strict`), `apps/landing/src/pages/index.astro`, `apps/landing/astro.config.mjs`, `apps/landing/src/__tests__/content.test.mjs`

**Interfaces:**
- Consumes: nothing.
- Produces: static build in `apps/landing/dist`; title "Regional Courier"; lists Trento, Bunawan, Santa Josefa, Loreto; contact placeholder (no forms); no secrets, no pricing claims.

- [ ] **Step 1: Write the failing content check**

`content.test.mjs` builds the site and asserts the title, four town names, and absence of `SUPABASE` and `SEMAPHORE` in `dist/index.html`.
Run: `npm test -w apps/landing`
Expected: FAIL (no build output).

- [ ] **Step 2: Scaffold and implement**

Semantic headings, inline CSS, mobile-first. Keep copy factual.

- [ ] **Step 3: Run test and build**

Run: `npm test -w apps/landing && npm run build -w apps/landing`
Expected: PASS.

- [ ] **Step 4: Commit**

```bash
git add apps/landing
git commit -m "feat(landing): add static Astro landing page skeleton"
```

---

### Task 9: CI/CD, staging deploy, and walking-skeleton exit

**Files:**
- Create: `.github/workflows/ci.yml`, `.github/workflows/deploy-staging.yml`, `scripts/check-bundle-secrets.mjs`
- Create: `docs/runbooks/staging-setup.md`

**Interfaces:**
- Consumes: Tasks 1–8.
- Produces:
  - PR workflow: `npm ci`, lint, typecheck, unit tests, local Supabase start/reset, `npx supabase test db`, admin and landing builds, Expo Android export, bundle secret scan.
  - Staging workflow on `main` and manual dispatch: `supabase db push` to staging, deploy functions `v1-health`, `v1-me`, `v1-context-switch` (extended in Tasks 10 and 12), Cloudflare Pages deploy for admin and landing.
  - Secret names: `SUPABASE_ACCESS_TOKEN`, `SUPABASE_STAGING_PROJECT_ID`, `SUPABASE_STAGING_DB_PASSWORD`, `API_DATABASE_URL`, `FIREBASE_PROJECT_ID`, `FIREBASE_SERVICE_ACCOUNT_JSON`, `ENVIRONMENT`.

- [ ] **Step 1: Write the failing secret-scan check**

`check-bundle-secrets.mjs` scans `apps/mobile/dist` and `apps/admin/dist` for forbidden secret value prefixes and fails on a match. Prove it fails on a fake injected value, then passes on clean output.

- [ ] **Step 2: Add workflows and runbook**

`ci.yml` runs both jobs on PRs and `main`. `deploy-staging.yml` runs migrations before function deploy, and requires the `staging` GitHub environment. Runbook covers: creating projects, registering `api_runtime` with a strong password, seeding local test users and staging bootstrap users (Firebase email/password test users linked to Postgres users and assignments by `firebase_uid`), function secrets, Cloudflare Pages projects, branch protection with required checks, and rollback steps (Cloudflare Pages rollback, redeploy previous tagged commit for functions, restore dump for database).

- [ ] **Step 3: Run walking-skeleton exit checks manually on staging**

- [ ] CI passes on a pull request and on `main`.
- [ ] A staging test user signs in on the Android development client with the temporary email/password path, switches context, and lands on consumer home. A driver assignment added and approved opens driver home after context switch.
- [ ] `/v1-me` reads only the user's own rows through RLS on staging.
- [ ] A context switch writes one `audit_logs` row; `support_agent` reads zero audit rows; `super_admin` reads the row.
- [ ] Admin portal: `super_admin` test user sees the full shell; a consumer-only account sees the unauthorized screen.
- [ ] Landing page URL is live on Cloudflare Pages.
- [ ] Bundle secret scan passes on fresh mobile and admin builds.
- [ ] API latency from a field phone in Agusan del Sur to staging is recorded in the runbook.
- [ ] Cloudflare Pages rollback to the previous deployment is verified once.

- [ ] **Step 4: Commit**

```bash
git add .github docs/runbooks scripts package.json
git commit -m "ci: add checks, staging deploy, and walking-skeleton runbook"
```

---

## Milestone 1 Features and Acceptance (Tasks 10–14)

### Task 10: Private storage buckets and signed URL routes

**Files:**
- Create: `supabase/migrations/20261224000003_storage_buckets.sql`, `packages/server/src/storage/keys.ts`, `signed-url.ts`, `handlers/file-url.ts`, tests
- Create: `supabase/functions/v1-file-upload-url/index.ts`, `v1-file-download-url/index.ts`
- Modify: `.github/workflows/deploy-staging.yml` (add both functions), `packages/api-client/src/client.ts` (add path entries), `packages/contracts` (`file.url_issued` already listed)

**Interfaces:**
- Consumes: API core (Task 4), client (Task 5).
- Produces:
  - Private buckets: `kyc-documents` (jpeg, png, pdf; max 5 MiB), `pod-media` (jpeg, png; max 1 MiB), `gcash-receipts` (jpeg, png, pdf; max 5 MiB); `public = false`; no transforms
  - Key builders: `driverKycKey(userId, docType, ext)` → `drivers/<user_id>/kyc/<doc_type>.<ext>` with `docType` in `license|registration|selfie|clearance`, `ext` in `jpg|jpeg|png|pdf`; `podPhotoKey(deliveryId)`, `podSignatureKey(deliveryId)`, `gcashReceiptKey(deliveryId, receiptId, ext)`
  - `signUpload({ bucket, key, expiresInSeconds = 300 })`, `signDownload({ bucket, key, expiresInSeconds = 600 })`
  - `POST v1-file-upload-url` body `{ purpose: 'driver_kyc', docType, ext }` → 200 `{ uploadUrl, objectKey, expiresAt }` (driver assignment pending or approved may upload own KYC)
  - `POST v1-file-download-url` body `{ objectKey }` → 200 `{ downloadUrl, expiresAt }` (own KYC prefix; `kyc_reviewer` and `super_admin` any KYC key)
  - Secrets: `STORAGE_S3_ENDPOINT`, `STORAGE_S3_ACCESS_KEY_ID`, `STORAGE_S3_SECRET_ACCESS_KEY`, `STORAGE_S3_REGION`

- [ ] **Step 1: Write the failing tests**

```ts
// keys.test.ts
// driverKycKey(uid, 'license', 'jpg') === `drivers/${uid}/kyc/license.jpg`
// rejects docType 'passport', ext 'exe', non-UUID ids
// rejects object keys with '..', '\\', leading '/', or uppercase letters
// file-url.test.ts
// consumer asking for driver_kyc -> 403; driver own KYC -> 200; expiresAt is now + 300s
// download own KYC -> 200; another driver's key -> 403; kyc_reviewer any KYC key -> 200; consumer prefix -> 403
// bad key or bucket outside allow list -> 400 VALIDATION_ERROR before signing
// integration (local storage): signed PUT succeeds; unsigned public URL fails (400/404);
// signed GET returns the file; GET after expiry fails
```

- [ ] **Step 2: Run tests and verify failure**

Run: `npm test -w @courier/server`
Expected: FAIL.

- [ ] **Step 3: Implement buckets, key builders, signing, and routes**

Migration inserts the three buckets with `public = false`, size limits, MIME rules; enables RLS on `storage.objects` with no anon or authenticated policies. Key builders validate inputs. Download route validates key prefix and extension before signing. Signing uses S3 Signature V4 against the Storage S3 endpoint. Log `file.url_issued` for reviewer access only. Never call image transforms.

- [ ] **Step 4: Run tests and verify pass**

Run: `npm test -w @courier/server && npm run typecheck`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations packages/server supabase/functions packages/api-client .github
git commit -m "feat(storage): add private buckets and signed URL routes"
```

---

### Task 11: Zones table and 54-barangay seed

**Files:**
- Create: `supabase/migrations/20261224000004_zones.sql`, `supabase/seed/zones_barangays.csv`, `scripts/seed-zones.mjs`, `scripts/seed-zones.test.mjs`, `supabase/tests/zones.test.sql`
- Modify: `package.json` (`db:seed:zones`), runbook (seed staging command)

**Interfaces:**
- Consumes: `api_runtime`, RLS helpers (Tasks 2–3).
- Produces:
  - `zones_barangays(id uuid PK, municipality text NOT NULL, barangay_name text NOT NULL, psgc_code text NOT NULL UNIQUE, zone_tier text NOT NULL, centroid_lat numeric(9,6) NOT NULL, centroid_lng numeric(9,6) NOT NULL, created_at, updated_at)`
  - CSV header: `municipality,barangay_name,psgc_code,zone_tier,centroid_lat,centroid_lng`
  - `seed-zones.mjs`: validates every row before writing, upserts by `psgc_code` in one transaction, prints `inserted`, `updated`, `total`
  - `merchant_stores.zone_id` FK → `zones_barangays(id)`

- [ ] **Step 1: Write the failing tests**

`zones.test.sql`:
- Counts: Trento 16, Bunawan 10, Santa Josefa 11, Loreto 17, total 54.
- Unique `psgc_code` and `(municipality, lower(barangay_name))`.
- `zone_tier` in `('town_center','highway_corridor','remote')`.
- Coordinates inside latitude 7.5–9.0 and longitude 125.0–126.6; no nulls.
- RLS: any approved actor context reads 54 rows; no context reads 0; `api_runtime` cannot update or delete zones directly.

`seed-zones.test.mjs` against the local database:
- First run prints `total: 54`.
- Second run with one changed coordinate and one row with municipality `Unknown` → changed row updates in place, count stays 54, unknown row is rejected and not written.

- [ ] **Step 2: Run tests and verify failure**

Run: `npx supabase db reset && npx supabase test db && node --test scripts/seed-zones.test.mjs`
Expected: FAIL.

- [ ] **Step 3: Populate the CSV and implement**

Source names, PSGC codes, and coordinates from the latest official PSA PSGC list, cross-checked on a map. Zone tiers come from the client-signed list. Stop and ask the client if a row cannot be verified; never guess. Migration adds table, checks, indexes, trigger, FK on `merchant_stores.zone_id`, RLS read policy (`TO api_runtime` when `private.active_assignment()` exists), select grant. Script validates duplicates and bounds, then upserts.

- [ ] **Step 4: Run tests and verify pass**

Run: `node --test scripts/seed-zones.test.mjs && npx supabase db reset && npx supabase test db`
Expected: PASS (total 54).

- [ ] **Step 5: Commit**

```bash
git add supabase/ scripts/ package.json docs/runbooks
git commit -m "feat(db): add zones table and verified 54-barangay seed"
```

---

### Task 12: Phone OTP sign-in with Semaphore and Firebase custom token

**Files:**
- Create: `supabase/migrations/20261224000005_otp_codes.sql`
- Create: `packages/server/src/auth/otp.ts`, `src/adapters/sms-sender.ts`, `src/adapters/identity.ts`, `src/handlers/otp.ts`, tests
- Create: `supabase/functions/v1-otp-request/index.ts`, `v1-otp-verify/index.ts`
- Modify: `packages/api-client/src/client.ts` (add path entries), `.github/workflows/deploy-staging.yml`, `packages/config/.env.example`, runbook

**Interfaces:**
- Consumes: `normalizePhPhone` (Task 1), users and role_assignments (Tasks 2–3), errors (Task 1), API runtime (Task 4).
- Produces:
  - `otp_codes(otp_id uuid PK, phone text NOT NULL, code_hash text NOT NULL, expires_at timestamptz NOT NULL, attempts smallint NOT NULL DEFAULT 0, consumed_at timestamptz, request_ip_hash text, created_at timestamptz NOT NULL DEFAULT now())`; check `attempts BETWEEN 0 AND 5`; indexes `(phone, created_at DESC)`, `(request_ip_hash, created_at)`; RLS policy allows access only to `api_runtime`
  - Narrow insert policies for `api_runtime` on `users` (status `active`) and `role_assignments` (role `consumer`, sub_role null, tenant columns null, status `approved` with `approved_at`; `approved_by` null) needed for first-time phone verify
  - `SmsSender { sendCode(phone, code): Promise<void> }` (Semaphore; secrets `SEMAPHORE_API_KEY`, `SEMAPHORE_SENDER_NAME`)
  - `IdentityProvider { getOrCreateUserByPhone(phone): Promise<{ uid: string }>; createCustomToken(uid): Promise<string> }` (Firebase Admin; secret `FIREBASE_SERVICE_ACCOUNT_JSON`)
  - Secret `OTP_PEPPER` (required; missing fails function start)
  - `POST v1-otp-request` body `{ phone }` → 202 `{ ok: true }`; 400 `VALIDATION_ERROR`; 429 `RATE_LIMITED` with `Retry-After`; 503 `SMS_FAILED`
  - `POST v1-otp-verify` body `{ phone, code }` → 200 `{ customToken, isNewUser }`; 401 `INVALID_CODE`; 429 `RATE_LIMITED`; 400 `VALIDATION_ERROR`

- [ ] **Step 1: Write the failing tests**

```ts
// otp.test.ts (fake SmsSender, fake IdentityProvider, local test DB)
// request 09171234567 -> 202 { ok: true }; one row; code_hash != code; expires_at = created_at + 5 min
// 4th request for same phone inside 15 min -> 429 RATE_LIMITED
// 11th request from same IP hash inside 60 min -> 429 RATE_LIMITED
// 5 wrong verify attempts -> later verify with valid code is refused
// expired code -> 401 INVALID_CODE
// valid code -> 200 customToken; consumed_at set; second verify with same code -> 401
// two simultaneous verify calls with same code -> exactly one 200, one 401
// 09171234567 and +639171234567 resolve to same user
// first verify creates active user with phone_verified_at and one approved consumer assignment
//   (approved_by null, approved_at not null); second verify creates no new rows
// Semaphore failure on request -> 503 SMS_FAILED and stored code is unusable
// new phone and existing phone return same status and body shape
```

- [ ] **Step 2: Run tests and verify failure**

Run: `npm test -w @courier/server`
Expected: FAIL.

- [ ] **Step 3: Implement**

Request: normalize phone; hash IP with a secret; take transaction advisory lock on phone hash; count phone requests in last 15 min (max 3) and IP requests in last 60 min (cap 10); invalidate prior unconsumed rows for the phone; create 6 random digits; store `HMAC-SHA256(OTP_PEPPER, code + ':' + phone)`; expiry 5 min; call `SmsSender.sendCode`. On send failure delete the row and return 503. Return the same 202 body for every valid phone.

Verify: lock on phone hash; take latest unconsumed unexpired row; missing or expired → 401; attempts at limit → 429; wrong hash → increment attempts, return 401; correct hash → set `consumed_at`, find or create Firebase user by phone, find or create Postgres user by `firebase_uid`; when new, insert `users` and an approved `consumer` assignment in the same transaction; return Firebase custom token. The lock and consumed check give one winner for concurrent calls. Semaphore adapter calls the Semaphore HTTP send endpoint. Firebase adapter wraps Admin SDK user lookup/creation and custom token creation. Update deploy workflow with both functions and new secrets.

- [ ] **Step 4: Run tests and verify pass**

Run: `npm test -w @courier/server && npm run typecheck`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations packages/server supabase/functions packages/api-client packages/config .github docs/runbooks
git commit -m "feat(auth): add phone OTP sign-in with rate limits and custom token"
```

---

### Task 13: Mobile phone sign-in and removal of the temporary test sign-in

**Files:**
- Modify: `apps/mobile/src/services/firebase.ts` (add OTP request/verify and custom token sign-in), `src/app/sign-in.tsx`, `src/__tests__/sign-in.test.tsx`
- Delete: temporary email/password sign-in code and its test steps
- Modify: `apps/mobile/package.json` if new packages needed (none expected)

**Interfaces:**
- Consumes: `v1-otp-request`, `v1-otp-verify`, `@courier/contracts` `normalizePhPhone`, API client (Task 5).
- Produces:
  - Two-step phone sign-in: phone → request code → 6-digit code → verify → `signInWithCustomToken(customToken)` → fetch Firebase ID token → `me` → existing Task 6 context flow
  - Local validation uses `normalizePhPhone`; errors keep the draft and show request ID; rate-limit error shows wait hint
  - No email/password sign-in UI or code remains in the mobile app

- [ ] **Step 1: Update the failing tests**

```tsx
// sign-in.test.tsx (mock api client and firebase service)
// invalid phone shows inline error and calls no API
// valid phone shows loading then code field on 202
// 429 on request shows rate-limit message and keeps phone input
// wrong code shows inline error and keeps code draft
// successful verify signs in with custom token and follows context results:
//   two approved contexts -> picker; one -> home; pending only -> pending screen; none -> error with request ID
// no email/password input or path exists in the sign-in screen module
```

- [ ] **Step 2: Run tests and verify failure**

Run: `npm test -w apps/mobile`
Expected: FAIL (phone flow missing; old email test still present).

- [ ] **Step 3: Implement and remove the temporary path**

Replace the sign-in screen with the two-step phone flow using the API client `otp-request` and `otp-verify`. Keep the context gate and home screens unchanged. Delete the temporary email/password sign-in component, helper functions, and tests.

- [ ] **Step 4: Run tests and build check**

Run: `npm test -w apps/mobile && npx expo export --platform android`
Expected: PASS; no email/password references remain (`npm test` and a search check).

- [ ] **Step 5: Commit**

```bash
git add apps/mobile
git commit -m "feat(mobile): switch sign-in to phone OTP and remove test path"
```

---

### Task 14: Milestone 1 acceptance and staging verification

**Files:**
- Modify: `docs/runbooks/staging-setup.md` (final secrets, function list, acceptance evidence)
- Modify: `.github/workflows/deploy-staging.yml` only if the deployed function list or secrets lag

**Interfaces:**
- Consumes: all prior tasks.
- Produces: recorded evidence that Milestone 1 exit criteria pass on staging and a live Android dev client.

- [ ] **Step 1: Deploy and seed staging**

- Set all function secrets: API database URL, Firebase project ID and service account, S3 storage keys, Semaphore key and sender name, `OTP_PEPPER`, environment.
- Run `npm run db:seed:zones` against staging; confirm 54 rows.
- Create or reuse staging test accounts for `super_admin`, `kyc_reviewer`, `support_agent`, consumer, and driver. Link Firebase email/password test users for admin; use real phone numbers for consumer/driver tests.

- [ ] **Step 2: Run acceptance checks**

- [ ] CI on `main` passes all checks, including RLS isolation and audit tests and constraint tests.
- [ ] On a physical Android device with a development client, a new phone number receives a real Semaphore code, signs in, switches context, and lands on consumer home.
- [ ] An approved driver assignment on the same or another test user switches to driver home. A pending driver sees the pending screen. A suspended driver is refused and sees the error state.
- [ ] Context switch creates exactly one audit row in staging. `super_admin` can read it; `kyc_reviewer` and `support_agent` read zero.
- [ ] KYC upload works through the signed URL: public URL fails, signed GET works, expiries are 300 seconds for upload and 600 for download.
- [ ] Admin portal checks pass on staging builds: super_admin sees all nav; kyc_reviewer sees KYC only; support_agent sees Operations only; consumer-only account sees unauthorized.
- [ ] Landing page production URL is live on Cloudflare Pages.
- [ ] Bundle secret scan passes on fresh mobile and admin builds.
- [ ] Field latency from a phone in Agusan del Sur to staging is recorded in the runbook.
- [ ] One rollback path is verified (Cloudflare Pages rollback; record the steps for functions and database).

- [ ] **Step 3: Record results and commit**

Add a short "Milestone 1 verification" section to the runbook with dates, device, and results. Do not commit secrets or personal phone numbers.

```bash
git add docs/runbooks .github
git commit -m "docs: record Milestone 1 staging verification"
```

---

## Non-Code Milestone 1 Items (tracked outside this plan)

- Interactive UI wireframes with client sign-off (max 2 minor revision rounds).
- Google Play Console registration started; D-U-N-S check for a business account. Apple Developer enrollment for Option 2.
- Client-signed zone tier list and fare matrix; client sign-off on the 54-barangay seed.
- Named payer for recurring fees; domain, Cloudflare, Firebase, Supabase, Semaphore, and Expo accounts created.
- Semaphore sender name approval.

## Self-Review

**Spec coverage**

| Requirement | Task |
|---|---|
| One identity + role assignments + admin sub-roles | 1, 2, 3 |
| Driver profile, merchant, store, organization, cost center tables | 2, 3 |
| RLS helpers derived from approved assignment; tenant isolation | 2, 3 |
| Context switch with server re-check and `X-Context-Id` | 4 |
| Append-only audit log in same transaction | 3, 4, 10 |
| API client resilience rules | 5 |
| Mobile walking skeleton, temporary sign-in removed after OTP | 6, 13 |
| Admin role gate | 7 |
| Landing page skeleton | 8 |
| CI, staging deploy, walking-skeleton exit | 9 |
| Private storage buckets and signed URLs | 10 |
| 54-barangay seed with idempotent re-run | 11 |
| Phone OTP via Semaphore and Firebase custom token | 12, 13 |
| Milestone 1 staging acceptance | 14 |

**Consistency checks:** header `X-Context-Id`; error codes match Tasks 1, 4, 5, 12; endpoint names match the Task 5 path map and Task 12/13 additions; RLS helper names match Tasks 2–4 and 11; `approved_at` required, `approved_by` nullable; permission action names match Tasks 1 and 7; audit action names match Task 1.

**Review Focus placement:** soft-deleted or suspended user (Task 4); stale or forged assignment (Tasks 3, 4); bad object key (Task 10); concurrent same-code verify (Task 12); seed re-run with bad row (Task 11).

**Held dependency:** Task 11 needs the client-signed barangay list, verified coordinates, and zone tiers. If that input is missing, complete Tasks 1–10 and 12–14 without staging the zones table, and hold Task 11.
