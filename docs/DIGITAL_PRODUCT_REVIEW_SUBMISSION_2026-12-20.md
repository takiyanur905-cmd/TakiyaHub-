# Digital Product Draft Review Submission
Date: 2026-12-20

## Implemented on foundation/core-platform
- Seller upload creates a private Storage object and a `digital_products` row with `status='draft'`.
- The returned product UUID is retained in the seller UI for the newly created draft.
- A separate "Submit saved draft for review" action updates only that draft, scoped by both its UUID and the authenticated seller UUID, and only while its status is still `draft`.
- The target status is `pending_review`, which matches the database status constraint and existing admin moderation queue.
- Admin moderation queue already reads `digital_products` rows with `pending_review`; its existing `admin_moderate_listing` RPC handles publish/reject decisions with required reason and audit logging.
- Staging schema readback confirms the digital_products status constraint includes draft, pending_review, published, rejected, archived; seller update RLS requires ownership and approved seller status.

## Verification boundaries
- Seller upload commit: `8ee0941eb0a62853023bc43001e83d6b955a854f`; its CI run 332 completed successfully (frontend build, API smoke test, schema static check).
- Review-submission code commit: `6b2e87aafe230fc62abf27edc9a316545feee1c2`; CI was queued at report creation and must complete before this change is build-verified.
- Staging has zero Auth users. No real seller submission or administrator moderation was executed.
- No Production changes, paid services, or new external access grants.
