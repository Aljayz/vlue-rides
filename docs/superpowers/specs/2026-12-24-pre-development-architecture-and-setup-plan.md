# Pre-Development Architecture, Convenience, Stack, and Setup Plan

- **Date:** 2026-12-24
- **Status:** Draft for review
- **Companion documents:** `2026-12-24-regional-courier-platform-design.md`, `Regional Courier Platform Implementation Plan.md`
- **Rule:** This document is a plan only. No application code starts until it is approved.

## Project Context

| Item | Value |
|---|---|
| **App summary and core goal** | A parcel courier platform for Trento, Bunawan, Santa Josefa, and Loreto in Agusan del Sur (54 barangays). Customers book a parcel by barangay, see a fare, and pay by GCash or cash on delivery (COD). Approved drivers claim jobs, update status, and capture Proof of Delivery (POD), even offline. Admins verify drivers, review GCash references, settle COD cash, reassign jobs, and export reports. One account can hold several roles (customer, driver, admin). Version 1 ships parcel service only. |
| **Who uses it** | Customers (phone sign-in), drivers (phone sign-in, approved after KYC), admins (email sign-in on the web). Merchant and enterprise roles exist in the schema but have no v1 screens. |
| **Target platforms** | Android (Option 1). iOS added in Option 2. Web admin portal and public landing page. |
| **Expected scale and traffic (assumed, not confirmed)** | 1,000–3,000 registered users in year 1. Peak 50–150 concurrent users. 100–500 deliveries per day. 200–1,000 POD images per day at 300 KB or less. Under 1 GB database in year 1. API peaks near 5 requests per second with bursts to 30. |
| **Key constraints** | Option 1 budget ₱200,000 and 18–20 weeks. Option 2 ₱320,000 and 22–24 weeks. Small team. Free cloud tiers during development; Supabase Pro ($25/month) at launch. Weak mobile data in outer barangays. Google Play closed-test rule and target API level. Communication in English, Filipino, or Cebuano is still open. |

## Risky Assumptions and Missing Information

| # | Assumption or gap | Risk | Action before build |
|---|---|---|---|
| 1 | Scale numbers above are my estimates. | Wrong data size or plan tier. | Confirm delivery volume with the client. |
| 2 | The repo host is GitHub, with GitHub Actions and branch protection. | CI plan changes. | Confirm repo host in week 1. |
| 3 | The client business is not yet registered for a D-U-N-S number. | Play closed testing (12 testers, 14 days) may delay launch. | Check business registration in week 1. |
| 4 | A payer exists for recurring fees (Supabase Pro, Expo Starter, SMS, Apple, domain). | Service pause or surprise bills. | Name the payer before week 1. |
| 5 | The 54-barangay list, zone tiers, and fare matrix come from the client. | Wrong fares and zones. | Client signs off the seed data. |
| 6 | The PSGC barangay list may have changed since the plan was written. | Missing or renamed barangays. | Check against the latest official PSGC list. |
| 7 | Supabase Edge Functions can import shared TypeScript packages in the npm workspace. | Skeleton step may need an import map or a relative import. | Prove this in the walking skeleton before feature work. |
| 8 | Semaphore sender name and account are approved for one-time codes. | Sign-in blocked at launch. | Test real OTP delivery to Globe, Smart, Sun, and Dito early. |
| 9 | No in-app map in v1. Booking needs a live connection; only driver actions queue offline. | Client may want an offline booking or map pin. | Confirm in design review. |
| 10 | Supabase region is Southeast Asia (Singapore) for low latency from Agusan del Sur. | Higher latency if wrong. | Measure from a field device in week 1. |
| 11 | Expo SDK: use the latest stable SDK at build time, not the 54–55 pins in the old plan. | Some plan text is out of date. | Pin once, then use `expo install --fix`. |
| 12 | Recurring pricing figures in the old plan came from blog sources. | Wrong cost quote. | Re-check official pricing pages before sharing with the client. |

## 1. User and Developer Convenience Strategy

### 1.1 End-user convenience

