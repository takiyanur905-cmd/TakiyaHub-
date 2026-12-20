# TakiyaHub security release gate — Edge download, refunds and live advisories — 2026-12-20

## Scope
Read-only review of live Supabase issue checks, selected function definitions, download Edge Function source, RLS flags, and existing repository audit. No changes were made.

## Fresh Supabase security issue counts
- TakiyaHub-Staging: 32 WARNING findings of type `authenticated_security_definer_function_executable`.
- Primary TakiyaHub: 5 WARNING findings of the same type.
- Staging critical security findings: 0 returned by the current critical-severity check.
- The warning is not proof of a vulnerability by itself. Some exposed SECURITY DEFINER RPCs are intentionally callable by signed-in users and contain role/ownership checks. Each function needs classification and negative tests; do not blanket-revoke execution.

Primary's five flagged functions are:
`apply_takiyahub_referral_code`, `convert_takiyahub_rewards`, `ensure_takiyahub_referral_code`, `ensure_takiyahub_wallet`, `transfer_takiyahub_cash_demo`.
These are not the marketplace RPCs and should be reviewed separately under the legacy game/wallet project scope.

## Digital product download Edge Function
Live staging function `digital-product-download` is ACTIVE v1 with JWT verification enabled. Source review confirms:
- Requires POST and Bearer token, validates the JWT through Supabase Auth.
- Looks up delivery by both delivery ID and authenticated customer ID.
- Checks expiry and download count before signing.
- Creates a 60-second signed URL from the private `digital-deliveries` bucket.
- Calls `finalize_digital_product_download` using service-role RPC, and returns the signed URL only if finalization succeeds.
- Finalizer is SECURITY DEFINER but denies calls unless request role is `service_role`; it atomically increments the count only when customer, expiry and remaining limit match. RPC execute is false for anon and authenticated.

This is a sound basic pattern for customer-bound short-lived downloads. Runtime concurrency, expiry boundary, replay and cross-customer tests remain unperformed because no controlled Auth identities/delivery rows are available.

### Hardening opportunities
- CORS currently allows `*`; replace with an explicit production origin allow-list before launch.
- Bucket currently has no MIME allow-list. Add a supported-type allow-list and validate file signatures/size at upload, not only browser-provided MIME.
- Download function trusts the delivery row as proof of entitlement and does not re-check current order/payment/refund status on every download. Decide and document the intended policy for later refunds, chargebacks, revoked products, or seller suspension; if access must stop, enforce that in the server-side lookup/finalization path.
- Signed URL is created before the atomic finalizer increments the count; the URL is only returned after successful finalization. Concurrency still needs runtime tests to verify one remaining download cannot be overspent.

## Refund workflow review
- `admin_review_refund` requires finance-admin, only reviews requested refunds, prevents requester reviewing own request, and stores approver.
- `admin_complete_refund` also requires finance-admin, verifies provider reference/proof/reason, locks refund/payment/order rows, records a balanced refund journal and commission adjustments, and marks refund completed.
- No check requires the completion actor to differ from `approved_by`. Therefore one finance admin can approve and complete a refund. This is a second separation-of-duties gap in addition to payout.
- Provider reference/proof are recorded, but this SQL function does not call a bank/MFS/payment provider. It records an operator-confirmed external settlement.

## Payout workflow review
- `admin_review_payout` similarly allows one finance admin to approve and mark paid with proof. No independent second-actor check.
- Seller self-review is blocked, but that is not equivalent to maker-checker separation.
- `payout_reviews` permits the decision set approved/rejected/paid. The current function upserts no duplicate decision row on conflict, while still updating the payout; audit-history completeness needs a dedicated test/design review.

## RLS and table security
The inspected finance and ledger tables have RLS enabled. They are not FORCE ROW LEVEL SECURITY. The current policy list is narrow/read-oriented for payout, commission, and delivery data. SECURITY DEFINER functions owned by postgres can bypass ordinary RLS; therefore function-level auth/role/ownership checks remain critical. No blanket RLS or function ACL changes were made.

## Release blockers
1. Enforce distinct approver and settlement actors for payouts.
2. Enforce distinct approver and completion actors for refunds, if the business control requires two-person review (recommended).
3. Define entitlement revocation behavior after refund/chargeback/seller suspension and enforce it in the download server path.
4. Replace wildcard CORS with the production frontend origin allow-list.
5. Configure file-type restrictions and server-side content validation.
6. Classify all 32 staging and 5 primary SECURITY DEFINER warnings as intentional user RPCs, admin-only RPCs, or service-only functions; then least-privilege ACL and role-negative tests.
7. Run controlled authenticated tests for download race/expiry/cross-customer, payout/refund maker-checker, and unauthorized role calls.

## Actions not performed
No SQL writes, migration, RLS/ACL/Storage/CORS changes, Edge Function deployment, account creation, test data creation, payment gateway activation, actual payments or payouts.
