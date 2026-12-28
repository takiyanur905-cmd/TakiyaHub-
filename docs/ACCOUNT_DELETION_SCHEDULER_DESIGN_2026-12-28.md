# Account deletion scheduler — safe implementation design (2026-12-28)

## Decision

**Do not add a scheduled trigger to the current `process-account-deletion` endpoint as-is.** The endpoint intentionally requires a valid bearer JWT belonging to an active Admin and checks that Admin's profile. A database scheduler or server-side cron request authenticated only with a service-role key would not satisfy that Admin check. Weakening the existing Admin authorization to make cron work would create an unsafe privilege boundary.

The checked-in `supabase/config.toml` contains no `[functions.process-account-deletion]` schedule/configuration, and the reviewed migration, function, and workflow sources contain no account-deletion cron registration. The UI currently exposes an Admin-only button that invokes the function for a selected request. This proves a manual Admin-triggered path in source; it does not prove what may separately exist in the live Supabase dashboard.

## Recommended separation

Keep the existing endpoint as the manual Admin recovery/operations path. If automatic processing is later authorized, add a separate scheduled worker entry point with a distinct machine-to-machine authentication contract:

1. A managed scheduler (for example Supabase Cron) invokes a dedicated scheduled-worker Edge Function on a short, documented cadence.
2. The scheduler sends a dedicated high-entropy secret stored in Supabase Vault/Edge Function secrets. Never embed it in browser JavaScript, repository files, URL query strings, or logs.
3. The scheduled function validates the secret using a constant-time comparison, rejects all browser-origin requests, and does not accept a user-supplied request ID.
4. It queries only a bounded batch of due, approved deletion requests; the database claim RPC remains the authority for due-date, status, lease and concurrency checks.
5. Each request is processed using the existing lease/prepare/cleanup/Auth-soft-delete/finalize sequence. A batch limit and execution deadline prevent one invocation from monopolizing resources.
6. A failed item is recorded/left retryable without stopping unrelated requests. No request may bypass unresolved order, payout, payable, refund, or private-file enumeration checks.
7. The existing Admin endpoint continues to require a real active Admin JWT and remains separately auditable. Do not share the scheduler secret with the browser or an Admin session.

## Required safeguards before implementation

- Confirm the chosen scheduler's availability, billing/plan constraints, retry behavior, invocation timeout, and secret-management mechanism for the actual project.
- Design a database function that safely lists a bounded batch of due request IDs without exposing private worker claims to browser roles. The claim RPC must still re-check eligibility atomically.
- Add a dedicated scheduled Edge Function with secret rotation and constant-time verification. Avoid logging authorization headers or secret values.
- Add idempotency, lease-expiry recovery, partial-batch failure handling, bounded concurrency, and duplicate-invocation tests.
- Add tests proving: unauthorized calls fail; browser roles cannot list due requests; early requests cannot be claimed; cancelled/rejected/completed requests are skipped; competing invocations cannot double-process; failed storage/Auth cleanup remains retryable; one bad request does not starve the batch; and no sensitive payloads appear in logs.
- Add operational alerts for repeated failures and stale due requests, plus a documented manual Admin fallback.
- Test in disposable PostgreSQL and a non-production Supabase project before any production migration or scheduler configuration.

## User-facing policy wording until implementation is verified

Do not say "the account will automatically be deleted 30 days after approval." The source currently supports: "After Admin approval, a 30-day waiting period applies. The request can be cancelled before processing begins. Processing occurs after the waiting period once the deletion workflow is run and all outstanding obligations are cleared."

Do not promise erasure of every record: seller verification evidence and legally required financial/audit records may need restricted retention, and the actual retention periods still require owner/legal confirmation.

## Scope and safety

This document is a design proposal only. It does not create a scheduler, Edge Function, database migration, Vault secret, cron job, or production configuration. No live Supabase access, deployment, merge, or paid service was used.
