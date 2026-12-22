# Bounded ZIP validation: hosted Edge runtime release gate

Status: **BLOCKED — hosted-runtime evidence not collected.** The `ENABLE_BOUNDED_ZIP_VALIDATION` flag must remain unset or false in every environment until this runbook is completed against a dedicated, non-production Supabase project.

This document is an operational test plan, not evidence that the parser is safe on Supabase's hosted runtime. Stock Deno CI tests validate parser behavior but do not reproduce hosted worker isolation, CPU accounting, memory accounting, or traffic scheduling.

## Safety constraints

- Never enable the flag on the production project for testing.
- Use a dedicated staging Supabase project and non-sensitive test accounts/files.
- Confirm the staging project ref and billing/usage impact before any deployment or test that could incur usage.
- Keep the function JWT requirement enabled. Use a real authenticated staging seller session and an allowed staging Origin.
- Use only synthetic ZIP fixtures. Do not upload customer files.
- Do not change production secrets, deploy to production, or alter production data as part of this gate.
- The flag is a kill switch: unset it immediately after any failed, inconclusive, or resource-limit test.
- Do not treat a successful HTTP response alone as proof of resource safety.

## Hosted test corpus

Prepare reproducible synthetic fixtures with recorded SHA-256 hashes:

1. Small valid DOCX, XLSX, PPTX, and EPUB packages.
2. Largest supported stored package near the 20 MiB compressed/archive limit.
3. Package with a valid DEFLATE member near the 8 MiB per-entry output limit.
4. Package with many small entries near the 128-entry limit.
5. High-compression-ratio member that must be rejected before inflation.
6. Declared-size mismatch and output-overrun member; parser must cancel decompression.
7. Bad CRC, truncated DEFLATE stream, malformed XML, duplicate/case-colliding paths, traversal path, encrypted entry, ZIP64 marker, external relationship, and macro/ActiveX/OLE payload cases.

Record each fixture's archive bytes, declared and actual expanded bytes, entry count, compression ratio, expected outcome, and hash. Never include an actual exploit payload or sensitive data.

## Execution sequence

1. Verify this is the dedicated staging Supabase project, not production. Record project ref and region in the test report.
2. Deploy the exact PR commit to staging only, with the ZIP feature flag still disabled. Confirm ordinary non-ZIP validation remains functional and ZIP validation fails closed before Storage object metadata/download access.
3. Review staging function logs and metrics baseline. Record the test window in UTC.
4. Enable the flag only in staging. Run fixtures one at a time first, then run two simultaneous maximum-budget requests to expose per-worker contention. Repeat the worst-case case at least five times.
5. Capture response status, function execution duration, CPU usage, memory usage/peak if exposed, worker restarts, timeouts, 546/resource-limit responses, and relevant function logs. Preserve timestamps and fixture hashes.
6. Disable the flag immediately after the run. Confirm ZIP requests again fail closed and non-ZIP validation remains functional.
7. Have a reviewer inspect the complete evidence before considering a separate production rollout decision.

## Proposed project acceptance thresholds

These are deliberately conservative **project release criteria**, not Supabase platform guarantees:

- No worker restart, out-of-memory event, timeout, 546/resource-limit response, or unhandled exception.
- Valid fixtures pass; every adversarial fixture is rejected with the expected 4xx response.
- Worst-case observed CPU stays at or below 1.0 second per invocation (50% headroom against the documented 2-second CPU limit).
- Observed peak memory stays at or below 128 MiB per worker (50% headroom against the documented 256 MiB worker limit).
- Two simultaneous worst-case requests do not exceed either threshold and do not cause cross-request failures.
- No test can write validation evidence for a changed Storage object; the existing before/after object-version check must continue to reject races.

If the platform dashboard does not expose a trustworthy per-invocation CPU or peak-memory measurement, mark that criterion **unmeasured** and keep the feature disabled. Do not substitute process estimates or stock Deno measurements for hosted evidence.

## Evidence record

Complete one row per fixture and concurrency scenario:

| Field | Value |
|---|---|
| PR commit SHA | |
| Staging project ref / region | |
| Function deployment version | |
| UTC test window | |
| Fixture name / SHA-256 | |
| Archive bytes / expanded bytes / entries | |
| Concurrency | |
| Expected / actual HTTP status | |
| Duration / CPU | |
| Peak memory / worker restart | |
| Logs / resource-limit events | |
| Pass / fail / unmeasured | |
| Reviewer and date | |

## Platform references

- [Supabase Edge Function limits](https://supabase.com/docs/guides/functions/limits)
- [Monitoring Edge Function resource usage](https://supabase.com/kb/troubleshooting/edge-function-monitoring-resource-usage)
- [Edge Function 546 troubleshooting](https://supabase.com/kb/troubleshooting/edge-function-546-error-response)

**Release decision:** until every required metric is measured and the evidence is reviewed, keep `ENABLE_BOUNDED_ZIP_VALIDATION` disabled. Completing this runbook does not itself authorize production deployment or flag activation.
