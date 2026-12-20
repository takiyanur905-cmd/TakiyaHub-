# TakiyaHub integration test plan (102 checks)

These are planned checks, not claims of execution. Mark a test passed only after running it against an isolated test database and recording the output.

## A. Feature domains — 36 checks
For each of the 18 revenue streams:
- create/update owner record (18 checks)
- reject invalid price/state/required data (18 checks)

## B. Identity and access — 12 checks
- unauthenticated access denied for private rows
- customer cannot read another customer's order
- seller cannot read another seller's private records
- seller cannot assign privileged roles
- role helper rejects missing roles
- disabled feature absent from public catalog
- pending listings are not public
- owner update cannot transfer ownership
- audit log cannot be client-written
- ledger cannot be client-written
- payment cannot be client-approved
- refund requester cannot self-approve

## C. Financial correctness — 20 checks
- balanced journal accepted
- unbalanced journal rejected
- one-sided/zero journal line rejected
- inactive account rejected
- duplicate idempotency key posts once
- concurrent duplicate posting posts once
- immutable journal update/delete rejected
- negative amount rejected for each money workflow
- commission bounded by 10000 bps
- refund cannot exceed captured balance
- payout cannot exceed verified payable balance
- seller payout requires review and proof
- payout requester cannot approve own payout
- payment state transitions validated
- refund state transitions validated
- currency constrained to BDT
- paisa integer precision preserved
- duplicate provider reference rejected
- cancelled order cannot be paid
- partial refund accounting balances

## D. Workflow integration — 20 checks
- customer signup/profile lifecycle
- seller onboarding and verification
- listing submission and admin moderation
- product/service discovery
- checkout and order creation
- payment evidence submission
- admin payment approval
- commission calculation and statement
- digital entitlement after confirmed payment
- course enrollment access control
- event ticket capacity race
- appointment slot race
- stock decrement race
- affiliate attribution idempotency
- newsletter paid entitlement
- membership expiry handling
- refund request/approval lifecycle
- payout request/approval lifecycle
- support escalation and audit trail
- customer and seller logout/session expiry

## E. Release gate — 14 checks
- clean migration on empty Supabase-compatible test database
- migration re-run safety where supported
- no exposed secret scan
- RLS policy inventory reviewed
- SECURITY DEFINER function inventory reviewed
- RPC search_path fixed and execute grants least-privilege
- no critical/high dependency vulnerability
- API contract tests pass
- admin browser smoke test
- customer browser smoke test
- seller browser smoke test
- mobile viewport smoke test
- concurrent financial workflow test
- backup/restore and rollback plan reviewed

Total: 102 planned checks. Release remains blocked until all critical checks are executed and pass.