- **No passwords.** Phone number plus a 6-digit Semaphore one-time code. One tap on the code suggestion where the OS supports it.
- **One login, many roles.** After sign-in, the app opens the user's context directly. If they hold two or more active roles, a context picker appears. Driver screens stay hidden until approval.
- **No address typing.** Origin and destination come from a cached 54-barangay selector grouped by town and zone tier. This also removes geocoding fees.
- **Fare before payment.** The server calculates and returns the fare before checkout. The price does not change after booking.
- **Payment choices that match reality.** GCash reference entry with a clear "pending verification" state, or COD. No card flow in v1.
- **Offline-safe driver work.** Status updates and POD photos queue without signal. The screen shows "queued", "uploading", "sent", or "needs attention". Evidence is never lost on failure.
- **Navigation in one tap.** Buttons open Google Maps or Waze to the pickup or drop-off point. No in-app turn-by-turn.
- **Simple tracking.** The customer gets push alerts at each status change. While the tracking screen is open, it refreshes every 15 seconds and stops when the screen is hidden.
- **Forms keep drafts.** A failed save keeps the input, shows the error, and allows retry. Repeat taps do not create duplicate records.
- **Platform-native feel.** Real platform controls, semantic colors in light and dark mode, readable large text, and touch targets of 44 points or more.

### 1.2 Operational and business convenience

- **Admin queues.** Badge counts for pending KYC, pending GCash references, and open COD remittances.
- **Fast lookup.** Search by tracking code, phone number, or GCash reference. A delivery timeline shows every status event and who caused it.
- **Manual dispatch control.** Reassign or cancel any job with a required reason. The action lands in the audit log.
- **Automatic ledgers.** Completed COD jobs add to the driver's daily expected COD total. GCash references are unique in the database, so a reference cannot be reused.
- **CSV export.** Municipality volume, sales, COD, and driver totals export directly from the portal.
- **Support-ready errors.** Every API error shows a request ID. An admin can match that ID to API logs and Sentry.
- **Zero-downtime updates.** Web fixes deploy without a window. JavaScript fixes reach apps outside the store review cycle. Database changes use an expand-then-contract rule so old and new code work at the same time.

### 1.3 Developer and maintenance convenience

- **Type safety end to end.** TypeScript in strict mode across mobile, web, API, and shared packages. One shared validation library (Zod) defines every request and response shape. Database row types are generated from migrations.
- **Clear boundaries.** Three layers with one job each:
  - **UI:** screens, components, theme. No vendor SDK calls.
  - **Domain:** pure rules for fares, delivery status changes, money in centavos, and role permissions. No network or database calls.
  - **Data adapters:** API client, secure token storage, SQLite queue, push registration. This is the only place vendor SDKs appear.
- **Swappable services.** The server keeps business rules outside vendor code. Files are stored by relative object key. Moving to AWS later changes the adapters, not the rules.
- **Simple local setup.** One repository, npm workspaces, local Supabase stack through its CLI, and one command per app.
- **Automated checks.** Every change runs type-check, lint, unit tests, database rule tests, and app builds before merge.

### 1.4 Trade-offs and guardrails

| Convenience | Tension | Guardrail |
|---|---|---|
| Phone code sign-in, no password | SMS costs, fake requests, SMS delivery delays | Codes expire in 5 minutes, 6 digits, rate limits per phone and IP, attempt cap, no account-existence hints in messages |
| Optimistic UI (claim and status look instant) | Wrong state if the server rejects | Server is always the source of truth; show "pending" state; on reject, restore the true state with a clear message |
| Offline driver queue | Duplicate records, stale conflicts | Unique client request ID, retry with backoff, server status check, conflict screen keeps the evidence |
| One app with role switching | Bigger app, risk of showing the wrong data | Role routes gate on server-verified context; every API request re-checks the active assignment |
| OTA JavaScript updates | Store policy risk and bad releases | JS-only fixes; no new native features; staged channels; rollback to the prior update |
| Free tiers until launch | Supabase pauses after 7 idle days; Expo build queues | Scheduled database dumps; Supabase Pro before real customers; Expo Starter during release weeks |
| Push plus 15-second polling for tracking | Less instant than websockets, more requests | Poll only while the tracking screen is visible and only for the user's active delivery; add scoped realtime later if needed |
| One admin portal with all operations | One mis-tap can change money records | Sub-role limits, required reason on cancel or reassign, append-only audit log for every sensitive action |
| Fewer dependencies (no in-app map, no payment gateway) | Client may ask for more later | Written scope list; extras become new scope and quote |
| Soft deletes and append-only logs | More storage, more code paths | Small data volume; keeps money and audit records intact |

