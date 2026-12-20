# TakiyaHub staging storage, payout ACL and frontend contract audit — 2026-12-20

## Scope
Read-only inspection of live TakiyaHub-Staging catalog, table grants, RLS policies, Storage bucket/policies, selected SECURITY DEFINER definitions, and current main-branch `app.js`. No writes or configuration changes.

## Confirmed frontend vs staging mismatch
Current main `app.js` uses:
- Storage bucket: `takiya-product-files`
- Product metadata table: `product_files`
- Product/order tables and RPCs from the earlier marketplace implementation (`products`, `seller_payout_requests`, `admin_review_seller_payout`, etc.).

Live staging currently has:
- Private bucket: `digital-deliveries` (100 MiB limit; no MIME allow-list configured).
- Digital marketplace tables: `digital_products`, `digital_product_deliveries`, and related order/commission/payout tables.
- Staging seller delivery RPC: `seller_deliver_digital_product(p_order_id,p_product_id,p_storage_object_path,p_idempotency_key)`.
- Staging payout RPC: `request_seller_payout(p_amount_paisa,p_method,p_destination_masked,p_idempotency_key)` and `admin_review_payout(p_payout_id,p_decision,p_reason,p_proof_uri)`.

These are different contracts. The current frontend cannot be connected to staging by changing only the Supabase URL/key. It would need a deliberate frontend adapter/rebuild or a reconciled canonical migration set.

## Storage controls observed in staging
- `digital-deliveries` is private.
- Seller upload policy restricts uploads to the authenticated seller's own first-level folder and requires an approved seller profile.
- Seller read policy is limited to delivery objects associated with their seller ID.
- No Storage SELECT policy for customers was present in the inspected policies; customer downloads are expected to use the signed-URL Edge Function path.
- The live bucket has no allowed MIME type list. Consider a narrow allow-list and file-signature validation before production, based on supported product file types.
- The current frontend expects `takiya-product-files`, which is absent in staging.

## Payout and ledger access observations
- RLS policies on `payouts` and `payout_reviews` are read-only: seller/finance roles can read according to policy; no direct write policy was present in the inspected policy list.
- `request_seller_payout` requires an authenticated, approved seller, serializes by idempotency key and seller profile lock, and reserves approved earnings.
- `admin_review_payout` checks finance-admin role, locks the payout, rejects seller self-review, and requires proof to mark paid.
- However, the same finance admin can approve and mark the same payout paid. Two-person separation-of-duties is not enforced.
- `post_journal_entry` is not executable by anon or authenticated; service-role-only ACL observed. Keep it that way. Its duplicate idempotency-key path returns the existing journal ID without verifying that the retried payload/source matches; trusted orchestration must compare stable payload/source before treating a retry as successful.

## Table grants vs RLS
The catalog reports broad table-level grants to `anon` and `authenticated` for several finance tables (`payouts`, `payout_reviews`, `commissions`, `commission_adjustments`). The inspected RLS policies are restrictive/read-oriented, and no anonymous policies were observed for these tables; therefore the grants alone do not prove anonymous data exposure. Still, this is unnecessarily broad privilege surface. Before production, review all dependencies and reduce grants to least privilege, retaining only the RPC/table operations genuinely required by the app. Do not revoke blindly in the live staging project; validate a proposed ACL patch in an isolated clone first.

## Function review notes
- `admin_set_user_role` checks super-admin role and writes an audit log; authenticated execution is expected but requires signed-JWT negative tests for customer/seller/non-super-admin callers.
- `admin_moderate_listing` allow-lists table names and decisions, checks content admin roles, prevents self-moderation, and writes audit logs. Needs role-negative and invalid-table runtime tests.
- `seller_deliver_digital_product` checks authenticated seller path ownership, storage object owner, paid order ownership, product match and product version; still needs signed-JWT tests for forged paths, another seller's order, unpaid orders, replay/idempotency and concurrent calls.
- `admin_review_payment` checks finance role, payment/order locks, amount match and evidence before approval. Needs two-identity and invalid evidence tests.
- `admin_review_payout` retains the two-person approval gap noted above.

## Release blockers / safe next steps
1. Decide which frontend/database generation is canonical. Do not bridge by editing config alone.
2. Build an exact mapping for frontend tables, columns, RPC signatures, status values and bucket paths against the selected schema.
3. Draft least-privilege table grants and two-person payout controls; validate only in an isolated project.
4. Configure storage MIME allow-list and verify content signatures/size in the upload path.
5. Run authenticated role-negative, cross-user, file ownership, signed URL, expiry, replay and concurrency tests.
6. Keep payment and seller payout execution disabled until all above pass.

## Actions not performed
No database writes, ACL changes, RLS changes, Storage changes, user creation, credentials, deployments, provider activation, payments, payouts, or paid purchases.
