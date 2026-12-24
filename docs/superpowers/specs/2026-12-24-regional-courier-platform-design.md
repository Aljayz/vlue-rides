# Regional Courier Platform — Design Document

- **Date:** 2026-12-24
- **Revised:** 2026-12-24 (aligned with the refined role schema, the pre-development setup plan, and the Milestone 1 plan)
- **Status:** Approved
- **Scope:** Version 1 of the parcel courier platform, covering Option 1 (Android, ₱200,000, 18–20 weeks). Option 2 adds iOS and distance-assisted fares.

## 1. Intent

Build a parcel courier service for Trento, Bunawan, Santa Josefa, and Loreto in Agusan del Sur (54 barangays). Customers book deliveries. Drivers claim jobs, pick up parcels, and complete Proof of Delivery (POD). Admins dispatch, verify GCash payments, and settle cash-on-delivery (COD) cash.

The same account must also support more roles later, like a driver who also books as a customer, so identity and access control use a multi-role model from day one. Version 1 ships parcel service only.

## 2. Goals

- Let a customer book a parcel by barangay, see a fare before paying, pay by GCash or COD, and track one active delivery.
- Let an approved driver claim a pending job once, update its status, capture POD offline, and track daily COD totals.
- Let admins verify drivers, review GCash references, settle COD remittances, reassign jobs, and export CSV reports.
- Keep one `User` identity that can hold several role profiles with status and approval state.
- Limit each user to the data their active role allows.
- Record every sensitive action in an audit log.
- Keep every business rule in an API layer that can move to AWS later without a rewrite.

## 3. Non-goals for v1

- Ride-hailing, food, and grocery services.
- Merchant screens, catalogs, or payouts. Merchant and organization tables exist in the schema only.
- Enterprise billing, spending policies, or cost centers.
- Wallets, vouchers, family wallet sharing, and ratings.
- iOS build and distance-assisted fares (both are Option 2).
- The AWS migration itself (Phase 2).

## 4. Anti-goals

- One `role` column on `users` that locks each person to one role.
- The mobile app calling Firebase or Supabase directly instead of an internal service.
- Full file URLs in the database instead of relative object keys.
- Floating-point money. Amounts use integer centavos.
- POD uploads that block on live network.
- A client-driven context switch that the server does not re-check.

## 5. Constraints

- **Stack:** TypeScript throughout. Mobile on React Native with Expo, latest stable SDK. Admin portal on React + Vite. Landing page on Astro. Both web apps on Cloudflare Pages.
- **Backend, Phase 1:** Firebase Auth as identity source, Firebase Cloud Messaging (FCM) for push, Supabase Postgres as system of record, Supabase Storage for POD and KYC files, Semaphore SMS for one-time codes.
- **Network:** weak cellular coverage in outer barangays. POD and status updates must queue offline.
- **Cost:** free tiers during development. Supabase Pro ($25/month) at launch. Expo Starter ($19/month) during release sprints.
- **Stores:** Google Play target API level and closed-test rule; Apple Developer account for Option 2.
- **Timeline:** Milestone 1 weeks 1–4, Milestone 2 weeks 5–13 (Opt 1) or 5–16 (Opt 2), Milestone 3 weeks 14–18/20 (Opt 1) or 17–24 (Opt 2).

## 6. Approaches considered

| Option | What it is | Why not chosen |
|---|---|---|
| A. Original courier plan | Two apps (Customer, Rider), one `role` value per user | Rejects the multi-role requirement; adding it later would touch every table and screen. |
| B. Full super-app v1 | All roles, merchants, enterprise, wallets in v1 | Does not fit the Option 1 budget or schedule. |
| **C. Role model now, parcel only in v1** | One mobile app with a context picker; full role and tenant tables; v1 services limited to parcel customer, parcel driver, and admin | Meets the role requirement without expanding v1 scope. |

Option C is chosen.

## 7. Architecture

### 7.1 Identity and sign-in

- Firebase Auth is the only identity source. A Postgres `users` row links to it with `firebase_uid` and an internal `user_id` UUID.
- Customer and driver sign in by phone. The API sends a Semaphore one-time code, verifies it, then creates or finds the user and returns a Firebase custom token. The app then signs in with `signInWithCustomToken`.
- After sign-in, the app keeps the Firebase ID token and sends it as a Bearer token on every API call.
- Admin signs in with email and password on the web portal.
- All traffic goes through the API layer. The API verifies the Firebase ID token itself on every request. RLS stays on as a second line of defense. (RLS means database rules that limit each user to their own rows.) Supabase Third-Party Auth is not needed in v1.

