# Main migration backup and artifact discovery — 2026-12-21

## Scope
Read-only discovery through the connected Supabase and GitHub integrations. No SQL writes, migrations, branch/database creation, merge, or deployment were performed.

## Live Main migration ledger (read-only)
Supabase project `botosranvfrifjfudbtc` is `TakiyaHub`, region `eu-west-1`, PostgreSQL 17, status `ACTIVE_HEALTHY`.

The live migration ledger returns exactly 30 applied entries. The first 16 are the Main game/wallet/referral foundation and cleanup lineage, beginning with:
- `20261220115754_takiya_hub_core_foundation`
- `20261220115832_takiya_core_privilege_hardening`
- `20261220115900_takiya_wallet_rpc_safe_operations`
- `20261220115940_takiya_referral_codes_secure_rpc`

and ending with:
- `20261220224745_remove_legacy_game_demo_wallet_tables`

The remaining 14 entries cover the marketplace migrations and subsequent Main-only changes, ending with:
- `20261221080816_seller_net_payable_accounting`
- `20261221080926_product_storage_mime_allowlist`

This confirms the live ledger count and the latest applied version; it does not recover the SQL source for the first 16 entries.

## GitHub artifact and source discovery
Repository: `takiyanur905-cmd/TakiyaHub-`.

- Enumerated all seven visible repository branches. The known marketplace, quarantine, foundation, and seller-payable branches remain distinct; no branch was treated as an exact source for the missing Main foundation migrations.
- Queried GitHub Actions repository artifacts: `total_count=0`. No retained workflow artifact is available through that endpoint.
- Exact code-search queries for `20261220115754_takiya_hub_core_foundation` and `takiya_wallet_rpc_safe_operations` returned no results. GitHub code search is limited to the default branch, so this is not proof that no private/local/other historical copy exists.
- The connected Supabase tool surface exposes project metadata and migration history, but no database backup/export listing or download operation. No backup was requested, generated, or restored.

## Current PR state
PR #5 is still Open, Draft, and Unmerged. Its head is `1b80d9ba0ef108916ed0fa1f579619cb32dd6230`; base is `main`. The PR's current description continues to state that no merge, deployment, or live database change is authorized.

## Conclusion and release gate
The exact SQL source for Main's first 16 applied migrations remains unverified. GitHub Actions artifacts do not provide a recovery source in the currently accessible repository. A full-history disposable replay therefore remains blocked.

Do not reconstruct the missing SQL from live objects, substitute the quarantined marketplace SQL or the separate `foundation/core-platform` lineage, renumber migrations prematurely, or apply/merge/deploy anything to production.

## Next safe recovery path
A trusted Supabase backup/export or original source archive tied to this exact Main project and migration versions is still required for an **exact historical replay**. A separate catalog-derived marketplace compatibility fixture has since been built from the live catalog contract plus recovered Main-specific sources and passed CI; it is not a historical replay and must not be presented as one. The missing first 16 sources remain a provenance gap. Current release work can proceed only against the explicitly labelled compatibility fixture, with independent security review, real Supabase advisor review, deployed browser smoke tests, and separate release approval still required.