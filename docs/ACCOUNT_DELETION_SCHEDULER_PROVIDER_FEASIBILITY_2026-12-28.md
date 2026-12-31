# Account-deletion scheduler provider feasibility (2026-12-28)

Status: research and design only. No scheduler, secret, migration, deployment, project setting, or paid service was created.

## Executive decision

**Preferred candidate: Supabase Cron + pg_net, subject to a non-production security and plan check.** It avoids introducing another vendor and can call the existing `scheduled-account-deletion` Edge Function. It is not approved or ready to enable yet: the actual project's Cron availability, database login-role exposure, paused-project behavior, monitoring, and end-to-end retry semantics must be verified first.

Do not use the Supabase service-role key as the scheduled worker's bearer credential. The worker already expects a dedicated 64-hex-character `ACCOUNT_DELETION_SCHEDULER_SECRET` in `Authorization: Bearer <secret>`. A Cron HTTP request can be constructed with that header; Supabase's documentation example uses an `apikey` header for a Supabase key, so it must not be copied unchanged for this worker.

## Current repository facts

- `supabase/functions/scheduled-account-deletion/handler.ts` accepts POST only, rejects requests with an Origin header, requires an empty body, validates a 64-hex-character secret using constant-time comparison, and reads it from `Authorization: Bearer ...`.
- The function then uses its server-side `SUPABASE_SERVICE_ROLE_KEY` environment secret internally. That key must never be placed in Cron SQL, Vault request payloads, Git, browser code, or logs.
- The worker reads a maximum of five due request IDs and processes each with the existing atomic lease and eligibility checks. Its own wall-clock deadline is 45 seconds.
- `supabase/config.toml` sets `verify_jwt = false` for this function because the handler enforces its own machine-secret authentication.
- No Cron job, Vault secret, Edge Function secret, deployment, or live migration is configured by this PR.

## Supabase platform findings

- Supabase documents Cron as a Postgres module built on `pg_cron`; jobs can run SQL/functions or make HTTP requests, including calls to Edge Functions. Supabase recommends no more than eight concurrent jobs and no more than ten minutes per job.
- Supabase documents using `pg_net` with Cron to invoke Edge Functions, and recommends Vault for stored request credentials.
- Important credential exposure caveat: Supabase explicitly warns that any role able to log in to the database can read the decrypted key while the request waits, because `pg_net` writes it to `net.http_request_queue`. Before adopting this route, inspect actual database login roles and access to the queue. Do not assume Vault alone removes this queue exposure.
- The Cron/pg_net docs describe asynchronous HTTP dispatch. A successful SQL enqueue is not proof that the Edge Function completed successfully. Do not treat the Cron job's SQL run status alone as the worker's outcome.
- The worker's HTTP 503 response is not documented as an automatic retry signal for a `pg_net` Cron call. A periodic Cron invocation can re-read the due queue on its next run; active leases prevent duplicate work, and failed items become eligible again after lease expiry. This is a periodic recovery loop, not a guaranteed immediate HTTP retry.
- The current Free plan public price is $0/month and includes 500,000 Edge Function invocations. Free projects can pause after one week of inactivity. Public pricing does not list a separate Cron fee, but does not by itself establish that Cron is enabled for this particular project or that a Cron job prevents project pausing.
- Current Free-plan observability is limited: API/database logs are retained for one day; Metrics endpoint and Log Drains are not included. A production deletion workflow needs durable outcome records and an alert path independent of short-lived function logs.
- Hosted Edge Function limits list a 150-second wall-clock limit on Free and 400 seconds on Pro and above; request idle timeout is 150 seconds. The worker's 45-second deadline is within the published Free runtime limit, but real non-production testing is still required.

## Invocation/cost estimate

These are estimates for one worker invocation per scheduled run, assuming a continuously active project and no other usage. They are not a bill quote and do not include any external alerting provider.

| Cadence | Invocations per 30-day month | Share of 500,000 Free quota |
|---|---:|---:|
| Every 60 minutes | 720 | 0.144% |
| Every 15 minutes | 2,880 | 0.576% |
| Every 5 minutes | 8,640 | 1.728% |

At these volumes, the worker's scheduled invocations alone are far below the published Free-plan 500,000 monthly invocation allowance. Every invocation, including an unsuccessful response, counts toward usage; the project's other functions also consume the same quota. No separate Cron price was found on the public pricing page. **Budget assumption: $0 incremental only if the project remains on Free, Cron is available, all usage stays within included quotas, and no external service or paid upgrade is added.** Do not upgrade or purchase anything without the owner's explicit approval.

