# TakiyaHub post-merge release status — 2026-12-21

## Verified repository state

- PR #4, `TakiyaHub Marketplace: Seller NET accounting and release gates`, was merged into `main`.
- Squash merge commit: `b9adac7cb26389e5362400e8e2f8176ba4321af5`.
- GitHub Actions push workflow run #1563 for that exact commit completed with conclusion **success**.
- All seven jobs passed: seller NET payable PostgreSQL tests; full-schema PostgreSQL release gate; payout maker-checker PostgreSQL tests; static checks; staging payout maker-checker draft tests; browser smoke; migration release gate.
- Browser smoke is local Playwright coverage with a mocked Supabase client. It is not a deployed-domain test and does not prove hosted Auth, email delivery, or real Storage behavior.
- PostgreSQL tests use disposable databases. They do not prove behavior against a dedicated hosted Supabase staging project.

## Owner-approved business rules preserved

- Public signup creates an ordinary customer account. Seller/admin privileges require separate authorization.
- Initial Marketplace commission is 0%; Seller NET is seller payable, not Marketplace income.
- Multi-seller Seller NET allocation is proportional to gross sales, with deterministic Largest Remainder distribution of leftover paisa.
- Refund requests apply to individual order items. Separate products require separate requests; a settled refund revokes access only for the refunded digital product.
- Partial Seller NET reversals are cumulative and proportional. Any negative Seller Payable created after a seller has withdrawn funds is recovered from future Seller NET before further payouts.
- Digital-product refund eligibility uses the approved seven-calendar-day policy and delivery/download evidence requirements; do not infer that missing evidence proves no download occurred.
- Payout approval and settlement require distinct administrator identities.
- Any future commission change requires fresh owner approval.

## Release blockers — not completed by the merge

1. **Dedicated hosted staging:** The known legacy staging project `gfayftyjrbpxnajxtcve` is schema-incompatible. A dedicated, schema-compatible Marketplace staging project and complete hosted migration run are still required.
2. **Hosted Auth:** Verify signup, email confirmation, login, logout, refresh, password recovery and role isolation using authorized synthetic accounts and actual email delivery.
3. **Hosted Storage:** Verify private upload/download, ownership and cross-seller denial, content-signature validation, MIME/size restrictions, signed URL expiry and revocation using synthetic files.
4. **Deployed browser:** Establish the verified public deployment URL and run desktop/mobile smoke tests, including direct-route refresh. The CI browser job is mocked/local only.
5. **Payment/refund provider:** No provider is selected or connected. Obtain written marketplace eligibility, BDT fee, refund, webhook, dispute and settlement terms; implement sandbox signature/idempotency/refund tests before any real funds.
6. **Backup/restore:** Produce an off-site backup and demonstrate a successful restore. Do not claim backup readiness from a schema dump alone.
7. **Independent review:** Complete external security and accounting review, including SECURITY DEFINER authorization paths, Seller NET, refund and payout reconciliation.
8. **Live rollout:** Any production migration, account creation, provider connection, paid service, payment/refund/payout activation or deployment requires its own explicit approval and documented rollback plan.

## Environment boundary

- Canonical primary Supabase project: `botosranvfrifjfudbtc`.
- Known legacy staging project: `gfayftyjrbpxnajxtcve`; do not reset or repurpose it as the release staging environment.
- Do not replay already-applied migrations on primary Live.
- Do not apply branch-only migrations/drafts to Live merely because CI passed.
- No real customer funds, provider transactions, refunds, payouts, or digital-file transfers are authorized by this status document.
- Never place a Supabase service-role key or provider secret in browser code, Git, or chat.

## Documentation precedence

This file records the post-merge state and supersedes stale statements in older README/runbook snapshots that describe PR #4 as open/unmerged or describe older release-gate coverage. Those older files should be reconciled in a separate documentation-only change; historical evidence should not be silently rewritten.

## Completion standard

TakiyaHub must not be described as 100% complete or production-ready until every applicable hosted, deployed, provider, backup/restore, and independent-review gate above has evidence recorded and separately approved.
