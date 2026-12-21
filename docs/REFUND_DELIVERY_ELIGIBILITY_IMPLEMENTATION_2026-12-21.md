# Refund delivery-eligibility implementation plan — 2026-12-21

## Status

Branch-only implementation drafts and disposable PostgreSQL tests are in progress. Nothing here enables the customer Refund UI, digital delivery, signed URLs, or Live fulfilment. No canonical migration is added and no Live database is changed.

Owner-approved policy:
- Digital product: a refund request is eligible within 7 calendar days of order creation only when no download/access grant has been issued.
- Service: a refund request is eligible only before service delivery has started.
- After digital access or completed service: the customer may submit a complaint for special Admin review; it is not an automatic refund.
- Refund approval and completion remain separate actions; a different Admin must complete an approved refund.
- The existing refund UI and RPCs remain disabled until the complete lifecycle is implemented and tested.

## Schema work required (future forward migration draft)

1. Add `order_items.delivery_type_snapshot` with allowed values `digital_file` and `service`. Backfill from `products.delivery_type` once, then make it NOT NULL. New order creation must copy the product delivery type into the item snapshot. Later product edits must not change historical order-item delivery type.
2. Add a database guard that prevents changes to the order-item identity and commercial snapshot after order creation (at minimum product, seller, title, unit price, quantity, line total, and delivery type). Any exceptional repair must be a separately audited Admin operation, not a normal client update.
3. Add item-level service fulfilment records with states `not_started`, `in_progress`, and `completed`; timestamps; actor attribution; and evidence references. State transitions must be monotonic and auditable. Only the owning active seller or an Admin may start/complete the service. A completed service must not be reset to not-started.
4. Add immutable digital-access grant events keyed to order item, customer, product/file version, and the trusted backend request. Record an event only after the trusted backend successfully creates a short-lived signed URL. Treat an issued access grant as consumed for refund eligibility even if the system cannot prove the browser saved the bytes; this conservative rule avoids relying on untrusted client download callbacks.
5. Do not let the browser call the grant-recording function directly. The only writer must be a trusted server endpoint that validates the authenticated customer, paid order, item snapshot, private bucket/object metadata, and successful signed-URL creation. Never expose service-role credentials in the browser. Keep digital transfer disabled until that endpoint and Storage authorization are deployed and independently tested.
6. The current branch draft adds `review_class` (`standard` / `exception_review`) and records the eligibility-check timestamp. Any access grant, service start/completion event, or completed service order classifies the whole homogeneous order as `exception_review`, requiring a reasoned Admin decision; it is never silently treated as standard.
7. Standard requests are limited to seven calendar days in the `Asia/Dhaka` timezone, measured from the order's local creation timestamp to the same local wall-clock time seven days later. The exact deadline is inclusive; any instant after it is expired. The calculation uses explicit `AT TIME ZONE 'Asia/Dhaka'` in request, review, and completion paths so the database session timezone cannot change the result. Unknown historical delivery snapshots fail closed. If an order contains a mixture of eligible and delivered/exception items, the current draft blocks the request rather than allocating money across the wrong lines. Item-level refund allocation remains a required follow-up before mixed carts can be refunded.
8. The request, Admin review, and completion paths lock payment → order → order items in stable order and recheck standard eligibility under those locks. Digital grants and service events are blocked while a refund is reserved or under review. Preserve cumulative refund caps, proportional Seller NET reversal, Largest Remainder allocation, balanced journal and two-Admin maker-checker rules.

## Required concurrency and security rules

- Lock the payment row first, then the order row, then affected order-item/fulfilment rows in a stable UUID order. Use the same lock order in request, review and completion paths.
- Recheck that the payment is verified and matches the order's BDT captured amount.
- Use immutable order-time delivery snapshots; never infer historical eligibility from the current product row.
- A download/access grant and a refund approval must serialize on the same item/order lock. If the grant wins, standard refund eligibility is denied; if refund approval wins, signed URL issuance must recheck the refund reservation and deny access.
- Customer ownership comes from `auth.uid()`, not caller-supplied customer IDs.
- Seller authority comes from the current active seller profile and the immutable order-item seller ID.
- Admin authority comes from the protected profile role, never user-editable metadata.
- All privileged functions require fixed empty `search_path`, explicit EXECUTE revokes/grants, and adversarial JWT/RLS tests. Do not add a broad SECURITY DEFINER helper or expose evidence objects publicly.
- Evidence references must point to private, access-controlled objects or immutable provider records; do not accept arbitrary public URLs as proof.

## Required test matrix before enabling any refund action

1. Order creation snapshots both delivery types; later product delivery-type edits do not rewrite existing order items.
2. A standard request is accepted at the exact inclusive Dhaka-local seven-day deadline only with no access grant/service start; the instant immediately after it is rejected. CI asserts the exact boundary and session-timezone independence, and retains the eight-day rejection case.
3. A signed URL issuance creates an immutable access-grant event; direct browser attempts to forge or delete events fail.
4. Service request is eligible before start; becomes ineligible immediately after start; completion is terminal and audited.
5. A downloaded/completed item enters exception review and cannot be automatically approved.
6. Mixed eligible/ineligible orders are currently rejected fail-closed; before enabling refunds, add item-level refund allocations and tests so eligible lines can be refunded without subsidizing ineligible lines.
7. Concurrent signed-URL issuance and refund approval serialize; no access grant is issued after an approved refund reservation.
8. Concurrent refund requests/completions cannot exceed captured payment; cumulative Seller NET reversals still reconcile exactly with Largest Remainder.
9. Customer A cannot inspect or mutate customer B's fulfilment, access, complaint, or refund records. Seller A cannot inspect or mutate seller B's items. Anon has no access.
10. Admin A cannot complete their own approval; Admin B can complete only with provider reference and verifiable evidence.
11. Refund journal remains balanced; future Seller NET offsets seller debt before another payout.
12. All desktop/mobile browser journeys remain fail-closed while digital transfer and refund actions are disabled.

## Auth and Storage release-gate evidence

- The disposable full-schema JWT/RLS runtime suite creates a new Auth user whose user-editable metadata claims `role=admin`; the signup trigger must still create a default customer profile. It also tests cross-customer isolation and denies self-service role escalation.
- Desktop/mobile browser smoke exercises the signup, password-login, password-reset redirect, and password-recovery UI against a mocked Supabase Auth client. It is a frontend contract test, not proof of hosted Auth email delivery, real sessions, refresh-token rotation, or recovery links.
- A new disposable Storage RLS runtime suite tests seller-folder ownership, rejects cross-seller object uploads, verifies buyer access only after a paid order, denies unentitled customer access, and confirms admin review access. This suite runs after the full schema and verified-payment fixtures.
- Hosted Supabase Storage API upload/download, signed-URL expiry/revocation, real object byte-signature validation, and end-to-end Auth email/session journeys remain external release gates. Product digital upload/download remains disabled; MIME allowlisting is not byte-signature validation.
- No hosted Auth test users, Storage objects, or customer data are created by these CI tests.

## Release gate

These branch drafts are not production-ready implementation evidence until CI passes and an independent SQL/security review is complete. Before any Live change, present the exact reviewed SQL, backup and rollback plan, expected row/lock/permission impact, and obtain separate explicit owner approval. Real Auth, Storage, deployed-domain and provider tests remain separate release gates. Do not merge or deploy based on this document alone.
