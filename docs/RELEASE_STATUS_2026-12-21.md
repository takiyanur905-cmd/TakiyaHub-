# TakiyaHub release status — 2026-12-21

## Current state

- Repository: `takiyanur905-cmd/TakiyaHub-`
- Release PR: #4, base `main`, head `fix/seller-payable-net-earnings`.
- PR remains Draft/Open and is not merged or deployed.
- Connected Supabase project: `TakiyaHub` (`botosranvfrifjfudbtc`).
- Live project migration history contains Marketplace migrations 001–012. Migration 013 is prepared in this PR only and has **not** been applied to the live project.
- Live read-only counts: orders 0, order items 0, payment records 0, ledger transactions 0, ledger entries 0, seller payout requests 0.
- No payment, refund, payout, seller transfer, user signup, or email was initiated during this accounting correction.

## CI evidence

- Latest push head: `b6becbbf87d48628447b3de0ae20a63007889f5d`.
- Push workflow run `50722389980` completed successfully with all six jobs passing: static checks, migration release gate, full-schema PostgreSQL release gate, payout maker-checker PostgreSQL test, Staging payout/refund integration test, and isolated Seller NET payable PostgreSQL test.
- The full-schema disposable PostgreSQL job applied migrations 001–013 in order and passed the global SECURITY DEFINER assertions, Migration 012 evidence RLS tests, payout lifecycle/RLS tests, Seller NET payment-recognition test, partial-refund cumulative-delta math regression, and concurrent payout settlement race.
- The isolated Seller NET job passed payment/payout NET lifecycle, integrated refund-debt/future-NET payout tests, and Seller NET ledger release assertions.
- These are disposable PostgreSQL tests. They do not prove live JWT/Auth/email/browser/provider behavior or independent review.

## Seller NET accounting correction — prepared and tested, not live-applied

The owner approved proportional multi-seller Seller NET allocation by each seller's gross line value, with deterministic Largest Remainder distribution of leftover minor units.

Forward-only migration `20261221000100_seller_net_payable_accounting.sql`:
- Defines `orders.commission_minor` / `p_commission_minor` as the **total Seller NET payable**, not Marketplace revenue.
- Allocates that total proportionally across sellers using gross line totals and seller UUID as the deterministic tie-break.
- Credits each seller's own Seller Payable liability account with their allocated NET.
- Credits the residual captured amount to liability account code `2200` (Marketplace Retained Amount — Pending Classification).
- Does not credit income account `4000`.
- Keeps payment posting restricted to the trusted `service_role`; the replacement checks the JWT role claim through `auth.jwt()`.

The migration and its full-schema runtime test passed in disposable PostgreSQL. It has not been applied to the live Supabase project. Do not enable payment processing until the remaining accounting and provider gates are closed.

## Remaining release blockers

1. **Marketplace fee basis is not decided.** Seller NET means buyer payment less the Marketplace's determined fee, but the fee rate/formula (zero, fixed, percentage, tiered, or admin-configured) has not been approved. Do not invent a rate.
2. **Main-schema refund lifecycle is not implemented.** The agreed rule is proportional Seller NET reduction (e.g. Payment 10,000, Seller NET 1,000, Refund 400 => NET adjustment 40); any negative Seller Payable after a prior payout must be recovered fully from future NET before another payout. The Staging-only tests are not a substitute for a main-schema refund RPC, journal, idempotency, cumulative partial-refund, and seller-level runtime tests.
3. Run role-isolated live-shaped JWT/RLS/RPC tests for customer, seller, inactive account, admin, wrong-role, cross-user IDs, role revocation/token refresh, and two-admin separation.
4. Complete real Auth signup, login, logout, password recovery, session refresh, and email-delivery tests.
5. Complete desktop/mobile browser smoke tests, direct-route refresh, seller evidence upload/admin review, product listing, order lifecycle, and private download checks.
6. Select and implement a payment/refund provider only after accounting is aligned; verify signed webhooks, idempotency, settlement, and refunds. Disclose any cost and obtain owner approval before paid services.
7. Complete independent security/accounting review before production release.
8. Configure public Supabase URL and anon/publishable key in frontend deployment configuration; never expose a service-role key.
9. Render hosting was selected, but no TakiyaHub Render service has been created/deployed and no user-facing URL is verified. Deployment still requires the Render account connection and safe public frontend configuration.

## Supabase Advisor snapshot

- Security checks completed. The 14 authenticated-callable SECURITY DEFINER RPC warnings correspond to the reviewed application RPC surface; static review found no anon EXECUTE access and fixed/empty search paths. These warnings are not proof that runtime authorization is safe.
- Performance checks reported 17 unindexed foreign keys and 8 unused indexes at this early, empty-data stage. Treat these as optimization review items, not production test results.
- Health checks completed with no issues reported.

## Actions already completed

- Live migrations 011 and 012 were applied and verified previously.
- Forward-only migration 013 was added to PR #4 and included in the disposable full-schema CI sequence.
- Full-schema PostgreSQL CI and all five companion CI jobs passed on the latest push head.
- Static SECURITY DEFINER inventory and global release-gate assertions are documented in `docs/PRIMARY_MARKETPLACE_SECURITY_DEFINER_REVIEW_2026-12-21.md`.

**Release decision: NOT RELEASED.** Keep PR #4 Draft/Open. Do not apply migration 013 to the live project, enable payments, or report 100% completion until the fee basis, main-schema refund lifecycle, runtime/browser tests, deployment, and independent review are closed.
