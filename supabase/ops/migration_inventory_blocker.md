# TakiyaHub live Marketplace schema and migration reconciliation

**Status: Canonical primary project has the 14 Marketplace migrations listed below applied. The hosted migration ledger also retains 16 earlier game/wallet-era migration and cleanup records (30 records total). Branch-only migrations 015–016 and the newer refund lifecycle draft are not applied to Live. No production DDL is authorized by this document.**

## Canonical project identity
- Project: TakiyaHub
- Project ref: `botosranvfrifjfudbtc`
- Inventory date: 2026-12-21
- This is the canonical Marketplace primary project, separate from Takiya Win.
- Legacy project ref: `gfayftyjrbpxnajxtcve`; it contains a different schema generation and is not a valid staging target.

## Applied migration history

A fresh read-only `list_migrations` inventory on 2026-12-21 returned **30 migration-ledger records**. These are not 30 Marketplace migrations:
- **16 retained historical records** from the earlier TakiyaHub game/wallet-era schema and its cleanup.
- **14 Marketplace migration records** listed below.

The 14 Marketplace migration records, in the order returned by the hosted migration ledger, are:

| Marketplace sequence | Hosted version | Migration name |
|---|---|---|
| 001 | `20261220224756` | `20261220000100_core_marketplace` |
| 002 | `20261220224801` | `20261220000200_security_hardening` |
| 003 | `20261220224806` | `20261220000300_orders_delivery_ledger` |
| 004 | `20261220224811` | `20261220000400_admin_order_operations` |
| 005 | `20261220224815` | `20261220000500_seller_order_view` |
| 006 | `20261220224819` | `20261220000600_admin_bootstrap_guard` |
| 007 | `20261220224824` | `20261220000700_storage_object_approval_guard` |
| 008 | `20261220224829` | `20261220000800_seller_payable_summary` |
| 009 | `20261220224833` | `20261220000900_seller_payout_requests` |
| 010 | `20261220224839` | `20261220001000_seller_payout_maker_checker` |
| 011 | `20261220230351` | `profiles_self_update_column_grants` |
| 012 | `20261220233145` | `seller_application_legal_documents` |
| 013 | `20261221080816` | `seller_net_payable_accounting` |
| 014 | `20261221080926` | `product_storage_mime_allowlist` |

The retained historical records include the earlier profile, wallet, referral, auth-trigger and game-audit work, plus cleanup records named `remove_legacy_game_demo_wallet_tables` and `remove_legacy_game_wallet_rpc_and_auth_trigger`. Their presence in migration history does not mean those legacy game/wallet tables or RPCs remain in the current Marketplace schema.

**Do not replay Marketplace migrations 001–014.** Branch migrations 015–016 are not applied to Live. The Main-schema refund lifecycle remains a branch-only draft and must not be applied to Live.

## Live schema inventory
A fresh read-only `list_tables` inspection recorded exactly 14 Marketplace tables in `public`:
`profiles`, `seller_applications`, `products`, `orders`, `order_items`, `ledger_accounts`, `ledger_transactions`, `ledger_entries`, `payment_records`, `product_files`, `order_status_events`, `seller_payout_requests`, `seller_payout_events`, and `seller_application_documents`.

All 14 tables were reported with RLS enabled. A separate catalog-level invariant check also found zero ordinary or partitioned public tables without RLS. These are point-in-time observations, not proof that every policy or RPC authorization path is correct.

The earlier inventory recorded zero Auth users, orders, payment records, ledger transactions/entries, payout requests, and objects in the two Marketplace private buckets. Those historical row counts have not been re-established by this migration-history check; do not rely on them for a later operation without a fresh read-only count. Do not create users or data as part of a read-only review.

## Private Storage inventory and blockers
- `seller-application-documents` is private, with a 10 MiB limit and PDF/JPEG/PNG MIME metadata allowlist.
- `takiya-product-files` is private, with a 50 MiB limit. Migration 014 adds MIME metadata restrictions.
- A fresh read-only Storage inspection found RLS enabled on `storage.objects`, seven object policies, and zero public buckets.
- Storage metadata and RLS do not prove actual file bytes are safe. Server-side content-signature validation and real Storage API tests remain required.
- No hosted upload/download, cross-seller denial, signed URL expiry/revocation, or byte-signature result is claimed here.
- Digital-file transfer remains fail-closed.

## Security observations and outstanding review
- A previous source/ACL review found no anon EXECUTE grant on the reviewed Marketplace SECURITY DEFINER RPCs and documented fixed search_path usage.
- The review also identified authenticated-callable SECURITY DEFINER functions whose authorization paths still require independent adversarial review. Do not blindly revoke grants; that may break intended app flows.
- RLS enabled is not equivalent to a complete authorization audit.
- The latest Supabase Security Advisor still reports 14 authenticated-callable SECURITY DEFINER RPC warnings. These are intentional app-facing RPC candidates requiring authorization-path review; the warning count alone does not establish a vulnerability. The latest Performance and Health issue checks returned no warning findings.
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
- Never replay Marketplace migrations 001–014 on the canonical primary project.
- Do not apply migrations 015–016 or the refund draft to Live without separate review and explicit approval.
- Do not enable payment, refund completion, payout execution, or digital-file transfer.
- Do not create Auth users, send emails, connect providers, incur paid costs, deploy, or move funds without separate approval.
- Preserve existing data and migration history. No reset/drop/recreate of Live is authorized.
