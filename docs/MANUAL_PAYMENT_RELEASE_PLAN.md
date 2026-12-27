# Manual Payment — Draft Architecture and Release Plan

Status: **IMPLEMENTED IN DRAFT PR #143 / NOT MERGED / NOT DEPLOYED / NOT LIVE**

Target: Bangladesh-first Marketplace, BDT only. This document records the draft implementation and its release gates. It does not authorize a database migration, deployment, provider onboarding, payment collection, or feature activation.

## Confirmed product decisions

- Checkout methods requested: bKash and Nagad.
- User requested a personal-number style setup.
- The system must not assume an ordinary personal wallet is approved for business collection.
- bKash officially offers a **Personal Retail Account (PRA)** for micro/small and online businesses; bKash describes customer payment collection through PRA and says a trade licence is not required for PRA onboarding. PRA is a distinct business-oriented account, not an ordinary personal account.
- Nagad's official customer guidance describes Merchant Pay to a merchant account. Ordinary personal Send Money must not be treated as a merchant collection method without written provider confirmation.
- Therefore both provider methods remain disabled until the owner confirms the correct provider-approved receiving account type and terms. The UI may display only methods whose provider approval has been recorded.

## Existing code findings

- `app.js` has a `placeOrder()` path that refuses to create an order unless `cfg.portposCheckoutEnabled === true`.
- `checkoutCart()` similarly blocks checkout while PortPos is disabled, then creates an order and invokes the `portpos-payment` Edge Function.
- Orders use `pending_payment` before trusted payment confirmation.
- The existing payment architecture uses a server-side payment-posting RPC (`record_verified_order_payment`) and atomic finalization patterns for provider payments. Manual review must reuse the trusted accounting path; it must not write `payment_records`, paid order status, or ledger rows directly from the browser.
- The current PortPos integration is itself draft-only and is not a reason to enable PortPos or Manual Payment.

## Intended customer flow

1. Customer signs in and creates an order through an idempotent server-side order-creation RPC.
2. Server returns the immutable order number and exact amount in BDT minor units.
3. Customer selects an enabled provider method. The UI displays the approved receiving account, provider account type, registered recipient name, amount, and a unique order reference.
4. Customer submits only:
   - order ID;
   - provider code (`bkash` or `nagad`);
   - transaction ID;
   - transaction timestamp;
   - sender number's last four digits (not the full sender number).
5. The request remains `submitted` / `payment_pending`. A customer-provided transaction ID, screenshot, or browser callback is never proof of payment.
6. An authorized Admin checks the receiving wallet's official transaction history/statement and confirms exact receiver, amount, transaction ID, and time.
7. A trusted server-side review path atomically records the verified payment and reviewer audit event. Only a successful transaction changes the order to `paid`.
8. Rejected, mismatched, duplicate, late, or ambiguous submissions never create a payment record or ledger posting. Ambiguous cases move to `needs_review`.

## Proposed data model (implementation candidate; not yet migrated)

### `manual_payment_submissions`

- `id` UUID primary key.
- `order_id` FK to `orders`, restrictive delete.
- `customer_id` FK to `profiles`.
- `provider` constrained to `bkash` / `nagad`.
- `transaction_id_normalized` required, bounded length.
- `sender_last4` nullable, exactly four digits when present.
- `claimed_amount_minor` positive integer; treated as a customer claim only.
- `claimed_at` timestamptz.
- `status`: `submitted`, `approved`, `rejected`, `needs_review`.
- `reviewed_by`, `reviewed_at`, `review_reason`.
- created/updated timestamps.
- Unique constraint on (`provider`, `transaction_id_normalized`) across all submissions, including rejected ones, to prevent transaction-ID reuse against another order.
- One active submission per order; use a partial unique index over `submitted` / `needs_review`.
- RLS enabled; revoke direct browser table access. Owner and Admin reads must be through narrowly scoped RPCs or Edge Functions only.

### Receiving account configuration

- Store receiving account metadata in an Admin-only configuration table or server-side environment configuration.
- Never place account numbers in public `config.js` or source control.
- Track provider, approved account type, recipient name, active state, and approval evidence/reference.
- No method can be enabled unless its account type and provider permission have been reviewed.

## Trusted review and accounting boundary

- Customer submission endpoint verifies JWT, active customer profile, order ownership, `pending_payment` state, BDT currency, and immutable order total.
- Ignore any client-supplied amount when deciding what to post; derive amount from the locked order row.
- Admin review endpoint verifies the caller using Supabase Auth and confirms active Admin role server-side.
- Service-role-only database finalizer locks order then submission in a consistent lock order, rechecks eligibility, and calls the existing trusted payment-posting function in the same database transaction.
- Use provider references `manual_bkash` / `manual_nagad` with the normalized transaction ID. Enforce global provider-reference uniqueness in `payment_records`.
- A duplicate or concurrent review returns the already-recorded result only when it matches the same submission/order/amount; otherwise it fails closed.
- The finalizer must not accept a browser boolean such as `verified=true`, screenshot upload, or client-supplied Admin ID as authority.
- Keep a separate append-only audit event with reviewer, decision, reason, timestamp, and a non-sensitive reference to the verified wallet statement/transaction. Do not store wallet PIN, OTP, password, or full sender account number.
- Payment approval does not automatically enable digital file delivery; that remains under its independent release gate.

