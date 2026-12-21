# Main catalog compatibility fixture inputs

These SQL files are copied byte-for-byte from the reviewed source branch `fix/seller-payable-net-earnings` and are used **only** to construct a disposable PostgreSQL compatibility fixture in CI.

They are not placed in `supabase/migrations/`, are not applied to Main, and do not claim to reconstruct the missing historical migration chain.

## Fixture order

1. `011_profiles_self_update_column_grants.sql` — recovered source file version was `20261220001100_profiles_self_update_column_grants.sql`. Main's live ledger records the corresponding applied change as `20261220230351_profiles_self_update_column_grants`. The current live column grants were inspected and match the source behavior: authenticated can update `display_name` and `phone`, but not `role` or `is_active`.
2. `012_seller_application_legal_documents.sql` — recovered source file version was `20261220001200_seller_application_legal_documents.sql`. Main's live ledger records `20261220233145_seller_application_legal_documents`. The live `review_seller_application(uuid,boolean,text)` body was read from `pg_get_functiondef` and matches the source function body; live table, policy, and private bucket definitions were inspected.
3. `013_seller_net_payable_accounting.sql` — recovered source file is `20261221080816_seller_net_payable_accounting.sql`, matching Main's applied version. Its payment RPC body and service-role-only ACL were inspected against Main.
4. `014_product_storage_mime_allowlist.sql` — recovered source file is `20261221080926_product_storage_mime_allowlist.sql`, matching Main's applied version. Its header says `REVIEW DRAFT ONLY`, which is retained intentionally; live bucket settings and the validated product-file MIME constraint match the inspected effects. It is used here only on disposable CI PostgreSQL.

## Important limitations

- The first 16 Main historical game/wallet/referral SQL sources remain unavailable. The later cleanup migration source for legacy game-wallet objects is also not recovered in this repository branch.
- The fixture starts from the repository's canonical marketplace migrations 001–010, then applies these four Main-specific compatibility sources. It represents the current marketplace/ledger/payout/Storage contract relevant to refund integration, not a complete Main history replay.
- Supabase Auth and Storage are represented by the minimal disposable stubs in `full_schema_ci_bootstrap.sql`; this is not the hosted Supabase internal schema.
- CI must assert the captured Main catalog contracts before applying the refund draft. Any mismatch is a blocker, not something to silently normalize.
