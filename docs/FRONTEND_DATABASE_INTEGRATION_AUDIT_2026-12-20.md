# TakiyaHub frontend-to-database integration audit — 2026-12-20

## Scope
Read-only review of the current `main` frontend files and the connected primary and staging Supabase projects. No code deployment, database writes, migrations, credential changes, payment actions, or external authorization changes were performed.

## Verified current state

### Frontend configuration
- `config.js` contains empty `supabaseUrl` and `supabaseAnonKey` values.
- `app.js` intentionally stops at startup and displays a setup notice while either value is empty.
- Therefore this committed frontend cannot connect to a Supabase project as currently configured.

### Main-branch frontend contract
The current `index.html` and `app.js` expect, among other things:
- `profiles.display_name, role, is_active`
- `seller_applications`
- `products` and `product_files`
- `seller_payout_requests`
- `get_seller_payable_summary`, `get_seller_order_items`, `apply_as_seller`, `review_seller_application`, `review_product_listing`, `admin_review_seller_payout`, and related RPCs
- order fields named `total_minor` and product fields named `price_minor`.

### Primary Supabase project: TakiyaHub
Project ref: `botosranvfrifjfudbtc`; status at audit time: `ACTIVE_HEALTHY`.
Its public schema contains nine tables: `profiles`, `game_scores`, `demo_wallets`, `demo_coin_transactions`, `wallet_balances`, `wallet_transactions`, `takiya_referrals`, `takiya_referral_codes`, and `game_result_events`. All nine reported RLS enabled. It does not currently contain the marketplace tables expected by the frontend.

### Staging Supabase project: TakiyaHub-Staging
Project ref: `gfayftyjrbpxnajxtcve`; status at audit time: `ACTIVE_HEALTHY`.
It contains a broader marketplace schema, but it does not match the current frontend contract:
- staging uses `user_roles` rather than `profiles.role/is_active`;
- staging uses `seller_profiles` rather than `seller_applications`;
- staging uses `digital_products` rather than the frontend's `products`;
- staging uses `payouts` rather than `seller_payout_requests`;
- staging order/payment amounts use paisa-named fields such as `total_paisa`, while the frontend expects `total_minor`;
- the current staging payout RPC signatures differ from the main-branch frontend calls and from the main-branch migration.

All 44 public staging tables reported RLS enabled at audit time. The `feature_catalog` contains 18 numbered revenue features; all 18 currently have `enabled=false`. This is a feature-catalog state, not proof that all 18 features are fully implemented or ready to activate.

## Release blockers
1. No matching Supabase URL/public key is configured in the committed frontend.
2. The current frontend schema/RPC contract does not match either the primary project's current schema or the connected staging schema.
3. The repository's main-branch marketplace migrations and staging's live marketplace schema are not interchangeable; in particular, payout tables, RPCs, amount units, and ledger models differ.
4. No Auth test users exist in staging at the time of the related release-gate audit; authenticated customer/seller/admin browser tests cannot yet be completed.
5. The security advisor still reports callable SECURITY DEFINER functions that require independent source/ACL review and authenticated negative tests.

## Safe next engineering sequence
1. Select the canonical marketplace schema and amount convention; do not mix primary, staging, and main-branch schema generations.
2. Produce a complete table/RPC contract map for the selected schema and update the frontend as one coherent change set.
3. Keep all credentials out of Git; configure only the matching project's public URL and anon/publishable key through the deployment's supported environment/config mechanism. Never use a service-role key in browser code.
4. In an isolated staging environment, create controlled customer, seller, and admin test identities through an approved secure route, then run authenticated RLS/RPC and browser lifecycle tests.
5. Reconcile payout, payment, refund, commission, and ledger semantics before enabling any financial workflow.
6. Only after successful tests and independent review should a production cutover plan and rollback plan be prepared.

## Explicitly not done
- No database schema or data was changed.
- No migration was applied to primary or staging.
- No frontend code was deployed or merged.
- No public or secret key was added to Git.
- No payment gateway, MFS transfer, seller payout, or paid service was activated.
- No new external access or authorization was requested.