## 2. Recommended Tech Stack

### 2.1 Client and frontend

| Layer | Pick | Why it fits | Alternatives rejected |
|---|---|---|---|
| Mobile app | One Expo app (React Native, TypeScript, latest stable SDK), Expo Router | One codebase for Android and iOS, one login with context switching, cloud iOS builds in Option 2, first-party OTA updates | Flutter (splits language from web and API, third-party OTA); bare React Native (slower setup, no OTA) |
| Mobile state | TanStack Query for server data; Zustand for session and offline queue | Cache, retries, and refetch rules come built in; small store for app state | Redux Toolkit (more setup); React Context for everything (extra re-renders) |
| Mobile storage | `expo-sqlite` for the offline queue; `expo-secure-store` for tokens | SQLite survives restarts and holds media metadata; SecureStore protects tokens | AsyncStorage (not secure, wrong tool for queues); WatermelonDB (extra native layer) |
| Mobile UI | Native controls through `@expo/ui` where the component exists; native tabs; `expo-image`; FlashList; semantic colors from `expo-router`; inline styles | Native look, light and dark mode, fast long lists; matches Expo skill rules | Tailwind or any CSS framework on native (not supported natively; conflicts with native styling) |
| Motion | Reanimated and Gesture Handler, used sparingly | UI-thread animation, keyboard-safe forms | Core `Animated` (weak gesture support) |
| Device features | `expo-location` with background task, `expo-notifications` with FCM, `expo-image-manipulator` for compression, `expo-linking` for Maps/Waze | Standard Expo modules; needs a development client | Expo Go (no remote push on Android, no background location) |
| Admin portal | React + Vite + TypeScript SPA, React Router, TanStack Query, TanStack Table, Tailwind | Static SPA fits Cloudflare Pages; commercial use allowed on free tier | Next.js (server rendering not needed; adds hosting complexity) |
| Landing page | Astro static site | Static HTML, fast, free on Cloudflare Pages | Next.js or Vite SPA (more weight for one page) |

### 2.2 Backend and API layer

| Layer | Pick | Why it fits | Alternatives rejected |
|---|---|---|---|
| API runtime | Supabase Edge Functions (Deno, TypeScript), HTTP JSON routes under `/v1` | No extra infrastructure in v1; lives beside the database; rules stay portable | Cloudflare Workers (good Plan B, extra service now); Firebase Functions (needs paid Blaze plan); own server (ops burden) |
| API style | REST with JSON | Simple, portable, easy to cache and test | GraphQL (extra layer for a small team); tRPC (couples client and server runtime) |
| Validation | Zod schemas in a shared package, applied on client and server | One source for request and response shapes | Manual checks (drift between client and server) |
| Rate limiting | Postgres counter table with atomic upsert; per-phone and per-IP limits on sign-in codes | No extra vendor; inside the same transaction as the code request | Redis service (extra cost and service) |
| Push | FCM HTTP v1 sent from the API layer | Free, unlimited, works on Android and iOS | Expo Push Service (adds a hop; can be revisited) |

### 2.3 Authentication and authorization

