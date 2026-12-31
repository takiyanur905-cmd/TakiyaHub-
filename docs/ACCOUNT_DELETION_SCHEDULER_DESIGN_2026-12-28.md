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

## Implementation status in this PR (source only)

The PR now includes the first implementation layer, while automatic execution remains disabled:

- `list_due_account_deletion_requests(integer)` is a bounded (1–25), service-role-only queue reader. Its disposable PostgreSQL test covers due/future status filtering, active/expired leases, batch limits, and browser-role denial.
- `scheduled-account-deletion` is a separate Edge Function entry point. It rejects any request carrying an `Origin` header, accepts POST only, requires an empty body, and validates a fixed 64-hex-character machine secret from `ACCOUNT_DELETION_SCHEDULER_SECRET`.
- The worker reads at most five due IDs per invocation and reuses the existing atomic claim, obligation/refund/file checks, preparation, private Storage cleanup, Auth soft-delete, and finalization RPCs. A failed item does not stop later items in the bounded batch.
- A batch with any failed item returns HTTP 503 (not a false HTTP success), allowing a configured scheduler with retry support to retry after claim leases expire; empty/successful batches return HTTP 200. Unit tests cover this retry signal.
- The function is configured with `verify_jwt = false` only because it validates its own machine secret. The secret itself is not committed, configured, or exposed to the browser.
- Deno type/security tests and the PostgreSQL queue runtime test are included in CI.
- Each worker invocation has a 45-second wall-clock deadline. The Supabase client's shared fetch transport now applies an abort signal to every backend HTTP request, with a 15-second per-request cap further limited by remaining invocation time; it refuses to start a request after the overall deadline. Tests cover both an already-expired deadline and cancellation of an in-flight request.
- Aborting a client HTTP request does not prove that a remote server-side operation was rolled back. Therefore post-prepare failures/timeouts retain the claim lease for expiry/retry, Storage removals remain safe to repeat, and Auth cleanup checks whether the user is already soft-deleted before retrying. The database claim/lease and completion RPCs remain authoritative; this is not a distributed transaction guarantee.

**Not enabled:** no scheduler/cron trigger, Vault entry, Edge Function secret, deployment, migration application to the live project, or live Supabase settings were created. The function cannot process requests until an operator separately provisions a high-entropy 32-byte secret (64 hex characters), deploys the function and migration, and configures an approved scheduler to call it. Scheduler availability, plan limits, cadence, timeout, retry policy, and alert destination still require confirmation for the actual project.

This remains an unmerged Draft PR. Until a non-production end-to-end invocation and operational monitoring are verified, the account-deletion process must not be described as automatic.
