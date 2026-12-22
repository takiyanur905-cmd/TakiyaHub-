# Post-merge release checkpoint — 2026-12-22

## Repository state

- Account lifecycle PR #34 is merged into `main`.
- Merge commit: `fa4cf87c94ac428941d69ae5ed2c151106b93024`.
- Merged PR: https://github.com/takiyanur905-cmd/TakiyaHub-/pull/34

## Exact-main CI evidence

- Quality workflow: https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/50976723862
- Tested SHA: `fa4cf87c94ac428941d69ae5ed2c151106b93024`.
- Result: **PASS — 7/7 jobs**.
- Passing jobs: static checks, migration release gate, payout maker-checker PostgreSQL tests, staging payout maker-checker draft tests, Seller NET payable PostgreSQL tests, full-schema PostgreSQL release gate, and desktop/mobile browser smoke.
- Full-schema checks included account lifecycle RLS/workflow runtime, SECURITY DEFINER ACL/search_path regression, refund lifecycle and seller-debt runtime, item-level refund allocation, private Storage policy tests, partial-refund commission cumulative-delta regression, and concurrent settlement race.
- All database tests ran against disposable CI PostgreSQL fixtures. Browser smoke used the repository's local test setup.

## Latest follow-up CI finding

- A later push at `3556a0e46812d654e35460b4cdd532418b628f66` deployed the GitHub Pages artifact successfully, but Quality workflow run `51130864720` failed only at the migration inventory gate.
- The gate correctly rejected `20261222000300_client_table_privilege_hardening.sql` because it was not in the reviewed active migration allowlist. The full-schema PostgreSQL Release Gate, static checks, browser smoke, and other database jobs passed in that run.
- The grant SQL is a draft, not an approved migration. It revokes/regrants table privileges and needs separate role-by-role compatibility review before it can enter the active migration chain.
- Follow-up branch `fix/park-unreviewed-client-grants` moves that file to `supabase/drafts/20261222000300_client_table_privilege_hardening.sql.draft`, outside the active migration directory. This preserves the proposal without silently approving or applying it.
- A further review found the previous inventory script only compared filenames and could label unreviewed account-lifecycle candidate migrations as an approved 17-file inventory. The branch now limits the active hosted baseline to the 16 migration bodies already cross-checked against hosted history and explicitly blocks candidate migrations 001–005 until independent review and hosted reconciliation are recorded.
- Candidate migration `20261222000100_account_lifecycle_controls.sql` is still in the active directory on this branch, so the migration-release-gate is expected to fail closed. This is an intentional release blocker, not a failed application regression. Static checks passed; the remaining PostgreSQL/browser jobs are being checked against the exact latest head.

## Scope and release decision

**Repository code is merged and exact-main CI passed at the recorded SHA. TakiyaHub is still NOT RELEASED.**

This checkpoint does not claim hosted Supabase Auth/Storage behavior, deployed-domain browser behavior, provider money movement, backup restore, or independent security/accounting sign-off.

The following external acceptance packages remain blocked until evidence is collected:
- EXT-01: canonical staging project and live schema/migration crosswalk.
- EXT-02: hosted Auth lifecycle and real email delivery.
- EXT-03: real private Storage API and byte-signature validation.
- EXT-04: verified non-production deployment URL and external desktop/mobile browser journeys.
- EXT-05: provider eligibility, sandbox webhooks, refund/payout lifecycle, and ledger reconciliation.
- EXT-06: encrypted off-site backup and verified restore.
- EXT-07: independent security/accounting review against the exact release commit.
- EXT-08: separate production migration plan and explicit authorization.

## Safety controls

- No hosted migration, deployment, Auth mutation, Storage object mutation, provider connection, payment, refund, payout, or money movement was performed by this checkpoint.
- Do not replay migrations 001–014. The live inventory and migration status must be re-confirmed read-only against the canonical project before preparing any production change.
- Migrations 015–017 remain subject to the documented staging and production release gates; passing disposable CI is not authorization to apply them to Live.
- Keep refund completion, payout settlement, and digital file transfer disabled until their respective external acceptance gates and separate activation approval pass.
- Never put passwords, OTPs, service-role keys, provider secrets, signed URLs, or personal data in repository evidence.

## Next permitted work

Continue with repository-only implementation and evidence preparation. Hosted project selection, new hosted resources, paid services, credentials, external provider onboarding, production migration, and deployment require separate explicit approval and advance cost disclosure where applicable.