| Layer | Pick | Why it fits | Alternatives rejected |
|---|---|---|---|
| Identity | Firebase Auth. Phone one-time code through Semaphore, then a Firebase custom token. Email and password for admins | Free up to 50,000 monthly active users; avoids Firebase Phone Auth billing; identity bridge already in the design | Supabase Auth with SMS (higher PH SMS cost); Auth0 or Clerk (paid; scale limits) |
| Session | Firebase ID token in a Bearer header; refresh in a single flight on the client | Standard, short-lived, no server session store | Own session cookies (mobile-unfriendly) |
| Authorization | Postgres `role_assignments` as the truth. API checks the active context on every request, then sets transaction-local variables for row-level security (RLS: database rules that limit which rows each role can read) | Switching roles does not need a token change; the client cannot grant itself a role | Roles in Firebase custom claims (slow refresh, stale after suspend); UI-only checks |
| Database access | API connects as a dedicated role that does not bypass RLS. Migrations use a separate owner role | RLS applies even inside the API transaction | Service-role key in the API (bypasses every rule) |

### 2.4 Database and storage

| Layer | Pick | Why it fits | Alternatives rejected |
|---|---|---|---|
| Primary data | Supabase Postgres (Singapore region) | Correct transactions for job claiming, money ledgers, and audit; standard SQL for the AWS move | Firestore (weak multi-row rules, per-read billing); Realtime Database (tree data, poor for ledgers) |
| File storage | Supabase Storage private buckets, S3-compatible, signed upload and download URLs made by the API | Stores relative keys; direct S3 migration path; no image-transform feature used | Cloudflare R2 (good later option if egress grows); public buckets (unsafe) |
| Caching | Client cache via TanStack Query; HTTP cache only on the landing page; no server cache in v1 | Data volume is small; simplest correct path | Redis or CDN API cache (extra moving parts) |
| Query and index rule | Index foreign keys, status plus town filters for pending jobs, `(customer_id, created_at)` for history, unique tracking code, unique GCash reference, composite unique idempotency keys | Keeps the common lists fast at small scale | Unindexed scans or premature partitioning |
| Realtime | FCM push plus 15-second poll while the tracking screen is open | One API path; works on weak data; no websocket connection limit | Supabase Realtime (add later behind the same data adapter), Firestore presence |

### 2.5 Hosting, CDN, and observability

| Layer | Pick | Why it fits | Alternatives rejected |
|---|---|---|---|
| Web hosting | Cloudflare Pages for admin and landing, with preview URL per pull request | Commercial use on free tier, no static bandwidth cap, instant rollback | Vercel Hobby (bans commercial use) |
| API and database hosting | Supabase cloud (staging and production projects) plus local CLI stack | One platform for database, functions, and storage | Separate providers for each |
| Error tracking | Sentry (free tier) for mobile, web, and Edge Functions | One tool, release tags, request ID link | Firebase Crashlytics (needs extra native Firebase modules) |
| Logs | Structured JSON logs with request ID; no phone numbers or addresses; 30-day retention | Easy support matching; low cost | Raw console logs or logging full payloads |
| Uptime and performance | Health endpoint probed every 5 minutes; Sentry traces on slow API routes; Supabase database advisors | Simple baseline for a small team | Full APM suite (cost) |
| DNS and CDN | Cloudflare DNS. Landing page cached at the edge; private API responses not cached | Free and fast for static files | — |

### 2.6 Portability and scaling path

| Phase 1 (launch) | Phase 2 (scale trigger) | How the move stays cheap |
|---|---|---|
| Supabase Postgres | Amazon RDS or Aurora PostgreSQL | Standard SQL migrations and `pg_dump`; no vendor stored procedures for business rules |
| Supabase Storage | Amazon S3 and CloudFront | Relative object keys; swap only the signed URL adapter |
| FCM | Amazon SNS, or keep FCM | Push sits behind one notifier interface |
| Firebase Auth | Amazon Cognito, or keep Firebase Auth | `firebase_uid → user_id` bridge already exists |
| Supabase Edge Functions | AWS ECS or Lambda in a private network | Domain rules live in a shared package; only the HTTP shell changes |

Move to Phase 2 only when one of these is true: over 500 realtime or polling loads, sustained egress bills above the Pro tier, a compliance requirement, or database size near the Pro limit.

## 3. Pre-Development Setup and Architecture Blueprint

### 3.1 Repository and folder structure

One repository. Use npm workspaces because Expo and EAS support it with the least friction. Inside each app, keep UI, domain rules, and vendor adapters separate.