## Required tests

### Disposable PostgreSQL
- migration applies cleanly on the full current schema;
- all public tables have RLS;
- anon/authenticated cannot directly read or write private submission/config tables;
- customer can submit only for their own active customer's pending BDT order;
- customer cannot alter order ID, amount, provider, status, reviewer, or approval fields after submission;
- same provider + transaction ID cannot be submitted twice, even across different customers/orders;
- same transaction ID on a different provider remains a separate namespace only if provider statement semantics support that;
- one active submission per order;
- amount, currency, order status, customer ownership, and account-enabled state are rechecked under row locks;
- unauthenticated/non-Admin review is denied;
- Admin cannot approve mismatched amount, wrong recipient, wrong provider, expired/cancelled order, or already-paid order;
- successful review creates exactly one payment record and one balanced ledger journal and changes the order to paid atomically;
- injected ledger failure rolls back both payment and submission approval;
- concurrent duplicate Admin approvals return one payment ID and leave one payment/journal;
- rejected/needs_review requests create no financial records;
- transaction IDs and review data are not exposed to unrelated users;
- refund reservation and digital entitlement gates remain unchanged.

### Edge Function and browser
- Deno type-check and unit tests for customer submission and Admin review;
- spoofed JWT, inactive customer, non-Admin, malformed IDs, oversized strings, SQL-like input, and cross-order IDOR attempts;
- duplicate submission, retry, network timeout, and uncertain-result reconciliation;
- UI never renders a paid state until the server returns a confirmed result;
- bKash and Nagad method visibility follows server-side enabled state; default false;
- desktop/mobile smoke confirms checkout remains blocked when no provider method is approved.

## Release gates

1. Provider permission and account type confirmed for each method separately.
2. Exact schema/migration and accounting integration reviewed against current canonical Main.
3. Disposable full-schema PostgreSQL tests pass.
4. Deno Edge Function tests and browser smoke pass on the exact commit.
5. Independent security review of RLS, RPC grants, SECURITY DEFINER ownership/search_path, lock order, idempotency, and audit immutability.
6. Provider account statement reconciliation procedure, refund process, support contact and operating limits documented.
7. Hosted isolated Auth/API tests on an approved disposable environment, with no production customer funds.
8. Backup/restore and rollback evidence complete.
9. Separate owner approval for merge, live migration, deployment, account-number configuration, and activation.

## Non-goals / safety

- No PortPos activation or changes.
- No production database, Auth, Storage, secrets, DNS, hosting, or feature-flag changes.
- No personal wallet business collection unless the provider explicitly permits it.
- No customer-supplied proof or transaction ID can automatically mark an order paid.
- No refund completion, seller payout settlement, or digital delivery activation.
- No new paid service or Preview Branch without explicit cost approval.


## Implementation snapshot (2026-12-27)

- Draft PR: https://github.com/takiyanur905-cmd/TakiyaHub-/pull/143
- Edge Function source: `supabase/functions/manual-payment/index.ts`.
- Draft SQL (not in the canonical migration directory): `supabase/ops/drafts/20261227110000_manual_payment.sql`.
- Function gateway config requires JWT verification in `supabase/config.toml`.
- Disposable test fixture and runtime assertions: `supabase/tests/manual_payment_fixture.sql` and `supabase/tests/manual_payment_runtime.sql`.
- bKash account type is restricted to PRA; Nagad to Merchant. Ordinary personal-wallet business collection is not enabled by this implementation.
- Both provider rows are inserted disabled. No receiving number or provider approval has been configured.
- The Edge Function type-check passed on the code-bearing commit identified in the Latest exact-head verification section; later documentation-only commits are not represented as code CI runs.
- Historical snapshot only: the earlier run `52070690039` passed its then-current Deno and disposable PostgreSQL gates using a test double for the accounting finalizer. It is superseded by the exact code-bearing commit and three workflow runs recorded in the Latest exact-head verification section below.
- The earlier isolated fixture used a test double; that limitation was subsequently addressed by the later full-schema disposable PostgreSQL job, which exercised Manual Payment against the real accounting and ledger RPC. Hosted Supabase Auth/API tests and real provider reconciliation remain outstanding.
- Customer Cart and Admin review/configuration UI, server-mediated recipient-number delivery/decryption, Deno crypto tests, and disposable PostgreSQL runtime tests are implemented in the draft. The latest code CI also covers the real accounting/ledger RPC in the full-schema disposable database. Hosted Supabase API tests, real provider onboarding, operational backup/restore and key-recovery exercises, and independent third-party security review remain outstanding.
- No merge, deployment, live migration, production configuration, payment activation, or paid service has been performed.


## UI and encrypted receiving-account configuration (draft)

