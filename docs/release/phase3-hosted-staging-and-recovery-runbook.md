# Phase 3 Hosted Staging, Backup/Restore & Recovery Runbook

Status: **Preparation only — no hosted execution, production change, or release authorization.**

This runbook closes the operational-documentation gap for Phase 3. It does not authorize access to, configuration of, or mutation of any hosted Supabase project. Use a separately provisioned disposable staging project only after the project owner explicitly authorizes that isolated test. Never substitute the canonical or production project.

## 1. Non-negotiable safety gates

- Keep Phase 3 PRs Draft and unmerged until the independent review and all release gates are complete.
- Do not run migrations against the canonical/production Supabase project.
- Do not place production keys, service-role keys, JWTs, passwords, or personal data in chat, source control, workflow logs, or artifacts.
- Use synthetic users, synthetic records, and a disposable staging project with no production data.
- Keep Refund Completion, Digital Delivery, payment execution, refunds, and payouts disabled.
- Stop immediately if the staging project reference, HTTPS origin, environment protection, or fixture ownership cannot be positively verified.
- A green CI run proves disposable CI behavior only. It is not evidence of hosted Auth, hosted Storage, backup recoverability, or independent approval.

## 2. Hosted Auth and Storage staging execution

### Before execution

1. An operator provisions a new, isolated Supabase staging project that contains no production data and is not linked to production users.
2. Record the project reference and project creation date in the restricted release evidence record. Do not publish secrets.
3. Confirm the GitHub Environment used by the manual hosted Storage/Auth workflow is protected by required reviewers. Confirm the workflow exact allowlist and protected-project denials from PR #97 before supplying any secrets.
4. Confirm the workflow targets only the staging project. The configured project reference must match the HTTPS project origin exactly; custom ports and known protected project references must be rejected.
5. Add only the minimum staging credentials required by the reviewed workflow to the protected Environment. Never use a production service-role key or production user JWT.
6. Create synthetic test identities for anonymous, unpaid, cross-seller, cross-customer, entitled-buyer, and demoted-seller cases. Use unique disposable email addresses and synthetic object names.

### Execute and observe

1. Review the workflow file and inputs at the exact PR #97 commit selected for the run. Confirm it is manual-only and uses the protected staging Environment.
2. Have an authorized operator start the workflow manually against the disposable staging project.
3. Capture the workflow URL, commit SHA, staging project reference (not its secrets), start/end timestamps, and each test case pass/fail result.
4. Verify denied access for anonymous, unpaid, cross-seller, and cross-customer cases; verify allowed access only for the entitled buyer; verify seller deactivation/demotion revokes access while preserving the paid buyer valid entitlement.
5. Verify every created Auth user and Storage object is tracked before write and deleted during cleanup. Any failed cleanup must fail the run and block the release.
6. Inspect workflow logs for leaked tokens, JWTs, signed URLs, email addresses, or other sensitive values. Redact evidence before sharing.

### Evidence record

Record: workflow URL; workflow commit SHA; staging project reference; operator/reviewer; UTC timestamp; test-case matrix; created fixture IDs/object keys in a restricted record; cleanup result; log-scrub result; and any failure with remediation. Do not record secret values.

Current status: **not executed**. No staging credentials or separately authorized staging project were provided in this work session.

## 3. Backup and restore rehearsal

### Backup readiness

- Identify the actual backup mechanism and retention configured for the disposable staging project. Do not assume a backup exists merely because a provider offers backups.
- Record backup type, creation timestamp, retention/expiry, project reference, and the operator who verified it.
- Confirm the backup is isolated from production and that access to it is restricted.
- Confirm the documented restore method and any provider-specific limitations before starting.

### Restore rehearsal

1. Create a fresh disposable restore target; never restore over production or the canonical project.
2. Create and verify a staging backup containing only synthetic data.
3. Restore that backup to the fresh disposable target using the provider supported procedure.
4. Verify schema/migration version, RLS enabled state, critical table row counts, storage object presence, and Auth behavior using synthetic accounts.
5. Re-run the relevant disposable SQL/RLS and application smoke tests against the restored target.
6. Record start/end time, backup identifier, restore target reference, restore duration, validation results, and any data loss or mismatch.
7. Delete the disposable restore target and fixtures after evidence capture; verify cleanup.

