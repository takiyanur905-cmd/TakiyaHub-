# Main-branch migration sequence review — 2026-12-20

## Scope

Read-only source inspection of migrations 001–009, the current frontend integration review, and the repository's Release Gate / order-delivery verification scripts. No migration was executed, no database or source application code was changed, and no payment or payout was activated.

## Canonical target assessment

The main-branch migrations 001–009 are still the closest match to the current static frontend's table names, RPC names, and BDT minor-unit contract. The existing Primary and Staging Supabase projects are not compatible targets, as documented in the live presence matrix. The recommendation remains: retain the main-branch schema as the proposed canonical contract, but validate it in a fresh isolated environment before any production decision.

## Migration sequence observations

1. Migration 001 creates the marketplace base tables, profile role model, seller application and product moderation RPCs, and ledger foundation.
2. Migration 002 tightens function grants and active-account validation.
3. Migration 003 adds orders, payment-record metadata, seller-specific ledger accounts, private product file metadata/storage policies, entitlement lookup, and a service-role-only payment-posting RPC.
4. Migration 004 adds admin order state transitions and order status audit events.
5. Migration 005 adds seller-scoped order visibility.
6. Migration 006 permits trusted database-admin role bootstrap while retaining user-facing profile role protection.
7. Migration 007 strengthens digital listing approval by checking the actual private Storage object.
8. Migration 008 adds the seller's accrued payable summary.
9. Migration 009 adds seller payout requests and an accounting settlement record after an external transfer has already been independently confirmed.

## Release blockers / design gaps

### 1. Payout maker-checker separation is not enforced

Migration 009 stores one `reviewed_by` actor. The approve branch and mark-paid branch both write that same field, and the mark-paid branch does not compare the settlement actor with the approver. The current UI can therefore let one admin approve and settle the same request. This conflicts with the required two-person control.

Required design: persist separate approval and settlement actor IDs/timestamps, reject same-actor settlement, and keep append-only transition history. A draft-only design is required before altering the migration sequence.

### 2. Refund lifecycle is absent from migrations 001–009

These migrations include no refund request/review/completion tables or RPCs. Order status enum includes `refunded`, but an enum value alone does not implement refund authorization, provider settlement, ledger reversal, cumulative refund limits, or audit history. Do not expose a refund workflow in production until it is designed and independently tested.

### 3. Commission amount is not governed by a stored approved rate

`record_verified_order_payment` accepts `p_commission_minor` from the trusted service-role caller and checks only that it is nonnegative and not greater than the payment. The main sequence does not define an approved commission-rate configuration or derive the commission from an owner-approved rate. The trusted backend must not invent or hardcode a rate. Before accepting payments, add a governed configuration and deterministic server-side calculation, with explicit owner approval of the rate.

### 4. Release Gate assertions do not yet enforce maker-checker

`supabase/tests/release_gate_assertions.sql` checks tables, RLS, Storage privacy, grants, SECURITY DEFINER fixed search paths, ledger immutability and payout RPC availability. It does not currently assert distinct payout approver and paid confirmer, because the schema has no separate actor fields. Extend the gate after the approved schema design exists.

### 5. Test script is a mixed inspection/manual checklist

`supabase/tests/order_delivery_ledger_verification.sql` contains inspection queries and detailed manual JWT test cases. It is not an automated authenticated end-to-end suite. Passing catalog assertions cannot prove cross-user RLS, download entitlement, payment webhook signature validation, concurrency, or real browser behavior.

### 6. Setup guide is stale and conflicts with current migration filenames

`supabase/SETUP.md` describes older migration names and an older schema sequence (initial marketplace, admin workflows, security hardening, refund workflows and commission admin control). The current repository's `supabase/migrations` directory contains the numbered 001–009 sequence described above. The setup guide must be reconciled before anyone follows it; otherwise a person could apply instructions for a different schema generation.

### 7. Payment and digital delivery remain unactivated

- The payment-posting RPC is service-role-only and expects a trusted backend to verify provider signature, amount, currency, reference and idempotency first. No provider is selected or connected.
- Digital file storage is private with a 50 MiB bucket limit, but source-level checks do not replace MIME allow-list, file-signature validation, or controlled upload/download tests.
- A signed URL/entitlement policy must define what happens after refunds, chargebacks, product removal, or seller suspension.

## Required next batch

1. Draft maker-checker payout schema and transition design; do not apply it.
2. Design the refund lifecycle from first principles or explicitly keep refunds disabled; do not assume the Staging schema can be copied.
3. Specify the commission calculation contract; do not choose a rate without owner approval.
4. Reconcile `supabase/SETUP.md` with the canonical migration sequence after the schema contract is approved.
5. Add automated database assertions for maker-checker and refund boundaries, then authenticated JWT and browser tests in an isolated validation environment.

## Status

Read-only migration and test-source review completed. No database migration applied, no production changes, no payments, no payout transfers, no paid services, and no external authorization requested. This is not a runtime test or production release approval.