### 7.2 Roles and profiles

| Role | v1 services | Profile data | Status flow |
|---|---|---|---|
| `consumer` | Parcel booking | Saved addresses | Active on sign-up |
| `driver_partner` | `parcel_express` only | Vehicle, plate, KYC keys, municipality, capabilities, online flag, last location | `pending` → `approved` → `suspended` → `revoked` |
| `admin` (`super_admin`, `kyc_reviewer`, `support_agent`) | Operations only | One sub-role | `pending`, `approved`, `suspended`, `revoked`; set by `super_admin` |
| `merchant_staff` | None in v1 | Merchant link (`owner`), or store link (`manager`, `cashier`) | `pending`, `approved`, `suspended`, `revoked` (tables only) |
| `enterprise_member` | None in v1 | Organization (`org_admin`), plus cost center and limit (`employee`) | `pending`, `approved`, `suspended`, `revoked` (tables only) |

- Roles live in one `role_assignments` row per context. A row holds `assignment_id`, `user_id`, `role`, `sub_role`, and the tenant columns it needs: `merchant_id`, `store_id`, `organization_id`, `cost_center_id`, and `spending_limit_centavos`. It also holds `status` (`pending`, `approved`, `suspended`, `revoked`), `status_reason`, `approved_by`, `approved_at`, and timestamps. Only `approved` grants access. `approved_at` is required when approved; `approved_by` is null for system auto-approval (the `consumer` role).
- Shape rules are check constraints. `consumer`, `driver_partner`, and `admin` rows have no tenant columns and no `sub_role`. A `merchant_staff` row needs `merchant_id`; `owner` leaves `store_id` null (all stores of that merchant); `manager` and `cashier` set `store_id`, and that store must belong to the same merchant. An `enterprise_member` row needs `organization_id`; `employee` may set `cost_center_id` (must belong to the same organization) and `spending_limit_centavos` (zero or more); `org_admin` leaves both null. An `admin` row needs a `sub_role` and no tenant columns. Partial unique indexes allow one non-revoked row per user for `consumer`, `driver_partner`, and `admin`, one owner row per user and merchant, one manager or cashier row per user and store, and one membership per user and organization.
- A new phone user gets the `consumer` role by default. Driver is an added assignment after KYC approval. Admin rows are created or changed only by a `super_admin`. One admin sub-role per user keeps each audit row tied to one role.
- The driver approval state lives on the `driver_partner` assignment row, not on the profile.
- Capability flags sit on the driver profile (`parcel_express` in v1) and in a static permission map per sub-role.

### 7.3 Context switching and access control

- The app loads the user's active assignments after login. One assignment opens straight into its home. More than one shows a context picker.
- Every API request carries the active context as `X-Context-Id` (the chosen `assignment_id` UUID) plus the Firebase ID token. The client never sends a role or tenant ID for the server to trust.
- The API loads that assignment row on every request. It must belong to the signed-in user and must be `approved`. Missing, pending, suspended, revoked, or foreign assignments get a 403. The client cannot grant itself a role, and a stale context is refused on the next call. A valid token for a suspended or soft-deleted user also gets a 403.
- All data access runs through the API layer. Each request sets transaction-local Postgres variables from the checked assignment inside one transaction, so RLS policies use that context. Tenant values come from the assignment row, not from client input.
- Firebase custom claims hold only `role: 'authenticated'`. Active role is never stored in the token, so switching does not need a token refresh.
- Each context switch writes an `audit_logs` row.

### 7.4 Data model

Core tables (all money as integer centavos; all tables have `created_at` and `updated_at`):

