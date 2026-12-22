# TakiyaHub Live Release Checkpoint — 2026-12-23

## Release result

**Website deployed; transaction release remains blocked.**

- Public website: https://takiyanur905-cmd.github.io/TakiyaHub-/
- Hosting: GitHub Pages, deployed from `main`.
- Canonical Supabase project: `sgtxegownblxckdxlmbs`.
- Database: Postgres 17, region `ap-southeast-1`, project status ACTIVE_HEALTHY.
- PR #68 merged: https://github.com/takiyanur905-cmd/TakiyaHub-/pull/68
- Merge commit: `cafb96e64e3b7a62792f0df535fa94c15807a8f7`.
- Exact-commit quality CI run #2363 passed all 7 jobs: https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51162439328
- GitHub Pages deployment run #7 succeeded: https://github.com/takiyanur905-cmd/TakiyaHub-/actions/runs/51162439432

## Live database changes

The canonical project had migrations 001–016 before this release. The following three migrations were applied successfully in order:

| Applied Supabase version | Migration | Result |
|---|---|---|
| `20261222203109` | Account lifecycle controls | Applied |
| `20261222203112` | Client table privilege hardening | Applied |
| `20261222203114` | Seller product client write grants | Applied |

The matching repository migration filenames use these exact versions to keep future CLI migration history aligned. Do not rename these files or manually edit `supabase_migrations.schema_migrations`.

Post-apply verification passed:
- Authenticated users have only approved profile column updates; no broad profile table update.
- Anonymous users cannot read private profiles.
- Browser roles cannot insert orders or directly write payment records.
- Seller product insert/update grants are column-limited; seller ownership/status RLS policies remain present.
- Product file metadata access remains subject to existing RLS.
- Account lifecycle table and deletion blocker view exist.

Preflight row counts at deployment time: 0 Auth users, 0 orders, 0 products, 0 uploaded Storage objects, and 6 pre-created ledger accounts.

## Security Advisor

Supabase Security Advisor continues to report 14 authenticated-callable SECURITY DEFINER functions. These are the 14 reviewed authenticated application RPC entry points. Their function bodies, ownership checks, fixed search paths, row scoping, and expected browser execution were reviewed in `docs/SECURITY_DEFINER_RPC_REVIEW_2026-12-23.md`. Do not blanket-revoke authenticated execution; doing so would break intended app operations. Reassess the warning if the RPC allowlist changes.

## Not enabled

- No payment provider, webhook signature verification, or real-money payment acceptance.
- No provider-driven refund completion or seller payout transfer.
- No production digital-file transfer; the relevant UI/backend paths remain fail-closed.
- No Auth test users were created and no emails sent.

## Remaining release blockers

- Hosted Auth signup, confirmation email, login/logout, recovery, and role isolation with synthetic accounts.
- Full deployed desktop/mobile user journeys in clean browsers.
- Private Storage upload/download and server-side byte-signature validation.
- Full encrypted off-site backup and verified restore.
- Independent external security/accounting review, including Seller NET/refund/payout reconciliation.
- Monitoring, incident response, rollback, and legal/privacy/consumer/tax review.

**Status:** WEBSITE DEPLOYED — TRANSACTION RELEASE BLOCKED. A successful static deployment and green CI do not establish payment readiness. Do not accept customer funds until the remaining gates are completed.
