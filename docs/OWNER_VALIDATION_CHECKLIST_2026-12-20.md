# Owner validation checklist — TakiyaHub

**Status: prepared for a future isolated validation run. No live tests, database writes, payments, or production changes were performed.**

This checklist is intentionally split into safe browser checks and tests that require a canonical isolated Supabase environment. Do not use production customer data or real money for validation.

## Current blockers before browser testing

- The primary Supabase project is still the legacy/game schema; it does not match the marketplace frontend.
- The connected staging project is a different marketplace schema generation and is not compatible with the current frontend.
- The frontend Supabase configuration is intentionally empty, so the app is not connected to either database.
- The main-branch migrations 001–009 and the payout/digital-entitlement hardening SQL are repository files, not applied database schema.
- No payment provider, verified webhook backend, payout provider, approved commission rate, or refund execution flow is active.
- The maker-checker hardening is now active migration 010. GitHub Actions runs 50659483776 and 50659507938 passed the isolated full-schema PostgreSQL Release Gate and two-admin payout tests. This validates disposable CI only; the migration has not been applied to a live Supabase project.

## A. Browser checks — only after a test environment is connected

Use controlled test accounts created through the approved secure process. Never send passwords, OTPs, recovery links, access tokens, or secret keys in chat.

1. Customer signup: valid details create an account and a customer profile.
2. Customer login: correct password starts a session; incorrect password shows a safe error.
3. Logout: session is cleared and protected pages no longer show customer data.
4. Password recovery: request is accepted, email is received in the test mailbox, and the reset link allows a new password.
5. Seller application: an active customer can submit one pending application; duplicate pending submissions are rejected.
6. Admin seller review: an authorized admin can approve/reject; a non-admin cannot.
7. Product draft: an approved seller can create a draft and edit only their own eligible listing.
8. Digital upload: seller uploads to the private bucket; another seller cannot list, replace, or delete that object.
9. Listing moderation: admin cannot publish a digital product unless its real private Storage object exists.
10. Customer catalogue: only published products are publicly visible; drafts and rejected listings remain private.
11. Order draft: customer can create an unpaid order; server-side prices and totals match published product prices.
12. Ownership: seller cannot purchase their own listing; one customer cannot read another customer's order.
13. Unpaid cancellation: customer can cancel only their own pending-payment order.
14. Seller dashboard: seller sees only their own order items and accrued ledger payable.
15. Payout request: seller can request no more than accrued payable less open reservations; seller can cancel only a still-requested request.

## B. Database/security tests — isolated database only

- Apply the exact canonical migration sequence 001–009 in order, then the reviewed hardening drafts.
- Run supabase/tests/release_gate_assertions.sql; preserve the complete output.
- Verify RLS with separate customer, seller, admin, and anonymous JWTs, including cross-account negative tests.
- Verify direct browser-role writes to orders, order items, seller applications, payment records, payout requests, and ledger tables are denied.
- Verify private Storage object access for owner, entitled buyer, unrelated customer, anonymous user, and admin.
- Verify download is denied for unpaid, cancelled, refunded, unverified, wrong-currency, mismatched-amount, unpublished-product, and inactive-seller cases.
- Verify two-person payout: Finance A approves; Finance A cannot mark the same request paid; Finance B can record a settlement only with independently verified transfer evidence. No transfer is initiated by the database.
- Verify duplicate/concurrent payout requests cannot reserve more than seller payable and duplicate settlement cannot post a second journal.
- Verify ledger journals balance and posted history cannot be edited or deleted.

## C. Not testable yet / owner decisions required

- Real checkout and payment webhook tests require a selected provider, a trusted backend, verified webhook signatures, and explicit activation approval.
- Commission posting requires an owner-approved rate, effective date, rounding rule, and multi-seller allocation policy. No rate is assumed.
- Refund tests require an approved full/partial refund policy and a separate approve/settle actor flow.
- Real seller payout requires a separately selected, approved payout method and evidence that an external transfer actually occurred.

## Safe owner action when the environment is ready

When asked to perform the browser checks, open the test website in Chrome and follow only the exact steps provided for that test. Report the visible result or share a screenshot with personal details hidden. Do not share credentials or approve a real payment.


## Current release-gate status — 2026-12-20

- Active migration inventory: 001–010; migration 010 is the two-person seller payout maker-checker migration.
- Latest repeat CI runs #433 (`50659483776`) and #434 (`50659507938`): all four jobs succeeded in each run, including static checks, migration release gate, full-schema PostgreSQL release gate, and payout maker-checker PostgreSQL tests.
- Full-schema CI confirms migrations 001–010 apply in order on a disposable database, RLS/lifecycle assertions pass, and concurrent settlement creates exactly one payer, one journal, and one paid transition.
- The browser frontend still has empty public Supabase URL/anon-key configuration; no real browser lifecycle or two-admin test can run until a canonical compatible test database is configured.
- The last read-only environment recheck found the Primary Supabase project on the older game/wallet schema and Staging on a different marketplace schema generation. Neither was compatible with the current main frontend contract at that time. Reconfirm project identity/schema before any deployment.
- Keep `PAYOUT_SETTLEMENT_ENABLED = false`. No live migration, provider connection, or payout was performed.

## Latest payment/order/payout audit

See [`PAYMENT_ORDER_PAYOUT_SECURITY_MATRIX_2026-12-20.md`](./PAYMENT_ORDER_PAYOUT_SECURITY_MATRIX_2026-12-20.md) for the confirmed same-admin payout settlement gap, payment webhook and commission blockers, order lifecycle findings, and isolated runtime test matrix. These blockers remain unresolved; do not activate payments, refunds, or payouts.