```text
.
├── apps/
│   ├── mobile/                 # Expo app: consumer and driver contexts
│   │   └── src/
│   │       ├── app/            # routes only (Expo Router)
│   │       ├── features/       # auth, context picker, consumer, driver
│   │       ├── components/     # shared UI
│   │       ├── services/       # api client, secure storage, sqlite queue, push, location
│   │       └── theme/          # colors, spacing, type scale
│   ├── admin/                  # React + Vite role-gated portal
│   └── landing/                # Astro static site
├── packages/
│   ├── contracts/              # Zod request/response schemas, error codes, role names
│   ├── domain/                 # pure fare rules, status machine, permission map, centavo math
│   ├── api-client/             # typed fetch wrapper: token, context header, retries, errors
│   ├── server/                 # API handlers and data access (imported by Edge Functions)
│   └── config/                 # base tsconfig, eslint, prettier, env templates
├── supabase/
│   ├── functions/              # thin HTTP entry points per route
│   ├── migrations/             # ordered SQL migrations, one concern per file
│   ├── seed/                   # barangays, admin bootstrap, fare sample
│   └── tests/                  # RLS and constraint tests
├── docs/                       # design, this plan, runbooks, ADRs
└── .github/workflows/          # checks, deploy, release
```

Rules that keep the boundaries real:

- Routes in `app/` hold no business logic and no vendor SDK calls.
- Only `services/` may import a vendor SDK (Firebase, SQLite, notifications, location).
- `domain` and `contracts` import no framework or vendor code. They are usable in mobile, web, and Edge Functions.
- Edge Function files stay thin. They parse, call a handler in `packages/server`, and return JSON.
- No shared code is copied between apps. If two apps need it, it moves to `packages/`.

### 3.2 Environment and secrets strategy

| Environment | Database and API | Auth | Web | Mobile build |
|---|---|---|---|---|
| `local` | Supabase CLI stack on the laptop | Firebase `dev` project (real sign-in) | Vite dev server, Astro dev server | Expo dev client pointed at local API |
| `staging` | Supabase staging project (Singapore) | Firebase `dev` project | Cloudflare Pages preview and staging | EAS `preview` channel (internal APK/AAB; TestFlight in Option 2) |
| `production` | Supabase production project (Pro plan at launch) | Firebase `prod` project | Cloudflare Pages production domain | EAS `production` channel and store builds |

Secrets rules:

- **Client-visible values** use the `EXPO_PUBLIC_` prefix (API URL, Firebase web config, environment name). They are not secrets. No write-access key ever gets this prefix.
- **Server secrets** live only in Supabase Edge Function secrets: Firebase service account, Semaphore API key, Storage S3 access keys, Sentry DSN, and the API database role password. Keep separate values for staging and production.
- **CI secrets** live in GitHub Actions secrets. Mobile build secrets live in EAS environment variables or files.
- `.env.example` lists every key with blank values and stays in git. `.env*` files stay out of git.
- Every production secret is generated at least 24 characters long and rotated at handover. No personal root credentials are shared.

### 3.3 Reliability and speed baselines

**Data modeling and migrations**

- All schema changes are SQL files in `supabase/migrations`, applied in order. Never edit an applied file.
- One migration holds one concern. A new table and its RLS policies ship in the same migration. No table exists without RLS enabled and explicit grants.
- Expand-then-contract for live changes: add nullable column or new table, deploy code that writes both or reads new, backfill, then remove old after one release.
- Seed data (54 barangays, admin bootstrap, sample fares) is separate from schema and safe to run twice.
- A database dump runs daily for staging and before every production migration. Restore is tested once before launch.
- Money columns are integer centavos. Files are relative object keys. Update timestamps use one trigger rule per table.

**Network resilience**