- The customer Cart now has a separate Manual Payment path. It checks the server for approved methods before creating an order, then shows the provider-approved recipient, amount, and order reference. It collects transaction ID, transaction time, and sender-number last four digits only. A claim remains unpaid until an Admin independently verifies the provider statement.
- The Admin panel has a provider configuration form and a Manual Payment review queue. The configuration endpoint accepts only bKash PRA or Nagad Merchant account types and stages an encrypted request. A distinct active Admin can record a second-person review of the exact fingerprint, but this does not activate the provider. The approval RPC leaves `enabled=false`; no activation path is available in this draft. Disable is always available.
- Receiving numbers are encrypted in the Edge Function with AES-256-GCM. The required Edge Function secret is `MANUAL_PAYMENT_KEYRING_JSON`: JSON keyring containing an active key ID and base64-encoded 32-byte AES keys. The key must be generated and stored only in Supabase Edge Function secrets, never in the browser, GitHub, SQL, or chat. Without it, configure/decrypt fails closed and no account number is saved or returned.
- The Edge Function returns a decrypted receiving number only to an authenticated active customer after checking the enabled provider row and the exact allowed account type. The browser does not read provider settings directly.
- No encryption secret has been generated or configured, no receiving number has been entered, and neither provider has been enabled. The form is not operational until provider approval evidence and secure secret provisioning are separately completed.
- The UI changes are still draft source. The current exact-head CI includes browser smoke and Deno crypto tests; this does not constitute hosted Supabase Auth/API testing or real-provider reconciliation. Isolated hosted API tests, Admin operational workflow verification, key-rotation/recovery and backup-restore exercises, and independent third-party security review remain required before release.


## Latest exact-head verification (2026-12-27, follow-up)

- Latest code-bearing PR head: `dc87049e80c906e2962c4177de45d66b7219f549`.
- Exact-head TakiyaHub Quality Checks run `52079987158`: all 9 jobs passed, including full-schema PostgreSQL release gate, browser smoke, migration gate, refund and digital-delivery gates, and payout maker-checker tests.
- Exact-head PortPos Payment Backend Checks run `52079987149`: both PostgreSQL payment-attempts and Edge Function jobs passed.
- Exact-head Manual Payment Draft Checks run `52079987172`: both `manual-payment-edge` and `manual-payment-postgres` passed. The Edge job includes Deno type-check and AES-GCM tests, including malformed/truncated envelope and invalid UTF-8 rejection. The PostgreSQL job applies the draft migration to a disposable full-schema database and runs the manual-payment runtime and concurrent Admin approval gates.
- The new crypto test helper was corrected to pass an `ArrayBuffer` to WebCrypto after the preceding `cc00a1e` run exposed a TypeScript `BufferSource` type error. The corrected helper and tests passed on `dc87049`.
- These CI results do not establish hosted Supabase Auth/API behavior, actual bKash/Nagad account permission, a real provider payment round trip, backup restore/key recovery in a hosted environment, or an independent third-party security audit.
- PR remains Draft/Open. No merge, deployment, live database change, secret provisioning, receiving account configuration, provider activation, or paid service occurred.


## Latest exact-head verification (2026-12-27)

- Latest code-bearing PR head verified: `b4deae006858be1e979d645198c9c0dde014304b`.
- Exact-head CI passed on that commit: TakiyaHub Quality Checks run `52072822259`, PortPos Payment Backend Checks run `52072822561`, and Manual Payment Draft Checks run `52072822254`.
- The final code commit corrected the browser smoke assertion to scope the recipient-name check to the dedicated `#manualReceiverDetails` checkout element.
- The full-schema disposable PostgreSQL job ran Manual Payment against the real accounting and ledger RPC. Separate Manual Payment tests covered RLS, duplicate claims, order ownership, review, idempotency, rollback, and concurrent Admin approval.
- This exact-head CI does not constitute hosted Supabase Auth/API testing or a real provider payment round trip.
- The focused source review remains an internal review, not an independent third-party security audit.
- Provider approval remains an internal attestation, not independently verified issuer evidence. Both provider methods remain disabled and the draft contains no activation path.
- No key, receiving number, production setting, live migration, deployment, or paid service was configured or changed.

## Follow-up exact-head verification — 2026-12-27

- PR #143 documentation-integrated head: `6418908eac060886d59a559313349dfc0466c432`.
- Manual Payment Draft Checks run [52084556360](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/52084556360): **3/3 jobs passed** — Edge Function tests, disposable PostgreSQL runtime tests, and local Supabase Auth/Edge Function/Storage integration.
- TakiyaHub Quality Checks run [52084556376](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/52084556376): **9/9 jobs passed**, including full-schema PostgreSQL, browser smoke, migration checks, payout and seller NET tests, and fail-closed refund/digital-delivery checks.
- PortPos Payment Backend Checks run [52084556389](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/52084556389): **2/2 jobs passed**.
- The local Supabase integration uses a disposable local stack and synthetic users. It is not a hosted production project test and does not establish provider permission, real receiving-account ownership, live payment reconciliation, or production readiness.
- Both bKash PRA and Nagad Merchant remain disabled; no receiving number, keyring secret, provider approval, migration, deployment, or live payment configuration was added. PR remains Draft/Open.
