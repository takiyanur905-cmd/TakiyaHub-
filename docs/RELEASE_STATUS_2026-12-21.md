# TakiyaHub release status — 2026-12-21 (reconciled)

## Current state

- Repository: `takiyanur905-cmd/TakiyaHub-`
- Release PR: #4, base `main`, head `fix/seller-payable-net-earnings`.
- PR remains Draft/Open and is not merged.
- The connected Supabase project is `TakiyaHub` (`botosranvfrifjfudbtc`).
- Marketplace migrations 001–010 were applied during the owner-authorized conversion. Migration 011 (`profiles_self_update_column_grants`) was already applied; migration 012 (`seller_application_legal_documents`) was applied and immediately verified.
- Live migration history confirms both 011 and 012. Live catalog checks confirmed 13 public tables with RLS, the seller application documents table, identifier columns, private `seller-application-documents` bucket (10 MiB), and the six-argument seller application RPC ACL (authenticated allowed; anon denied).
- No payment, refund, payout, user signup, email, or money movement was performed by the migration 012 change.

## CI evidence

- Latest PR head: `3f9f1e4c11cd0cc08a7b67250b2de437a530c954`.
- Push workflow run `50696309814` completed successfully with all six jobs passing.
- Pull-request workflow run `50696313802` completed successfully with all six jobs passing on the same exact head.
- Passing jobs: `seller-net-payable-postgres-test`, `staging-payout-maker-checker-draft-test`, `static-checks`, `migration-release-gate`, `payout-maker-checker-postgres-test`, and `full-schema-postgres-release-gate`.
- The full-schema disposable PostgreSQL job applied migrations 001–012, ran global SECURITY DEFINER assertions, seller-evidence owner/admin RLS runtime checks, payout lifecycle/RLS checks, payment earning-recognition checks, cumulative partial-refund regression, and concurrent settlement race tests.
- The isolated Seller NET job passed payment/payout NET lifecycle, integrated refund debt/future NET payout, and Seller NET ledger release assertions.
- These are CI tests on disposable PostgreSQL fixtures. They do not prove the current Live main-schema payment RPC matches the owner's Seller NET policy, nor do they replace live JWT/Auth/email/browser/provider testing.

Current detailed review: `docs/PRIMARY_MARKETPLACE_SECURITY_DEFINER_REVIEW_2026-12-21.md`.

## Live SECURITY DEFINER review — static only

Read-only catalog and function-body inspection of the connected Marketplace project found 19 public SECURITY DEFINER functions:
- 14 authenticated-callable RPCs: `admin_advance_order`, `admin_review_seller_payout`, `apply_as_seller`, `can_read_digital_product_file`, `cancel_seller_payout_request`, `cancel_unpaid_order`, `create_order`, `get_entitled_product_file`, `get_seller_order_items`, `get_seller_payable_summary`, `is_admin`, `request_seller_payout`, `review_product_listing`, and `review_seller_application`.
- One trusted-backend-only RPC: `record_verified_order_payment` (service_role only; anon and authenticated denied).
- Three trigger functions: `capture_order_status_change`, `capture_seller_payout_event`, and `handle_new_user`.
- One internal helper: `ledger_transaction_is_balanced` (not browser-callable).

All 19 inspected functions had an empty/fixed `search_path` setting; none were executable by anon. Static body review found identity/role/ownership checks in the 14 authenticated-callable RPCs, seller payout approval-vs-settlement actor separation, and evidence checks in seller application approval. The warning count from Supabase Advisor is not itself proof of a vulnerability.

This is a static review, not an independent penetration test. No real customer, seller, inactive-user, or admin JWTs were used. Cross-user IDOR, role revocation/token refresh, invalid state, and dynamic Storage behavior still need runtime tests.

## Important accounting blocker

The main-schema payment RPC and the owner's confirmed accounting policy are not yet aligned:
- Current `record_verified_order_payment` treats `p_commission_minor` as a marketplace fee, credits income account `4000`, and credits sellers with gross less that fee.
- The confirmed policy defines the order commission field as the seller's NET payable. On payment, Seller NET must be credited to Seller Payable; the residual must be credited to `marketplace_retained_clearing` as an unclassified liability, not revenue.
- The separate Seller NET/refund draft targets a different Staging schema generation (`payments`, `journal_entries`, `journal_lines`, `commission_paisa`) and cannot safely be copied onto the current main schema without a schema/contract crosswalk.
- Multi-seller allocation of Seller NET is unresolved. Refund completion and cumulative partial-refund deltas are not implemented in the current main-schema payment lifecycle.

Therefore, no real payment, refund, payout, or seller transfer may be enabled. Do not apply the Staging-specific accounting draft to the primary project.

## Remaining release gates

1. Reconcile the main-schema payment/accounting contract to the confirmed Seller NET policy, including explicit multi-seller allocation, retained-clearing classification, and refund journal behavior. Add forward-only migration(s) and regression tests; do not rewrite already-applied migration history.
2. Complete role-isolated runtime RLS/RPC tests using disposable identities and JWTs: customer, seller, inactive account, admin, and two separate sellers/admins. Include wrong-role, cross-user ID, and role-change/token-refresh cases.
3. Complete real Auth signup, login, logout, password reset/recovery, session refresh, and email-delivery tests.
4. Complete desktop/mobile browser smoke tests, direct-route refresh, seller application document upload, admin review, product listing, order lifecycle, and private download checks.
5. Select and implement a payment provider only after the accounting contract is resolved; verify signed webhooks, idempotency, refunds, and settlement. Disclose any cost and obtain owner approval before paid services.
6. Complete independent security/accounting review before production release.
7. Configure the public Supabase URL and anon/publishable key in the frontend deployment configuration; never expose a service-role key.
8. Render hosting was selected by the owner, but no TakiyaHub Render service has been created/deployed and no user-facing URL is verified. Deployment requires the Render account connection and public frontend configuration.

## Actions already completed

- Live migration 011 verified.
- Live migration 012 applied and verified.
- CI workflow already includes migrations 001–012; its stale step label was corrected.
- Global SECURITY DEFINER boundary assertions were added to the disposable full-schema Release Gate.
- README and this release-status document were reconciled with the live project and current blockers.

**Release decision: NOT RELEASED.** PR #4 must remain Draft/Open until the accounting mismatch and the required runtime/security/browser gates are closed. Do not report 100% completion.