| Rule | Value |
|---|---|
| Client request timeout | 10 seconds |
| Automatic retries | Only safe reads and network errors. Two retries with 1, 2, 4 second backoff plus random jitter. Never retry a 4xx except 429, which respects `Retry-After` |
| Idempotency | Booking create and delivery completion carry a client-generated request ID. The database has a unique key per customer and request. Same key returns the same result; a different body under the same key returns a conflict |
| Offline queue | One ordered queue per driver in SQLite. States: queued, uploading, sent, blocked. Server rejection moves the item to "needs attention" and keeps files and data |
| Polling | Pending job list every 15 seconds while a driver is online and the screen is visible. Active delivery tracking every 15 seconds while visible. Stop on background |
| Uploads | Compress photos on device to 1280 pixels on the long edge and 300 KB or less. Signed upload URL expires in 5 minutes; download URL in 10 minutes |
| Sign-in codes | 6 digits, 5-minute expiry, one active code per phone, 3 requests per 15 minutes per phone, hourly IP cap, 5 tries per code |
| Push fallback | Push arrives out of order or late: refetched data always wins over a push message |

**Security and access control**

- RLS on every table, default deny, one policy per role and active context. Tested as part of the migration check.
- API checks the Firebase token against rotating public keys, loads the user, and rejects any request whose active assignment is missing or not approved.
- Every write validates its body with the shared Zod schema, rejects unknown fields, and limits body size.
- Private storage only. The server picks object paths from IDs. Clients cannot choose paths or overwrite other files.
- Audit rows are written in the same transaction as the change. The table has no update or delete rights for any role.
- Logs mask phone numbers and omit addresses and tokens. Request IDs tie client errors to server logs.
- No public API response reveals whether a phone number or account exists.
- Admin portal requires a `super_admin`, `kyc_reviewer`, or `support_agent` assignment. UI hiding is never the only gate.
- Before launch: privacy policy, Data Safety form, in-app account deletion request, and a 16 KB page alignment check on Android native libraries.

### 3.4 CI/CD and quality gates

| Gate | Tool | When | Blocking |
|---|---|---|---|
| Format and lint | Prettier, ESLint | Every pull request | Yes |
| Type check | TypeScript strict, all workspaces | Every pull request | Yes |
| Unit tests | Vitest for domain, contracts, and API handlers | Every pull request | Yes |
| Database rule tests | Supabase CLI local Postgres with RLS and constraint tests, plus claim concurrency test | Every pull request | Yes |
| Build check | Admin and landing build, Expo export check | Every pull request | Yes |
| Web preview | Cloudflare Pages preview | Every pull request | No |
| Staging deploy | Staging migrations, Edge Functions, web to staging; mobile preview update | Merge to `main` | — |
| Production release | Manual approval and version tag | Release | — |

Release and rollback rules:

| Item | Release path | Rollback path |
|---|---|---|
| Database | Apply expand-only migration, then code | Forward fix or restore the pre-migration dump. Never run automatic down migrations |
| Edge Functions | Deploy from tagged commit | Redeploy the previous tagged commit |
| Admin and landing | Cloudflare Pages production deploy | Cloudflare one-click rollback to prior deployment |
| Mobile JS | EAS Update to `production` channel in a staged rollout | Republish the prior update to the channel |
| Mobile native | EAS Build to Play internal track, then staged rollout; TestFlight in Option 2 | Halt Play rollout; fix forward with a new version |
| Store rule | No OTA change that alters primary purpose or adds native features | — |

### 3.5 Initialization checklist (walking skeleton)

Execute in order after this plan is approved. Do not build features until the walking skeleton is green.

**Step 0 — Accounts and decisions**

- [ ] Confirm repo host (GitHub assumed), payer for recurring fees, and client sign-off on seed data.
- [ ] Create the GitHub organization and empty repository with branch protection on `main`.
- [ ] Create a Supabase organization and two projects (staging, production), region Singapore.
- [ ] Create Firebase projects for `dev` and `prod`. Enable Auth and FCM. Stay on Spark. Do not enable Phone Auth.
- [ ] Create Cloudflare account for Pages and DNS. Create Expo organization. Create Semaphore account. Create Sentry projects.
- [ ] For Option 1: start Google Play Console registration. For Option 2: start Apple Developer enrollment.
- [ ] Confirm the Supabase plan allows both cloud projects; if not, use staging as dev and pause production creation until launch.

