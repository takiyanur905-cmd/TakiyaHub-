# TakiyaHub live Marketplace schema and migration reconciliation

**Status: Historical inventory only; not a valid current-project migration baseline.** The 2026-12-21 inventory below references project `botosranvfrifjfudbtc`, which was not present in the connected TakiyaHub organization inventory checked on 2026-12-22. The connected organization instead listed active project `sgtxegownblxckdxlmbs` in `ap-southeast-1`. Do not assume migrations 001–014 are applied to that project. Re-read its migration history and schema before any future change. No production DDL is authorized by this document.

## Canonical project identity
- Project: TakiyaHub
- Historical project ref in the 2026-12-21 snapshot: `botosranvfrifjfudbtc`
- Current connected TakiyaHub project observed 2026-12-22: `sgtxegownblxckdxlmbs` (`ap-southeast-1`, `ACTIVE_HEALTHY`)
- The current project identity is separate from Takiya Win. The older inventory's migration/table/storage counts must not be transferred to the current project without fresh read-only verification.
- Legacy project ref: `gfayftyjrbpxnajxtcve`; it contains a different schema generation and is not a valid staging target.

## Applied migration history
The historical project ref `botosranvfrifjfudbtc` was recorded as containing Marketplace migrations 001–014, including. This is not evidence that the currently connected project `sgtxegownblxckdxlmbs` contains these migrations:
- Core Marketplace foundation (001), security hardening (002), orders/private delivery/ledger (003)
- Admin order operations (004), seller order view (005), admin bootstrap guard (006)
- Storage object approval guard (007), seller payable summary (008), seller payout requests (009)
- Payout maker-checker (010), profile self-update grants (011), seller legal documents (012)
- Seller NET payable accounting (013), product Storage MIME metadata allowlist (014)

**Do not replay any migration already recorded on the current project's migration history.** The prior 001–014 observation belongs to the historical project ref above. Reconcile the current project's exact migration history and schema first. Branch migrations 015–016 and the Main-schema refund lifecycle remain unapproved drafts; do not apply them to Live.

## Live schema inventory
The historical read-only catalog inspection of `botosranvfrifjfudbtc` recorded 14 Marketplace tables in `public`:
`profiles`, `seller_applications`, `products`, `orders`, `order_items`, `ledger_accounts`, `ledger_transactions`, `ledger_entries`, `payment_records`, `product_files`, `order_status_events`, `seller_payout_requests`, `seller_payout_events`, and `seller_application_documents`.

All 14 historical tables had RLS enabled at the time of that inspection. This is not a current-project table inventory or proof that every policy or RPC authorization path is correct.

The prior inventory recorded zero Auth users, orders, payment records, ledger transactions/entries, payout requests, and objects in the two Marketplace private buckets. Reconfirm these counts before relying on them for a later operation; do not create users or data as part of a read-only review.

## Private Storage inventory and blockers
- `seller-application-documents` is private, with a 10 MiB limit and PDF/JPEG/PNG MIME metadata allowlist.
- `takiya-product-files` is private, with a 50 MiB limit. Migration 014 adds MIME metadata restrictions.
- Storage metadata and RLS do not prove actual file bytes are safe. Server-side content-signature validation and real Storage API tests remain required.
- No hosted upload/download, cross-seller denial, signed URL expiry/revocation, or byte-signature result is claimed here.
- Digital-file transfer remains fail-closed.

## Security observations and outstanding review
- A previous source/ACL review found no anon EXECUTE grant on the reviewed Marketplace SECURITY DEFINER RPCs and documented fixed search_path usage.
- The review also identified authenticated-callable SECURITY DEFINER functions whose authorization paths still require independent adversarial review. Do not blindly revoke grants; that may break intended app flows.
- RLS enabled is not equivalent to a complete authorization audit.
- A previous Performance Advisor snapshot reported foreign keys without covering indexes. Review query patterns and add only justified indexes through a forward-only reviewed change; do not modify Live during an audit.

## Staging incompatibility
The known legacy project `gfayftyjrbpxnajxtcve` is not schema-compatible with the current Marketplace migration chain. Do not reset, rename, or repurpose it as a shortcut. A dedicated schema-compatible hosted staging project is still required. Creating a project may incur cost or require new authorization; do not create one or activate a paid resource without explicit approval and advance cost disclosure.

## Required next steps
1. Obtain explicit approval and cost disclosure before creating/selecting a new hosted staging resource.
2. Back up the staging project and apply the exact reviewed Main migration chain to that non-production project only; stop on the first SQL error.
3. Run hosted Auth lifecycle and role-isolation tests with authorized synthetic accounts and real email delivery.
4. Run private Storage upload/download, cross-seller denial, byte-signature, MIME/size, and signed URL expiry/revocation tests.
5. Verify the public deployment URL, then run desktop/mobile browser tests including direct-route refresh.
6. Select a payment provider only after written confirmation of Bangladesh marketplace eligibility, BDT fees, digital-goods acceptance, split settlement, refund/dispute and payout terms. No provider is selected or connected.
7. Complete provider-sandbox webhook/replay/idempotency/refund tests, full off-site backup and verified restore, and independent security/accounting review.
8. Present exact diffs, migration checksums, backup/rollback plan, and impact for separate owner approval before any production operation.

## Release boundary
- Never replay a migration already applied to the current primary project. The old 001–014 inventory is not sufficient evidence for the current project.
- Do not apply migrations 015–016 or the refund draft to Live without separate review and explicit approval.
- Do not enable payment, refund completion, payout execution, or digital-file transfer.
- Do not create Auth users, send emails, connect providers, incur paid costs, deploy, or move funds without separate approval.
- Preserve existing data and migration history. No reset/drop/recreate of Live is authorized.