- `users`: `user_id` UUID PK, `firebase_uid` unique, `phone` unique, `email` unique, `full_name`, `photo_object_key`, `phone_verified_at`, `email_verified_at`, `status` (`active`, `suspended`, `deleted`), `created_at`, `updated_at`, `deleted_at`. At least one of phone or email is not null. There is no `role` column.
- `role_assignments`: `assignment_id` UUID PK, `user_id` FK → `users`, `role`, `sub_role`, `merchant_id` FK, `store_id` FK, `organization_id` FK, `cost_center_id` FK, `spending_limit_centavos` bigint, `status`, `status_reason`, `approved_by`, `approved_at`, timestamps. Real foreign keys enforce ownership: store belongs to merchant, cost center belongs to organization.
- `driver_profiles`: `user_id` PK/FK → `users`, `assigned_municipality` (Trento, Bunawan, Santa Josefa, Loreto), `vehicle_type`, `plate_no`, `capabilities` text list (v1 allows only `parcel_express`, non-empty), `kyc_document_keys` jsonb with relative keys, `is_online`, `last_lat`, `last_lng`, `last_location_at`, timestamps. Approval is read from the `driver_partner` assignment.
- `otp_codes`: `otp_id` UUID PK, `phone`, `code_hash` (HMAC, never plaintext), `expires_at`, `attempts` from 0 to 5, `consumed_at`, `request_ip_hash`, `created_at`. Holds sign-in codes with one active code per phone.
- `zones_barangays`: 54 pre-seeded barangays with PSGC code, zone tier, centroid.
- `fare_matrix`: origin zone, destination zone, base fare, per-km rate, surcharge, `effective_from`, `is_active`.
- `deliveries`: tracking code unique, customer, driver (nullable), zones, lat/lng points, fare snapshot, `fare_matrix_id`, payment method/status, status, `client_request_id` unique, POD object keys, timestamps.
- `delivery_events`: append-only status audit with actor, previous and new status, location, notes.
- `gcash_verifications`: delivery, unique reference number, amount, receipt object key, verifier, status.
- `cod_remittances`: driver, shift date, expected, remitted, verifier, settled at.
- `device_tokens`: user, device, FCM token.
- `audit_logs`: `audit_id` bigint identity PK, `occurred_at`, `actor_user_id`, `actor_role`, `actor_sub_role`, `assignment_id`, `scope_type`, `scope_id`, `action`, `target_type`, `target_id`, `old_values` jsonb, `new_values` jsonb, `request_id`. Append-only. The API inserts the row in the same transaction as the change. No role may update or delete it, including `super_admin`; only `super_admin` may read it. Never store tokens, raw bank numbers, or full KYC files.
- Merchant and enterprise tables with no v1 screens: `merchants` (`merchant_id`, legal and display name, tin, status, approved by/at), `merchant_stores` (`store_id`, `merchant_id`, name, phone, address, `zone_id`, operating hours, status, `is_accepting_orders`), `organizations` (`organization_id`, names, tin, billing email and address, status), `organization_cost_centers` (`cost_center_id`, `organization_id`, code, name, monthly limit). Reserve `zone_pair_distances` for Option 2. No payout or raw bank number columns in v1.

Driver statuses: `PENDING`, `ASSIGNED`, `PICKED_UP`, `IN_TRANSIT`, `DELIVERED`, `CANCELLED`.

Isolation rules for v1:

- Every role sees its own `users` row and own non-revoked `role_assignments` rows. `super_admin` sees all users and all assignments.
- Consumer sees only their own profile, deliveries, and events. Driver sees pending jobs that match `parcel_express` and their municipality, plus jobs assigned to them. The customer's phone number stays hidden until the job is claimed. `kyc_reviewer` sees all driver assignments and driver profiles; other admin sub-roles do not.
- Merchant `owner` sees the merchant, all its stores, and its staff rows. `manager` and `cashier` see their assigned store only. `org_admin` sees the user's organization, its cost centers, and its member rows. `employee` sees the organization and the user's own cost center only. These roles have no v1 screens.
- Admin access splits by sub-role: `kyc_reviewer` handles driver KYC and driver approval only; `support_agent` handles deliveries, reassignment, cancellation, GCash verification, and COD settlement only; `super_admin` sees all and handles fares, fees, admin roles, and config. Only `super_admin` reads `audit_logs`.
- RLS policies repeat these rules at the database level. Default is deny when no context is set. Writes are allowed only for the API database role, and only after the API checks the active context.

### 7.5 API layer

- Runs as Supabase Edge Functions in v1, one thin `v1-*` function per route (for example `v1-health`, `v1-me`, `v1-context-switch`), behind a small typed internal client. Business rules stay in this layer, not in database functions or client code.
- Every authenticated route checks the token and the active assignment first, runs in one transaction, and writes any required audit row in that same transaction. A failed request leaves no audit row.
- Job claim is one atomic SQL update: set driver and status where the job is still `PENDING` and unassigned, and return the row. The second request gets zero rows and a conflict message.
- Fare calculation runs on the server from `fare_matrix`. The app only shows the result.
- Upload URLs are short-lived signed URLs for private Storage buckets. The database stores relative object keys only.
- Rate limits guard one-time codes by phone and by IP.
- Completion is idempotent through `client_request_id`.

### 7.6 Mobile app