A backup/restore gate passes only when an actual restore has been completed and validated. A backup listing, screenshot, or written procedure alone is not restore evidence.

Current status: **not executed**. No hosted backup or restore operation was performed.

## 4. Rollback and incident response

### Before any separately approved deployment

- Identify the exact previous application commit and the tested rollback procedure.
- List every migration in deployment order and classify whether it is additive, destructive, or data-transforming.
- Prepare a forward-fix strategy for schema/data changes. Do not assume destructive SQL can be safely reversed.
- Define who can stop traffic, disable affected features, inspect logs, and authorize recovery.
- Confirm monitoring and alert ownership for Auth failures, Storage authorization denials, elevated database errors, unexpected privilege changes, and failed cleanup jobs.

### If a staging or later approved release fails

1. Stop the test/release and keep Refund Completion, Digital Delivery, payment execution, refunds, and payouts disabled.
2. Preserve redacted logs and the exact commit, migration, workflow run, and timestamps.
3. If only application behavior is affected, restore the previously approved application version using the documented deployment mechanism.
4. If schema/data changes are involved, do not blindly run down migrations or manually edit hosted data. Use the approved recovery plan and a reviewed forward corrective migration; restore from backup only after assessing the recovery point and data-loss implications.
5. Re-run the relevant security and regression tests in disposable staging before considering another release attempt.
6. Record incident owner, impact, containment, recovery actions, verification, and follow-up items.

## 5. Release evidence and sign-off

The Release Gate remains blocked until all of the following have evidence:

- Independent security review by someone who did not implement the changes, including review of all SECURITY DEFINER functions, RLS, grants, triggers, frontend rendering, and data-erasure behavior.
- Hosted Auth and Storage staging execution with successful cleanup.
- A completed backup/restore rehearsal with validation on a separate disposable target.
- Approved privacy/consent, retention, complaint, and moderation procedures.
- Named monitoring and incident ownership, plus a reviewed rollback/recovery plan.
- Separate explicit project-owner approval for each intended merge and deployment.

| Gate | Current state |
|---|---|
| Disposable PostgreSQL / CI | Exact PR #105 head `40b86ecd3c18b480733452dcd62172babe09948b` passed [Run #2925](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51552620118), all 9 jobs: full-schema disposable PostgreSQL, Phase 3 runtime/privacy, complete SECURITY DEFINER ACL inventory, FK index checks, payout/refund concurrency, browser smoke, static checks and fail-closed feature gates. This is disposable CI evidence only, not hosted staging or restore proof. Earlier evidence: PR #105 security-test head 1d192f34395fac7e42dd52833626f073618ae6ca — Run #2916, 9/9 jobs passed. Documentation refresh commit e35634ddc05d7746741a0f2e71bd6c73356ecfd9 — Run #2918, 9/9 jobs passed. Recovery-runbook evidence commit 91b4b4b01d4d2f4edaa294fa11c6d4980ce21250 — Run #2919, 9/9 jobs passed, including full-schema PostgreSQL, browser smoke, payout maker-checker, seller NET payable, and refund/digital-delivery fail-closed checks. Follow-up documentation-only commits 5a5631d620d548ab2f7b04ccbf1d612c4a33fcb9 and a2591e477a1b4ea3a87bb4d3cdab66d6383f38b5 were read back; the follow-up documentation/runbook head 5ac50ace9270f8f742d01dad3db6c1903d86c32c passed push CI [Run #2923](https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51552348969), all 9 jobs passed. This validates the exact tested commit only; any subsequent documentation commit requires its own CI result. |
| Independent security review | Pending |
| Hosted Auth/Storage staging | Not run |
| Backup/restore rehearsal | Not run |
| Operational/privacy sign-off | Pending |
| Merge/deploy authorization | Not granted |

**Do not mark Phase 3 released or enable gated commerce features based only on CI success.**
