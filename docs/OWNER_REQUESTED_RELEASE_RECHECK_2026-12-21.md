# Owner-requested remaining work — live recheck (2026-12-21)

## Work completed in this pass
- Re-queried the connected Supabase project inventory. `TakiyaHub` (`botosranvfrifjfudbtc`) and `TakiyaHub-Staging` (`gfayftyjrbpxnajxtcve`) are both ACTIVE_HEALTHY.
- Re-checked the primary `TakiyaHub` live schema. It now contains the Marketplace main-contract tables (`profiles`, `seller_applications`, `products`, `product_files`, `orders`, `order_items`, `seller_payout_requests`, `ledger_transactions`, `ledger_entries`, etc.). All 14 public tables have RLS enabled; zero public tables were found without RLS.
- Confirmed the primary project's current migration history includes Marketplace migrations 001–010 and later seller-document work. The branch-only Seller NET migration 013 remains unapplied.
- Confirmed live counts are zero for orders, order items, payment records, ledger transactions, ledger entries, and seller payout requests. The five ledger accounts exist.
- Confirmed there are currently zero Auth users in the primary project. Therefore real customer/seller/admin login and role tests cannot yet be performed against live identities.
- Confirmed the live primary project has no refund/refund-request table, no refund RPC, and no seller-payable-events table. A live refund lifecycle cannot be completed by merely enabling a UI button.
- Reviewed live payout RPC source: it requires an active admin, a prior approval, a different admin for settlement, a verified external transfer reference, sufficient seller-liability balance, and a balanced clearing journal. It records a transfer that already happened; it does not send money.
- Replaced the standalone fake-data `admin.html` prototype with a redirect to the authenticated main app. The previous prototype's metrics and approval buttons were only local demo behavior.
- Re-checked the current Supabase issue/advisor report: 14 authenticated-callable SECURITY DEFINER functions are flagged for manual review. Their existence is not by itself proof of an exploit; every function needs a body/role/ownership review. All 14 public tables have RLS.

## Decisions still required
1. Marketplace fee/commission basis and rate are not configured. Do not infer a percentage from the column name `commission_minor`. The existing forward migration treats `p_commission_minor` as total Seller NET payable and books the residual as an unclassified liability, not Marketplace income. Owner must approve a fee model/rate before automated calculation or payment activation.
2. Confirm the canonical target remains the primary `TakiyaHub` main Marketplace schema. Do not copy the older Staging schema into it or point the current frontend at Staging.

## Release blockers
- Migration 013 (Seller NET payable posting) is branch-only. It has passed disposable PostgreSQL CI, but is not applied live.
- Main-schema refund tables/RPCs, per-seller refund allocation, cumulative partial-refund delta posting, seller-payable debt recovery, idempotency, and refund maker-checker controls are not implemented live.
- The live payout routine is maker-checker guarded but depends on Seller Payable accrual; that accrual is not yet live until migration 013 is reviewed and applied.
- Real Auth/RLS/RPC testing is blocked because the project currently has zero Auth users. Tests must use disposable customer, seller, inactive admin, active admin A and active admin B identities.
- No live browser acceptance was performed. Desktop/mobile route refresh, signup/login/logout/password reset, seller onboarding, listing moderation, checkout, refund, payout, and private file delivery remain unverified.
- The current Admin app has authenticated seller/product/order/payout queues. User management and refund workflows are not complete. The standalone demo has been disabled; no fake approval actions remain.
- Payment provider/webhook verification and actual transfer integration are not configured. No payments, refunds, payouts, emails, or user signups were initiated.
- Digital file upload/download and payout settlement remain fail-closed in the frontend.

## Current CI evidence
The previously observed workflow run `50722539227` passed all five jobs on commit `284e5b9fcfbe90ba1c3ea0107b1fd0a11d968bad`. The admin.html replacement in this pass creates a new commit and triggers a new run; check the latest Actions run before relying on CI status.

## Safe next sequence
1. Obtain the owner-approved fee model/rate.
2. Complete and test migration 013 plus a forward-only main-schema refund/payable lifecycle migration in disposable PostgreSQL.
3. Review every flagged SECURITY DEFINER function and remove only grants that are not required by authenticated app flows.
4. Apply migrations to live only after backup/rollback plan, successful full-schema tests, and explicit owner authorization.
5. Create separate disposable Auth identities and run real JWT/RLS/RPC and browser acceptance tests.
6. Configure provider and signed webhook only after accounting and refund release gates pass; any paid provider needs cost disclosure and owner approval.
7. Keep production release blocked until mobile/desktop browser tests, security review, and final reconciliation pass.

## Explicitly not done
No live schema or data was changed in this pass. No migration was applied, no grant or policy changed, no account was created, no payment/refund/payout was initiated, no provider was connected, and no paid service was enabled.