- One Expo app built on the latest stable Expo SDK in a monorepo, with shared packages for types, validation (Zod), and API client.
- Expo Router with a context gate, consumer routes, and driver routes. Driver routes stay locked until approval.
- TanStack Query for server data, Zustand for session and the offline queue, `expo-secure-store` for tokens.
- Each data screen has loading, error, empty, and content states. Failed saves keep the draft and allow retry.
- Native controls through `@expo/ui` where a component exists, `expo-image`, FlashList for long lists, and semantic colors (light and dark) per platform. No Tailwind on native.
- A development client is required from day one for push and background location.
- Tracking uses FCM push alerts plus a 15-second poll while the tracking screen is visible and the app is in the foreground. Polling stops when the screen is hidden. The driver's pending job list polls the same way while the driver is online and the screen is visible. Version 1 has no Supabase Realtime subscriptions; direct Realtime can be added later behind the data adapter.
- Navigation uses Google Maps or Waze deep links. The booking screen uses the barangay selector only; no in-app map in v1.
- Booking needs a live connection. Offline is limited to driver status updates and POD.

### 7.7 Offline POD flow

1. Driver captures signature and photo. The app compresses the photo on device to 300 KB or less.
2. The app writes the completion record to `expo-sqlite` with a UUID request key.
3. When signal returns, the queue asks the API for a signed upload URL, uploads the files, then calls the completion endpoint.
4. On success, local files are deleted. On retry, the same request key prevents duplicates.
5. If the job was cancelled or changed on the server, the app keeps the evidence and shows a conflict for the driver to resolve.

### 7.8 Admin portal and landing page

- **Admin portal (React + Vite):** role-gated screens for KYC review, GCash verification, COD settlement, manual reassignment, live delivery list, CSV export, and an audit log view for `super_admin`. All writes go through the API layer.
- **Landing page (Astro):** static service and contact page on Cloudflare Pages.

## 8. Calls made in this design

| Call | Reason | Cost if wrong |
|---|---|---|
| Parcel-only v1; merchant and organization tables only | Fits Option 1 budget and schedule | Client asks for more scope; needs new quote |
| One mobile app with a context picker | Matches one account, many roles; one store listing | Driver app needs its own listing later |
| API on Supabase Edge Functions | No extra infrastructure in v1 | Move to another host later; contract stays thin |
| Phone OTP via Semaphore, then Firebase custom token | Phone is the main sign-in in PH; avoids Firebase Phone Auth cost | Extra auth code to maintain |
| Latest stable Expo SDK, not 54–55 | Gets current native UI tools and avoids known regressions | Some SDK upgrade work before coding |
| Refined `role_assignments` with real tenant columns | Database enforces ownership and row shape with foreign keys and checks | More columns than a generic entity type; a new tenant type needs a migration |
| One admin sub-role per admin | Each audit row has one clear admin role | A person who needs two sub-roles needs a second account |
| Active context sent as `X-Context-Id` (assignment UUID) | Server re-checks current status on every call; switching roles needs no token refresh | One extra assignment lookup per request |
| Push plus 15-second polling, no Realtime in v1 | One API path; works on weak data; no websocket connection limit | Tracking can be up to 15 seconds behind between pushes; add Realtime later if asked |
| Booking needs a connection; driver sync works offline | Keeps fares and job state consistent | Customer cannot book from a dead zone |
| No in-app map in v1 | Saves map cost and API scope | Client may ask for a pin picker |
| Driver sees customer phone only after claim | Protects customer privacy | Driver must claim before calling |
| All three admin sub-roles in v1 | Screens are small; access is already split by role | Minor extra work |

## 9. Open questions for the client

1. Who pays the recurring fees: Supabase Pro, Expo Starter during sprints, SMS codes, Apple Developer, and the domain?
2. Is the Philippine business registered for a D-U-N-S number? This decides whether Play closed testing is required.
3. What is the exact zone tier and fare matrix for the 54 barangays?
4. Does the UI use English only, or English plus Filipino or Cebuano?
5. Should admins edit the fare matrix in the portal, or is a SQL update acceptable in v1?
6. Is an in-app map pin needed in v1, or is the barangay selector enough?

## 10. Implementation plan

The Milestone 1 task-by-task plan is at `docs/superpowers/plans/2026-12-24-milestone-1-foundation.md`. It covers the workspace, identity and role migrations with RLS tests, the API context check and audit log, private storage buckets, the 54-barangay seed, phone OTP sign-in, the mobile and admin skeletons, the landing page, and staging CI. Code starts only after that plan is approved.