## Recommended design if later approved

1. Keep the manual Admin endpoint separate; never weaken its JWT/Admin authorization.
2. Provision a random 32-byte (64-hex-character) worker-only secret as an Edge Function secret and separately as a Cron credential. Never use the service-role key as the scheduler credential.
3. If using Vault + pg_net, first review all login-capable database roles and `net.http_request_queue` privileges. Document the short-lived queue exposure and decide whether it is acceptable. If not, compare a separate external scheduler, including its price and secret-handling terms, before choosing.
4. Send `Authorization: Bearer <ACCOUNT_DELETION_SCHEDULER_SECRET>`, POST, an empty body, and no Origin header. Do not copy the Supabase docs' `apikey: <service-role-key>` example literally.
5. Start with a conservative cadence only after testing (hourly is a reasonable initial candidate for a non-urgent 30-day deletion queue; cadence remains an owner decision). The five-item batch limit and leases provide bounded processing.
6. Monitor the actual HTTP response/request ID from `pg_net`, worker aggregate outcomes, stale due requests, and repeated failures. A Cron enqueue success is not worker success. The next periodic run can retry after lease expiry, but add a durable monitor/alert and manual Admin fallback.
7. Prove secret rejection, due-queue filtering, duplicate invocation safety, lease expiry recovery, partial batch failure, Storage/Auth cleanup retry, and monitoring in a separate non-production Supabase project.
8. Verify Free-project pause behavior and whether scheduled execution continues; do not assume the Cron activity keeps a Free project awake.
9. Only after a separate production release gate and explicit owner approval may any production secret, schedule, migration, or deployment be created.

## Open checks before any non-production setup

- Is the actual TakiyaHub Supabase project currently Free, and is it eligible for hosted Cron and pg_net?
- Which database roles can log in, and which can read the pg_net request queue?
- Does the project pause under its current activity pattern, and what happens to Cron during a pause?
- How will the HTTP response be collected and checked, given pg_net's asynchronous dispatch?
- What alert destination is acceptable, and can it be provided without paid service or additional account authorization?
- Is there a separate non-production Supabase project available? The repository runbook requires one; none has been verified in this review.

## Sources checked (official Supabase)

- Cron: https://supabase.com/docs/guides/cron
- Scheduling Edge Functions: https://supabase.com/docs/guides/functions/schedule-functions
- pg_net: https://supabase.com/docs/guides/database/extensions/pg_net
- Edge Function limits: https://supabase.com/docs/guides/functions/limits
- Pricing: https://supabase.com/pricing
- Billing: https://supabase.com/docs/guides/platform/billing-on-supabase

This is a feasibility assessment only. It does not enable automatic account deletion or authorize production processing.


## Live-project metadata verification (read-only, 2026-12-28)

The following checks were read-only metadata queries against the currently connected TakiyaHub Supabase project. No data, schema, settings, extensions, secrets, or jobs were changed.

- Supabase organization plan returned `free`.
- Project inventory returned exactly one project, `TakiyaHub` (`sgtxegownblxckdxlmbs`), status `ACTIVE_HEALTHY`, region `ap-southeast-1`.
- Branch inventory returned only the default `main` branch; it is not a separate disposable non-production project. No independent staging/non-production project was found in the connected organization.
- Installed-extension query returned `supabase_vault` only among `pg_cron`, `pg_net`, and `supabase_vault`. Thus `pg_cron` and `pg_net` are not currently installed in this project. No Cron schedule can be presumed active.
- The database catalog query showed several login-capable platform roles. Because `pg_net` is not installed, no `net.http_request_queue` table or queue grants were present to inspect. This does not prove that all login-capable roles would have access after installation; that must be tested in a disposable project before any credential is placed in the queue.
- `supabase_vault` is installed, but this alone does not mean a scheduler credential exists. No Vault secret was read, created, or modified.

### Updated decision

Do not install `pg_cron` or `pg_net` on the current project as a test. It is the only connected project and is the live TakiyaHub environment. The safe next prerequisite is a separately provisioned non-production project. Creating a project or development branch can incur cost; no cost quote has been requested and no project/branch has been created. Before requesting any quote or creation, the owner must choose/confirm the organization and review the quoted amount. No upgrade, paid branch, or project creation is authorized by the instruction to continue.

The project list and organization plan were obtained through read-only connected Supabase metadata actions; the database inspection was limited to catalog metadata (installed extensions, login-capable role names, and any pg_net queue grants). No application/customer records were queried.