**Step 1 — Repository and workspace**

- [ ] Pin Node LTS in `.nvmrc` and `engines`. Enable npm workspaces in root `package.json`.
- [ ] Create `packages/config` with base TypeScript strict config, ESLint, Prettier, and `.env.example`.
- [ ] Create `packages/contracts` and `packages/domain` with a placeholder test to prove test wiring.
- [ ] Add `.gitignore` for env files, build output, `.expo`, and local Supabase data.

**Step 2 — Local database and first migration**

- [ ] Run `npx supabase init`, then `npx supabase start` (local Postgres, API, and Studio).
- [ ] Write the first migrations: `users`, tenant tables (`merchants`, `merchant_stores`, `organizations`, `organization_cost_centers`), `role_assignments`, `driver_profiles`, and `audit_logs`, with constraints, indexes, RLS enabled, explicit grants, and a dedicated non-bypass API role.
- [ ] Write seed for one `super_admin` test user and one `consumer` test user.
- [ ] Add the database rule tests for self-read, super-admin read, and audit no-update/no-delete. Run them and see them pass.
- [ ] Generate database row types into `packages/contracts`.

**Step 3 — Edge Functions skeleton**

- [ ] Create Edge Function routes: public health check and authenticated "who am I" that verifies the Firebase token and returns user plus approved contexts.
- [ ] Prove the shared workspace package import works in the Edge Function runtime. If not, add an import map or relative path and record the decision.
- [ ] Add structured logging with request ID and a Sentry hook.
- [ ] Set staging secrets: Firebase service account, database API role URL, Sentry DSN.
- [ ] Deploy to staging and confirm the health check passes.

**Step 4 — Mobile skeleton**

- [ ] Scaffold `apps/mobile` with Expo TypeScript. Add Expo Router, TanStack Query, Zustand, Zod, `expo-secure-store`.
- [ ] Create theme tokens (semantic colors for light and dark, spacing, type scale).
- [ ] Build one sign-in screen for the test user. The walking skeleton may use a Firebase email and password test account; Milestone 1 replaces it with phone code sign-in (plan Task 9).
- [ ] Build the session gate and context screen: loading, error, no-context, and ready states.
- [ ] Wire the API client: token header, active context header, timeout, retry, request ID on errors.
- [ ] Build the local development client and run it on a physical Android device. Confirm sign-in reaches staging through the API and reads the database under RLS.

**Step 5 — Admin skeleton**

- [ ] Scaffold `apps/admin` with Vite React TypeScript, React Router, TanStack Query, Tailwind.
- [ ] Add admin email sign-in, role gate, and a read-only "who am I" page showing active context.
- [ ] Connect to the same staging API.

**Step 6 — Landing skeleton**

- [ ] Scaffold `apps/landing` with Astro. Add one placeholder page and the health of the build.

**Step 7 — CI and deploys**

- [ ] Add the pull-request workflow with lint, type check, unit tests, database rule tests, and builds. Confirm it fails on a deliberate type error, then revert.
- [ ] Add the staging deploy workflow on merge to `main`.
- [ ] Deploy the admin and landing skeletons to Cloudflare Pages. Confirm the preview URL works.
- [ ] Verify one rollback path: Cloudflare Pages rollback and EAS Update rollback.

**Step 8 — Walking skeleton exit check**

- [ ] A test user signs in on the Android dev client, calls the API, and sees only their own row under RLS.
- [ ] An audit row is created on context switch and cannot be updated or deleted by any role.
- [ ] The admin portal signs in and shows the same user's admin context, or is correctly rejected when no admin assignment exists.
- [ ] The landing page is live on Cloudflare Pages.
- [ ] Lint, type check, tests, and builds pass in CI on `main`.
- [ ] Staging secrets are not present in the repo or in any mobile bundle. Search the exported bundle to confirm.
- [ ] Latency from a field phone in Agusan del Sur to the Singapore API is measured and recorded.

After this checklist passes, write the task-by-task plan for Milestone 1 features (phone OTP, full role schema, Storage buckets, and seed data) and start feature work.
