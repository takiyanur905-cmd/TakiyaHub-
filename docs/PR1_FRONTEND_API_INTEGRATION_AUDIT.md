# PR #1 frontend and API integration audit

Date: 2026-12-20
Scope: read-only review of PR #1 `foundation/core-platform` frontend, API server, tests and contracts against current `main` and the connected TakiyaHub Supabase project.

## Decision

**Do not merge PR #1, deploy its API, or point its frontend at the current Supabase project yet.** The UI and API contain useful product/workflow work, but they target the PR's 19-migration schema generation. Current `main` and the live database are not that schema. This is an integration blocker, not a cosmetic issue.

## Verified integration mismatches

| Area | PR #1 frontend/API expects | Current main / live project | Result |
|---|---|---|---|
| Frontend architecture | React 19 + Vite + `src/main.tsx` | Bengali-first static `index.html`, `app.js`, `config.js`; no root `package.json` on main | Not a drop-in frontend replacement |
| User roles | `current_user_roles()`, role set includes `super_admin`, `finance_admin`, `content_admin`, `seller_admin`, etc.; PR migration adds `user_roles` | Live DB currently has profiles/game/demo-wallet tables; no marketplace role tables or marketplace RPCs | Authentication may work, but dashboard role lookup and privileged pages cannot work against live DB |
| Seller onboarding | `seller_profiles`, `submit_seller_application`, `admin_list_seller_applications` | Main migration generation uses `seller_applications`; live marketplace table absent | Seller workflow fails until contract/schema is reconciled |
| Payments | Frontend/API query `payments`; PR has manual-evidence approval workflow | Main uses `payment_records`; live marketplace payment table absent | API payment queue and browser finance queue fail |
| Payouts | API queries `payouts`; PR workflow includes proof/review | Main uses `seller_payout_requests` and its own settlement journal | Payout route is incompatible |
| Orders and money | PR uses `total_paisa`, PR status vocabulary and related feature/seller columns | Main uses `total_minor`, enum status and its own order/ledger model | Selects, filters, and writes will fail or mis-handle states |
| Ledger | PR uses `journal_entries` / `journal_lines` | Main uses `ledger_transactions` / `ledger_entries` | No safe SQL overlay; explicit mapping/rebuild required |
| Other domains | PR frontend/API calls `feature_catalog`, `commissions`, `refunds`, `digital_products`, `digital_product_deliveries`, affiliate/campaign RPCs | These objects are not present in the live project's 9 public tables; main's active migrations are a different schema generation | Feature pages are not live-ready |

The main branch README documents nine marketplace migrations as committed but not applied. The live Supabase project has 15 applied migrations and nine public tables for profiles/game/demo-wallet functionality; marketplace orders, seller, payment, ledger, payout and feature-catalog tables are absent. See `supabase/ops/migration_inventory_blocker.md` and `docs/PR1_MIGRATION_COMPATIBILITY_AUDIT.md` on main.

## Frontend findings

- PR #1 includes signup, login, logout, password recovery, profile, seller application, seller/admin/finance views and 18 revenue-stream navigation/data areas.
- The frontend directly invokes many Supabase table queries and RPCs. Its types and UI are tightly coupled to the PR schema, including `seller_profiles`, `payments`, `payouts`, `refunds`, `digital_products`, and PR-only RPCs.
- It cannot be safely copied into main as a single file while keeping the existing main schema and UI functional.
- Auth lifecycle is implemented in code but is not proven against the live project. There are zero live Auth users in the reviewed project, so signup/profile bootstrap, password recovery, role assignment and logout lifecycle have not been end-to-end tested.
- The app loads several unrelated datasets sequentially after sign-in; a failed/missing RPC or table can leave multiple dashboard sections unavailable. This should be tested after schema alignment, not patched with mock data.

## API security and implementation findings

Positive controls observed:
- Validates bearer JWT with Supabase `auth.getUser(token)`; actor ID is derived from the verified user, not accepted from request body.
- Uses anon key plus the user's bearer token, not a service-role key.
- Helmet, explicit single-origin CORS, JSON body size limit, global rate limit, Zod input validation, owner filters on customer/seller reads.
- Admin endpoints generally call `current_user_roles()` and apply role allowlists; payment/refund/payout decisions are delegated to RPCs.

Blocking findings:
1. **API schema is PR-specific:** routes query `payments`, `payouts`, `seller_profiles`, `feature_catalog`, `commissions`, `refunds` and PR-only RPCs. These do not match current main/live schema.
2. **No trusted payment webhook implementation:** payment review/evidence endpoints exist, but the API environment has no provider webhook secret/configuration or signature-verification route. The API must not be treated as payment verification or be used to accept customer funds.
3. **No service-role boundary for trusted provider events:** the API currently only has `SUPABASE_ANON_KEY` and user JWT clients. A future webhook worker needs a separately isolated secret and signature verification; never put that secret in the browser.
4. **Admin list query exposure depends entirely on RLS:** some admin reads query tables directly after role lookup. Confirm table RLS and policies independently; the PR's intended role check is not a substitute for RLS.
5. **Payout endpoint semantics are unsafe to enable without independent review:** `admin_review_payout` accepts a `paid` decision with an optional proof URI. Verify the SQL enforces externally verified transfer evidence and dual control before exposing this action.
6. **Generic error middleware / shutdown / server startup and all route branches still require complete build, runtime, and negative-role testing.** Existing tests mostly assert unauthenticated responses and skip authenticated cases when test tokens are absent.

## Test evidence and limits

- PR workflow previously passed frontend build, API build/smoke and static schema checks; these are build-level results only.
- `server/test/api.test.ts` is a remote API test harness. It uses optional environment tokens; many authenticated tests return early when tokens are absent. Therefore a green run can still skip important authorization and cross-account assertions.
- `docs/INTEGRATION_TEST_PLAN.md` explicitly lists 102 planned checks and says they are not claims of execution.
- No live Auth customer/seller/admin test users, no marketplace tables, no payment provider, no deployed API/browser end-to-end evidence were available in this audit.
- No Supabase writes, migration application, payment action, payout action, deployment, or secrets access was performed.

## Safe completion path

1. Keep PR #1 draft and unmerged.
2. Select one canonical schema generation. Current main's nine-migration marketplace model is the candidate already documented on main; do not mix PR #1's 19 migrations into it.
3. Produce a reviewed mapping for each of the 18 feature domains: table, owner column, status lifecycle, money unit, RLS policy, RPC and frontend/API contract.
4. Port frontend screens in small vertical slices against the canonical schema, retaining main's existing app until each slice builds and passes tests.
5. Rebuild API routes against canonical table/RPC names. Keep provider webhook verification separate from user-session routes; no real payment or payout activation before independent review.
6. Run required migrations only on an isolated staging project after backup and review. Create customer, seller and admin test users, then execute role/RLS, concurrency, lifecycle and browser tests with real test tokens.
7. Merge only after the staging release gate passes and branch history is reconciled.

## Release status

**Not complete / not deployable for marketplace transactions.** This audit completes the current code-integration review batch, not the overall TakiyaHub release. The blocking items above are real dependencies; marking them done without schema alignment and live tests would be misleading.
