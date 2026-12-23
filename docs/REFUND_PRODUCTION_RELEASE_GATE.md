# Refund Production Release Gate

Status: **BLOCKED — do not enable Refund UI or completion execution.**

## Required before launch
- [x] Item-level allocation and one-item-per-request schema deployed.
- [x] Customer request and Admin review RPCs deployed behind disabled UI flags.
- [x] Seller-specific Seller NET reversal, maker-checker, balanced journal, and concurrent partial-refund runtime coverage in disposable PostgreSQL.
- [x] Refund completion EXECUTE revoked from PUBLIC, anon, authenticated, and service_role.
- [ ] A real payment-provider refund adapter with authenticated webhook/confirmation, idempotency, duplicate-event handling, and reconciliation.
- [ ] A controlled end-to-end provider sandbox test covering success, failure, timeout, duplicate callback, and partial refund.
- [ ] Explicit decision on Supabase Auth leaked-password protection. This feature is Pro plan and above; current Free plan cannot enable it.
- [ ] Re-run the full Release Gate after the provider adapter is added.

## Current safe state
- `REFUND_REQUESTS_ENABLED=false`
- `REFUND_COMPLETION_ENABLED=false`
- Completion RPC is not executable by browser or service roles.
- No provider call or real-money transfer is implemented.

A successful schema/runtime test is not authorization to release real refunds. Keep this gate blocked until every unchecked item is evidenced.
