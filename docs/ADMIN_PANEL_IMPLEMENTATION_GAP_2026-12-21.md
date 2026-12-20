# Admin panel implementation gap — 2026-12-21

## Evidence reviewed

- `admin.html` is explicitly titled "TakiyaHub Admin — Prototype".
- It contains hardcoded sample counts and sample seller/product rows.
- Its inline `review()` function changes only DOM text and disables local buttons. It makes no Supabase call.
- The actual authenticated application in `app.js` already has an admin-only panel gate based on `profiles.role === 'admin'` and `profiles.is_active`.
- Existing admin RPC calls in `app.js`:
  - `review_seller_application`
  - `review_product_listing`
  - `admin_advance_order`
  - `admin_review_seller_payout` (mark-paid remains blocked by `PAYOUT_SETTLEMENT_ENABLED = false`).
- Seller payout settlement and digital file transfer flags remain false.
- There is no complete refund workflow in the current frontend.

## Safe implementation direction

Do not convert the standalone demo page into a privileged direct-table client. The authenticated app's server-enforced admin role and RPC boundary are the safer base. Build real admin screens only against a single reconciled Marketplace schema and only use the existing role-checked RPCs for mutations.

## Required screens / boundaries

1. Seller applications: list only permitted queue rows; approve/reject through `review_seller_application`; require a reason for rejection; show server result and refresh.
2. Product moderation: list only reviewable products; approve/reject through `review_product_listing`; require a reason for rejection; do not expose private file contents to admins by arbitrary object path.
3. Orders: show customer/order/item/payment facts permitted by RLS; advance only through `admin_advance_order` and its server-side transition rules.
4. Seller payouts: show requests and ledger summary; permit review actions only after checking the active database maker-checker migration and actor attribution. Keep mark-paid disabled until an external transfer has actually completed and verified.
5. Refunds: no action controls until owner policy, request/approval/completion actors, provider proof, partial-refund delta accounting, and idempotency are implemented and tested.
6. Ledger: read-only balanced journal views with reconciliation; never allow browser-side journal edits.
7. User management: no role-change, suspension, or account deletion controls until a dedicated audited server-side workflow exists.

## Release prerequisites

- Select and reconcile one canonical Marketplace schema; do not point the frontend at the older game schema or incompatible Staging generation.
- Preserve `config.js` disconnected until the target is explicitly selected and validated.
- Verify every admin RPC checks active admin authorization server-side and writes an audit trail.
- Add isolated Auth/RLS/browser tests with disposable identities.
- Keep external money movement and digital delivery disabled until provider and Storage runtime acceptance tests pass.

## Current conclusion

The existing admin prototype is not an operational back office. The authenticated app contains some admin queue operations, but the standalone prototype's other sections (user management, orders, ledger) are placeholders. No live admin changes were made.
