# Refund delivery-eligibility implementation plan — 2026-12-21

## Status

Design only. This document does not enable refunds, digital delivery, signed URLs, or service fulfilment. No canonical migration is added and no Live database is changed.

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
6. Add an explicit complaint/review classification to refund requests. Requests after a download grant or service start/completion must enter `exception_review`; they must not be auto-approved and must require a reasoned Admin decision. Standard eligibility must be recomputed under locks at request time and again immediately before Admin approval/completion to close race windows.
7. For mixed orders, evaluate eligibility per order item and calculate the maximum eligible refund from the affected item lines. Do not let an eligible item make an ineligible item refundable. Preserve the existing payment-row lock, cumulative refund cap, proportional Seller NET reversal, Largest Remainder allocation, balanced journal and two-Admin maker-checker rules.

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
2. A digital request at 7 days is accepted only with no access grant; after the 7-day boundary it is rejected. Define and test exact UTC boundary semantics.
3. A signed URL issuance creates an immutable access-grant event; direct browser attempts to forge or delete events fail.
4. Service request is eligible before start; becomes ineligible immediately after start; completion is terminal and audited.
5. A downloaded/completed item enters exception review and cannot be automatically approved.
6. Mixed digital/service orders calculate eligible item amounts independently and cannot refund ineligible line value through another line.
7. Concurrent signed-URL issuance and refund approval serialize; no access grant is issued after an approved refund reservation.
8. Concurrent refund requests/completions cannot exceed captured payment; cumulative Seller NET reversals still reconcile exactly with Largest Remainder.
9. Customer A cannot inspect or mutate customer B's fulfilment, access, complaint, or refund records. Seller A cannot inspect or mutate seller B's items. Anon has no access.
10. Admin A cannot complete their own approval; Admin B can complete only with provider reference and verifiable evidence.
11. Refund journal remains balanced; future Seller NET offsets seller debt before another payout.
12. All desktop/mobile browser journeys remain fail-closed while digital transfer and refund actions are disabled.

## Release gate

This design is not implementation evidence. Before any Live change, present the exact reviewed SQL, backup and rollback plan, expected row/lock/permission impact, and obtain separate explicit owner approval. Real Auth, Storage, deployed-domain and provider tests remain separate release gates. Do not merge or deploy based on this document alone.
