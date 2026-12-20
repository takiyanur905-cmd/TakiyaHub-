# TakiyaHub — verified setup and release status

**Status checked:** 2026-12-20  
**Release state: BLOCKED — do not connect the public frontend to either existing Supabase project yet.**

## Important correction

This guide replaces an older setup note that referenced a six-file migration sequence and schema names that do not match the current `main` frontend contract. Do not follow instructions copied from older versions of this file.

The current frontend expects a marketplace schema with (among others) `profiles`, `seller_applications`, `products`, `product_files`, `orders`, `order_items`, `order_status_events`, and `seller_payout_requests`. It also calls marketplace RPCs such as `create_order`, `get_entitled_product_file`, `get_seller_payable_summary`, and `admin_review_seller_payout`.

Live read-only inspection on 2026-12-20 found:
- Primary project `botosranvfrifjfudbtc` contains the older wallet/referral/game schema, not the marketplace schema required by the current frontend.
- Staging project `gfayftyjrbpxnajxtcve` contains a different marketplace schema and RPC contract. It is not a drop-in match for the current frontend.
- The current main-branch marketplace migrations have not been applied to the primary project.
- The old PR #1 schema is a third incompatible model and remains draft/unmerged.

**Therefore, do not paste migration files into either live project, do not set `config.js` to either project's URL/key, and do not merge PR #1 until a single canonical schema has been selected and reconciled.**

## Safe local/source checks

1. Review the current main-branch migration sequence and the documents under `docs/` and `supabase/ops/`.
2. Confirm the exact ordered migration filenames from the repository before preparing any deployment.
3. Reconcile all table names, column names, RPC signatures, enum values, amount units, Storage bucket names, and RLS policies against the current frontend.
4. Resolve maker-checker controls for seller payouts and refunds. The approver must not be the actor who records settlement/completion.
5. Approve a commission policy explicitly. No rate is selected by default.
6. Add automated database assertions and authenticated tests before considering a release.

## Secrets and frontend configuration

- Never put a Supabase service-role key, database password, SMTP password, payment secret, or webhook secret in GitHub or browser code.
- The browser may use only the public anon/publishable key after the canonical schema and RLS policies have passed review.
- Keep `config.js` disconnected until the release gate is passed.
- Do not ask the owner to grant new external access as a shortcut.

## Payments and seller payouts

- No payment gateway is selected or active.
- Order creation is not payment confirmation.
- No webhook signature verification or provider reconciliation has been demonstrated.
- A payout UI action that records a transfer reference does not send money.
- Do not accept customer funds or mark a seller payout paid until an approved provider/process, proof validation, maker-checker controls, reconciliation, and tests exist.
- Any paid service or provider must have its cost disclosed and receive the owner's explicit approval first.

## Digital product delivery

The current frontend uploads to private bucket `takiya-product-files`, records metadata in `product_files`, asks `get_entitled_product_file` for entitlement, then creates a 60-second signed URL in the browser.

Before enabling this flow, verify on the selected canonical schema:
- bucket is private and no public object-read policy exists;
- seller upload is limited to that seller's own eligible product;
- file size, MIME type, extension, and file signature are validated server-side (browser checks are not a security boundary);
- download entitlement is checked server-side against customer, paid order, product state, refund/chargeback policy, and seller/product suspension;
- download count/expiry/rate limits are enforced atomically if required;
- signed URLs are short-lived and are not returned before authorization is finalized;
- CORS is restricted to the exact production origin for any Edge Function;
- runtime tests cover cross-customer access, expired entitlement, replay, concurrent downloads, refunds, and seller suspension.

## Release gate — all must pass

- One canonical schema selected and reconciled with the frontend.
- Ordered migrations reviewed, repeatable, and applied only after explicit owner approval.
- RLS and Storage policies independently reviewed.
- SECURITY DEFINER functions reviewed individually, with fixed search_path and role/ownership checks.
- Payout and refund maker-checker separation enforced by the database.
- Commission policy approved and versioned.
- Auth lifecycle tested using controlled customer, seller, and admin accounts.
- Order/payment/webhook/refund/ledger flows tested without using real funds until provider approval.
- Digital file upload/download security tests pass.
- Browser smoke tests pass on deployed pages.
- Backup/restore and rollback plan verified.
- Public frontend config connected only after all preceding checks pass.

## Current known blockers

1. No canonical schema across main, primary, staging, and PR #1.
2. Main frontend database contract is not present in either live project.
3. Main payout workflow lacks a database-enforced distinct approver and settlement confirmer.
4. Main migration set does not yet provide a complete refund lifecycle.
5. Commission rate/policy has not been approved.
6. Digital delivery needs the controls listed above verified and/or implemented.
7. No controlled test identities are available for authenticated runtime testing.
8. No payment provider or webhook verification is configured.

This document is a source/release instruction only. It does not apply migrations, change live databases, configure credentials, activate payments, or transfer money.

## Latest activation recheck

See [ACTIVATION_READINESS_RECHECK_2026-12-20.md](../docs/ACTIVATION_READINESS_RECHECK_2026-12-20.md) for the latest read-only primary/staging schema and security-linter findings. The payout and digital-entitlement hardening SQL remains a draft only; it has not been applied or runtime-tested.
