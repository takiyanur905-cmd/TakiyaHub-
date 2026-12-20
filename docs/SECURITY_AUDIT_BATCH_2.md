# TakiyaHub Security Audit — Batch 2

## Scope
Static review of migrations 0001–0005 and the Node API on foundation/core-platform. This is not a penetration test and does not certify production readiness.

## Findings to resolve before production
1. **Refund lifecycle incomplete:** request and admin decision RPCs exist, but a provider-confirmed refund completion/reconciliation flow and ledger reversal transaction are not implemented.
2. **Commission calculation needs review:** payment approval currently uses the order's stored commission amount. Verify that amount is calculated from an immutable pricing/commission snapshot, not client input, and add a journal posting in the same transaction.
3. **Payout reservation concurrency:** payout requests lock the seller profile row before calculating available balance. Confirm every payout path uses that same lock and add two-session concurrency tests.
4. **Idempotency constraints:** ensure idempotency keys are unique per actor and operation, not globally colliding across unrelated actions. Existing unique constraints must be inspected.
5. **Admin route coverage:** payment decision RPC checks finance role. Refund and payout RPCs also check finance role. Add admin list/overview routes only after confirming table columns and role taxonomy.
6. **RLS policy compatibility:** migration 0005 assumes the named policies and helper function exist exactly as in prior migrations. Apply migrations in a disposable Supabase project and run policy tests before production.
7. **Audit completeness:** privileged decisions should create immutable audit rows in the same transaction. Verify existing audit trigger coverage for all RPCs.
8. **Error leakage:** API currently forwards database error messages for financial RPC failures. Replace with stable public error codes; keep details only in server logs.
9. **Profile and listing lifecycle:** customer/seller profile update and listing moderation endpoints are not yet implemented.
10. **Payment evidence:** evidence URI must point to private storage with owner/admin-only access and signed, short-lived download URLs.

## Required tests
- Customer A cannot read Customer B orders/payments/refunds.
- Seller A cannot read Seller B orders/commissions/payouts.
- Non-finance role cannot execute payment/refund/payout review RPCs.
- Requester cannot approve their own refund; seller cannot approve own payout.
- Two simultaneous payout requests cannot reserve more than approved earnings.
- Duplicate idempotency keys return the same resource or a conflict, never duplicate money movement.
- Rejected/failed refund releases reservation; completed refund posts balanced debit/credit entries.
- Every journal transaction balances: total debits equal total credits.
- Migrations apply cleanly from an empty database and are repeatable in CI.

## Release decision
**NO-GO** until the above tests pass against a disposable Supabase environment, the financial RPCs receive independent review, and deployed-browser smoke tests pass.
