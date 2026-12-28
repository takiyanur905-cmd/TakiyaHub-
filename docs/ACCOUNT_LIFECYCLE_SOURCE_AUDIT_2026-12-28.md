# Account lifecycle and deletion source audit — 2026-12-28

## Scope and evidence

Read-only review of the PR branch source:
- `app.js` account lifecycle UI and handlers
- `supabase/migrations/20261222203109_account_lifecycle_controls.sql`
- `supabase/migrations/20261223045958_revoke_service_role_from_user_lifecycle_rpcs.sql`
- `supabase/migrations/20261223052003_consolidate_account_lifecycle_insert_policy.sql`
- `supabase/migrations/20261223115543_account_deletion_worker_atomic_lease.sql`
- `supabase/functions/process-account-deletion/index.ts`
- `supabase/config.toml`
- `supabase/tests/account_lifecycle_runtime.sql`
- `supabase/tests/account_deletion_worker_atomic_lease_runtime.sql`

This is a source-code review only. No live Supabase project settings, deployed Edge Function, Auth provider, backups, logs, Storage lifecycle, or production database were accessed.

## Verified source behavior

1. **User request and identity check**
   - The account UI requires a 5–500 character reason and an explicit confirmation.
   - Before submitting the request, the UI re-authenticates with the current email/password and checks that the returned user ID matches the active session.
   - The request is created through `request_account_deletion`; the user can see request status and scheduled time.
   - The owner can cancel while status is `requested` or `approved`; cancellation is not available after processing starts.

2. **Admin review and cooling-off**
   - Admin approval records reviewer, timestamp, reason, and schedules deletion for 30 days after approval.
   - Rejection records an Admin reason.
   - The runtime test checks that approval creates a 30-day cooling-off period, that the worker cannot run early, and that the owner can cancel.
   - The worker claim RPC only accepts approved requests once `scheduled_for` is due, or an already-processing retry.

3. **Worker authorization and concurrency**
   - The Edge Function checks the caller's bearer token and requires an Admin profile before starting.
   - The worker uses a service-role client internally and obtains a database lease with a random claim token.
   - Lease renewal, release, retry, and finalization are tied to that token; competing workers cannot own the same unexpired lease.
   - The runtime test covers competing claims, renewal by the correct/incorrect token, claim release, expiry/reclaim, preparation retry, finalization, and service-role-only RPC privileges.
   - `supabase/config.toml` does not set `verify_jwt = false` for this function; the function also performs its own caller authorization.

4. **Deletion blockers and fail-closed checks**
   - The worker checks unresolved customer orders, seller orders, payout requests, and non-zero seller payable balances.
   - It separately checks open refund requests for orders connected to the account.
   - Missing refund schema, query failures, or inability to enumerate files stop the operation rather than silently allowing deletion.
   - The lifecycle runtime test checks that missing refund schema blocks deletion and that refunded versus unrefunded digital product entitlements are treated differently.

5. **Data cleanup behavior**
   - Source-level deletion anonymizes profile and seller/listing identity fields, removes eligible private product files, and performs Supabase Auth soft deletion before marking the lifecycle request completed.
   - The source includes a retention exception for seller verification documents kept privately for legal review. The inspected migrations do not define a concrete retention duration for those documents.
   - Therefore the product must not promise immediate erasure of every record or file.

## Remaining release blockers / owner decisions

1. **No automatic due-date scheduler verified.** The reviewed source provides an Admin-triggered Edge Function button and due-date enforcement, but the checked-in Supabase config does not define a scheduled invocation. Unless a separately managed scheduler is verified in the live project, an Admin must manually trigger due requests. Do not describe deletion as automatically executed on day 30.
2. **Retention schedule is undefined.** Set and legally review a specific retention period and deletion criteria for seller verification documents, audit records, financial/order records, backups, and infrastructure logs before publishing definitive retention promises.
3. **Production configuration is unknown.** Confirm deployed Auth settings, enabled email providers, session/re-auth behavior, Edge Function deployment and secrets, backup retention, Storage lifecycle, log retention, and actual scheduled jobs in the project dashboard before finalizing the Privacy Policy.
4. **Privacy request contact/process needs owner confirmation.** The public contact details exist, but the operational process, response target, identity verification, escalation and appeal path for privacy requests are not established by the reviewed source.
5. **Cancellation boundary must be clearly explained.** Users can cancel before worker processing begins; once the request is in `processing`, the self-service cancellation control is hidden and no cancellation RPC path was found in the reviewed UI.

## Test evidence

On PR head `961f6f0c6ef81a564bd5a223e103328148f002f3`:
- Quality Checks workflow run `52263684646`: completed successfully.
- Combined delivery/refund runtime workflow run `52263684601`: completed successfully.

The lifecycle-specific SQL runtime tests are present in the repository and are included in the quality workflow's broader database test path. Passing CI validates the tested disposable environment and this commit; it does not prove the live Supabase project has the same migrations or settings.

## Conclusion

The source implements a reasonably guarded, Admin-reviewed, 30-day deletion-request workflow with owner cancellation before processing, obligation checks, worker leases, and retry-aware Auth cleanup. It is **not yet sufficient to finalize the public Privacy Policy or claim fully automatic day-30 deletion**. The remaining work is production-configuration verification, scheduler verification/implementation, and owner/legal decisions on retention and privacy-request handling.

No live database, deployment, merge, external authorization, or paid service was changed by this audit.
