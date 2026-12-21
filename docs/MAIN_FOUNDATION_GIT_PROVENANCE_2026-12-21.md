# Git history provenance check — Main foundation migration sources — 2026-12-21

## Scope and safety

Read-only inspection of Git commit history and commit diffs in `takiyanur905-cmd/TakiyaHub-`. No Supabase changes, SQL execution, migration, merge, or deployment occurred.

## Repository origin evidence

The repository's initial commit is `0f2f101f6292e669705b088d2688291983665309`; its complete diff adds only the README title and description. It contains no Supabase migration source.

The first marketplace schema commit located by GitHub commit search is `e8f1b0f42f0abd1a502c0775665c9053ef1dc753` ("Add initial marketplace database schema and RLS"). Its diff adds a 215-line Marketplace schema using `profiles.role/account_status`, `products`, `orders`, `order_items`, ledger tables and marketplace RLS. It is not the Main project's earlier game/wallet/referral foundation.

A later marketplace/order-delivery foundation commit, `c3416fca62b023e9e0a39ac03c488e58cc7a2176`, adds a different 375-line Marketplace schema generation using `profiles.role/is_active`, `customer_id`, `pending_payment`, `*_minor`, private product files and payment-ledger functions. This also does not supply the missing Main game/wallet/referral migration chain.

## Search results for missing Main lineage

GitHub commit searches scoped to this repository for the exact Main migration identifiers and related terms returned no commits for:
- `takiya_hub_core_foundation`
- `takiya_wallet_rpc_safe_operations`
- `takiya_auth_bootstrap_and_verified_game_rewards`
- `remove_legacy_game_demo_wallet_tables`
- `enforce_wallet_transaction_shape`
- `referral`, `game`, `demo wallet`, and `wallet transaction` (no matching source commits; the only wallet hits were later read-only catalog test/documentation commits).

Code search in the repository's default branch also returned no results for `takiya_hub_core_foundation` or `demo_wallets referral_codes`.

This is bounded evidence from the connected repository's indexed Git history/search, not proof that no backup, unindexed branch, local clone, or external artifact exists.

## Conclusion

The connected repository's inspected Git history begins with Marketplace work and does not currently provide exact SQL source for Main's first 16 timestamped game/wallet/referral foundation and cleanup migrations. The six quarantined Marketplace SQL files and the separate `foundation/core-platform` lineage remain unsuitable substitutes.

The exact Main historical migration source gap remains open. Do not reconstruct the missing SQL from live objects, invent migration contents, relabel another schema lineage, or replay substitute files. A catalog-derived marketplace compatibility fixture now passes the current refund/payout/download runtime suite, but it is not a full historical replay. Remaining release gates are independent security review, live Supabase advisor review, deployed external-browser smoke tests, and explicit release approval.

## Next safe path

Search for a verified backup/export or other trusted artifact tied to the Main project and the exact migration versions. If no such artifact is available through the currently connected GitHub/Supabase sources, the honest option is to preserve this blocker and prepare a separately reviewed forward-only reconciliation plan—not to claim an exact historical replay.
