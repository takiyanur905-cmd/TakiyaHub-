# Current TakiyaHub live release status — 2026-12-21

This is the current source of truth for the primary Supabase project. It supersedes earlier audit notes that described the primary project as containing only the game/demo-wallet schema.

## Primary Supabase project

- Project: TakiyaHub
- Project ref: `botosranvfrifjfudbtc`
- Verification method: read-only migration history, public table inventory, row counts, Auth count, Storage metadata, function ACL/catalog and Security Advisor checks.
- No DDL, DML, Auth user creation, Storage upload, payment, refund, payout, provider setup or deployment was performed during this inspection.

### Applied schema

- Migration history currently contains 29 entries.
- Marketplace migrations 001–010 are applied.
- The profile self-update grant migration and seller legal-document migration are also applied (the 011/012 Marketplace steps).
- Seller NET accounting migration 013 (`20261221000100_seller_net_payable_accounting`) is **not applied**.
- The live public schema has 14 Marketplace tables; all 14 have RLS enabled.
- Row counts: 5 ledger-account rows; 0 rows in profiles, seller applications, products, orders, order items, ledger transactions, ledger entries, payment records, product files, order-status events, payout requests/events, and seller-application documents.
- Supabase Auth has 0 users.
- The live database does not yet have `public.refund_requests` or the refund lifecycle RPCs.

### Storage

- `seller-application-documents`: private; 10 MiB limit; PDF/JPEG/PNG MIME allowlist configured.
- `takiya-product-files`: private; 50 MiB limit; `allowed_mime_types` is currently NULL.
- Storage object count is 0.
- No Edge Functions are currently deployed in the primary project.

### Live SECURITY DEFINER review

- Security Advisor reports 14 warnings for functions executable by authenticated users.
- A read-only catalog check found that all 14 warning functions have an empty fixed `search_path`, deny EXECUTE to `anon`, and grant EXECUTE to `authenticated`.
- The 14 function bodies were reviewed: user-scoped RPCs derive the actor from `auth.uid()` and constrain access to the caller's own account/data; privileged review/order/payout RPCs check the active Admin role through `is_admin()`.
- Payout approval and settlement are distinct: the recorded approver cannot be the settlement confirmer, and settlement requires an external transfer reference plus a balanced ledger journal.
- The 14 warnings are not proof of an exploit and should not be silenced by blanket revocation. They remain visible for independent review.
- This is a source/catalog review, not a real JWT test. With 0 Auth users, cross-account role tests and real browser sessions remain untested.

## Current code branch and CI

- Open PR (Ready for Review, not merged): [#4 — TakiyaHub Marketplace: Seller NET accounting and release gates](https://github.com/takiyanur905-cmd/TakiyaHub-/pull/4)
- Working branch: `fix/seller-payable-net-earnings`
- Latest previously completed full CI run: [#1075](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/50755328760) — all seven jobs passed on the application-code head before the new fail-closed UI guard. The later documentation-only run [#1081](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/50755336287) passed; the new guard changes require their own full CI result.
  - static checks and release-boundary checks;
  - migration inventory/release gate;
  - full-schema disposable PostgreSQL release gate;
  - isolated payout maker-checker PostgreSQL lifecycle;
  - Staging-shaped payout/refund maker-checker PostgreSQL lifecycle;
  - Seller NET payable, refund debt recovery and payout PostgreSQL tests;
  - desktop/mobile Playwright smoke.
- The mixed-cart refund eligibility test fixture was corrected to save the mixed-cart payment ID before requesting a refund.
- Customer refund request UI and Admin review/decision queue code exist on the branch, but a new fail-closed feature flag now hides both and prevents all refund-table queries/RPC actions until the Live refund schema and release review are complete. CI is being rerun for this guard change.
- Refund lifecycle SQL remains under `supabase/ops/drafts/`; it is not an active migration and has not been applied to Live.
- `REFUND_COMPLETION_ENABLED` remains false. The UI does not send refunds; completion requires provider reference/proof and a different Admin from the approver.
- Payout settlement and digital-file transfer remain fail-closed.

## Release blockers

1. Apply and validate migration 013 plus the refund lifecycle only after explicit Live-change approval and a reviewed forward-only plan. The current live project has not been migrated for Seller NET/refunds.
2. The product Storage bucket still lacks a live MIME allowlist. The reviewed allowlist change is draft-only.
3. The public Supabase browser config is connected and its publishable key is active; however, no verified public frontend deployment URL or confirmed Render auto-deploy behavior is established.
4. Real hosted Auth/email/JWT, real customer/seller/Admin browser sessions, and live Storage upload/download tests remain outstanding.
5. No payment/refund/payout provider is selected or connected; no external provider sandbox test has been completed.
6. An independent external security/accounting review remains outstanding. The prepared review pack is not itself an independent review.
7. Completed-order and delivered-digital-item refund exceptions still require operational review policy and provider/accounting acceptance before refund completion can be enabled.

## Release decision

**NOT RELEASED.** CI passing on disposable PostgreSQL and mocked browser sessions does not authorize a Live migration, merge, deployment, Auth user creation, provider connection, or money movement. Keep those operations blocked until the corresponding explicit approval and release gates are complete.
