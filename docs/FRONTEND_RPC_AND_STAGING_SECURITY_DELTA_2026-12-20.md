# TakiyaHub frontend contract and staging security delta — 2026-12-20

## Scope and method
Read-only inventory of the current `main` branch `app.js` and the connected TakiyaHub-Staging Supabase security advisor. This is a source/live diagnostic, not a release approval.

## Frontend contract inventory
The current `app.js` calls these 12 RPCs:
- `get_seller_payable_summary`
- `get_seller_order_items`
- `get_entitled_product_file`
- `create_order`
- `apply_as_seller`
- `request_seller_payout`
- `cancel_seller_payout_request`
- `admin_review_seller_payout`
- `cancel_unpaid_order`
- `admin_advance_order`
- `review_seller_application`
- `review_product_listing`

It reads these public tables directly:
- `profiles`
- `seller_applications`
- `products`
- `product_files`
- `orders`
- `order_items`
- `order_status_events`
- `seller_payout_requests`

It uses the private Storage bucket `takiya-product-files`. Auth methods in use include signup, password login, password reset, session refresh/read, sign-out, and auth-state change handling. No service-role or secret key string was found in `app.js`.

## Live configuration blocker
The committed `config.js` still has empty `supabaseUrl` and `supabaseAnonKey`. The frontend therefore remains intentionally disconnected. Do not populate it with any service-role/secret key. A matching project URL and public anon/publishable key must be provided through an approved deployment configuration route after a compatible isolated environment exists.

## Live staging security advisor delta
A fresh read-only security advisor response for TakiyaHub-Staging (project ref `gfayftyjrbpxnajxtcve`) reports:
- 32 `authenticated_security_definer_function_executable` WARN findings.
- 4 `rls_enabled_no_policy` INFO findings: `journal_entries`, `journal_lines`, `ledger_accounts`, and `user_roles`.

The four no-policy findings are not automatically evidence of public exposure; actual grants and RLS behaviour must be considered together. The 32 callable SECURITY DEFINER warnings require per-function source, ACL, ownership/role-check review and authenticated negative tests. Do not blanket-revoke functions: some may intentionally be authenticated RPCs whose function bodies enforce roles and row ownership.

## Release blockers retained
1. Main frontend contract does not match the primary live database (legacy game schema).
2. Main frontend contract does not match Staging's alternate marketplace schema.
3. No isolated database matching migrations 001–009 has been provisioned and validated.
4. No controlled customer, seller and admin test identities are available for authenticated tests.
5. Password recovery, seller ownership, product moderation, private file delivery, order lifecycle, payout state transitions and admin privilege boundaries still need browser/JWT tests.
6. Production cutover, backup and rollback plan are not prepared.

## Next safe engineering steps
1. Provision a fresh isolated validation project only after the user approves the project choice and secure configuration route; do not reset or repurpose existing primary or staging projects.
2. Apply and validate migrations 001–009 in that isolated environment, then compare actual schema and RPC signatures with the inventory above.
3. Run negative tests for cross-user reads/writes, inactive sellers, non-admin admin RPC calls, forged file paths, unpaid downloads, duplicate/idempotent orders and payout transitions.
4. Run the complete browser lifecycle tests with controlled identities.
5. Only then prepare a production migration/rollback plan and separately evaluate payment/payout providers.

## Actions not performed
No database writes, migrations, project resets, user creation, credentials, frontend config changes, deployments, payment setup, payout setup, money transfers, paid purchases or new external authorizations were performed.
