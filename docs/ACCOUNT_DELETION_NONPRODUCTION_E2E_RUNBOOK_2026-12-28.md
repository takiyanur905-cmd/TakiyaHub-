# Scheduled account-deletion non-production E2E runbook

Status: preparation only. No project credentials, service-role key, scheduler secret, or production access is stored in this repository.

## Safety boundary

Run this procedure only against a dedicated non-production Supabase project with disposable test users and test-only Storage objects. Never point the worker at the production project. Never copy a production service-role key or scheduler secret into CI logs, source files, issue comments, chat, or browser code.

The worker remains disabled until an operator separately provisions a non-production secret, deploys the reviewed migration and function to the non-production project, and explicitly configures a test-only invocation. This runbook does not authorize any production change.

## Required non-production prerequisites

- A separate Supabase project (not the production project) and a verified project URL.
- A dedicated test Auth user whose profile can be safely anonymized/deleted.
- A test account-deletion request created through the normal owner request flow and approved by a test Admin.
- A controlled test Storage object in the same private bucket/path pattern used by the deletion worker.
- The reviewed queue-reader migration applied to the non-production database.
- The scheduled worker deployed to that non-production project.
- A randomly generated 32-byte secret represented as 64 hexadecimal characters, provisioned only as the non-production Edge Function secret `ACCOUNT_DELETION_SCHEDULER_SECRET`.
- The non-production `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` Edge Function secrets, scoped only to that test project.
- A manual test invocation method that sends POST, an empty body, no Origin header, and `Authorization: Bearer <test-secret>`; do not put the secret in a URL.

If any prerequisite is missing, stop. Do not substitute production credentials or bypass the normal approval/cooling-off workflow.

## Test matrix

| Case | Setup | Expected result |
|---|---|---|
| Missing/incorrect secret | Call worker without secret and with wrong secret | HTTP 401; no queue processing |
| Browser-origin request | Include an Origin header | HTTP 403; no queue processing |
| Wrong method/body | GET or POST with a body | HTTP 405 / 400; no queue processing |
| Not-yet-due request | Approved test request with future scheduled_for | Not returned by queue reader; no claim |
| Cancelled/rejected/completed request | Create each terminal/non-approved state in disposable fixtures | Not returned for processing |
| Due approved request | Approved test request with scheduled_for in the past and no blockers | Claimed once and processed |
| Open obligation/refund | Add a test blocker or open refund | Request remains unprocessed; no anonymization |
| Private file cleanup | Attach a disposable private object to test seller | Object removed only after preparation; lifecycle request finalized |
| Storage failure after prepare | Cause controlled test-only Storage failure | HTTP 503; request remains retryable after lease expiry |
| Auth cleanup retry | Simulate retry after Auth soft-delete already happened | Worker recognizes deleted/absent Auth user and can finalize safely |
| Duplicate invocation | Invoke two test workers concurrently for the same due request | Atomic claim/lease allows at most one active processor |
| Batch isolation | First item fails, second item is valid | First item counted failed; second item still processed; overall HTTP 503 |
| Deadline | Simulate slow backend requests | Per-request abort and total deadline apply; no new request starts after deadline |

## Evidence to capture

For every case record only: test case name, UTC timestamp, HTTP status, aggregate response counts, lifecycle request status, whether a claim lease remains active/expired, and pass/fail. Do not capture Authorization headers, secret values, service-role keys, personal data, email addresses, phone numbers, document contents, or signed Storage URLs.

## Cleanup and exit criteria

1. Confirm every test request is either completed or safely returned to a retryable test state.
2. Remove disposable test Storage objects and test Auth users using the non-production project's approved cleanup process.
3. Revoke/rotate the non-production scheduler secret after the test.
4. Confirm no test schedule remains enabled unless a separate owner-approved staging schedule is intentionally retained.
5. Review logs for accidental sensitive data before sharing evidence.
6. Record failures and fix them in the Draft PR; rerun all relevant tests on the exact new commit.

## What this does not prove

Passing this non-production test does not authorize production deployment, prove production scheduler availability, set a production cadence, establish legal retention periods, or guarantee automatic account deletion in production. Production requires a separate owner decision, project-plan/scheduler verification, security review, monitoring/alert configuration, and explicit deployment approval.
