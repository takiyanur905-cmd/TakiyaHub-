# TakiyaHub release status — 2026-12-21

## Current state
- Repository: `takiyanur905-cmd/TakiyaHub-`
- Release PR: #4, base `main`, head `fix/seller-payable-net-earnings`.
- PR remains Draft/Open and is not merged or deployed.
- Canonical Supabase project: TakiyaHub (`botosranvfrifjfudbtc`). Staging (`gfayftyjrbpxnajxtcve`) is a separate legacy schema generation.
- Migration 013 and the initial 0% commission policy are branch-only. Do not apply them to Live without the owner's separate approval.
- No live payment, refund, payout, seller transfer, user signup, or email was initiated during this accounting correction.

## Owner-approved accounting contract
- Initial Marketplace commission: **0%**. Owner approved branch design and disposable tests on 2026-12-21 and explicitly required notice before any Live application.
- Under the current order contract (BDT captured amount equals order line subtotal; no separate shipping, tax, discount, or fee components), total Seller NET equals captured gross.
- Marketplace commission income = 0; retained clearing residual = 0.
- Multi-seller allocation is proportional to each seller's gross sales; deterministic Largest Remainder distributes any leftover paisa.
- Seller NET is seller payable, never Marketplace income.
- Partial refunds reduce Seller NET proportionally using cumulative refund targets and incremental deltas. Any negative seller payable caused by a prior payout is offset by future Seller NET before another payout request.
- Do not silently change the 0% rate or accounting basis. Any new rate/formula requires fresh owner approval.

## Latest CI state
- Latest branch head: `28c4e64a5e135f8e93df3d6707b21ee792b835c6`.
- Latest workflow run for that head: PR run `50725758705` (#818), queued at the time this document was updated. Push run `50725753190` (#817) was also queued.
- Previous run `50725588269` (#815) proved payout maker-checker, isolated Seller NET payable lifecycle, migration inventory, and static checks passed. The full-schema job failed in the payment-earning SQL test because two RAISE messages still contained unescaped `0%`; those messages have now been corrected in commit `28c4e64`.
- Do not treat queued runs as passing. Recheck the latest head's complete six-job workflow before marking the database release gate green.

## Completed branch-only work
- Migration 013 prepares seller payable recognition for the approved 0% initial rate.
- Full-schema tests cover multi-seller allocation, zero Marketplace income/residual, payment idempotency, rejection of invalid amount/currency/nonzero fee, browser-role denial, and payout consumption of accrued Seller NET.
- Staging-specific draft tests cover refund delta/maker-checker, cumulative partial-refund logic, concurrent refund completion, and payout settlement races. Staging is not canonical and those tests do not create a Main-schema refund implementation.
- Static security inventory documents 19 public SECURITY DEFINER functions in the canonical schema: 14 authenticated-callable, one service-role-only trusted payment RPC, three trigger-only functions, and one internal ledger helper. Static checks are not a substitute for adversarial JWT runtime tests or independent review.

## Remaining release blockers
1. **Main-schema refund lifecycle:** canonical schema still needs refund records/RPC, cumulative partial-refund delta posting, balanced journals, idempotency, concurrent completion protection, and integration with seller debt/future NET. Staging draft tests do not close this.
2. **Real Auth/JWT/RLS tests:** customer, seller, inactive account, admin, wrong-role, cross-user identifiers, role revocation/token refresh, and two-admin separation need real role-isolated sessions.
3. **Auth lifecycle:** real signup, login, logout, password recovery, session refresh, and email delivery are unverified.
4. **Browser acceptance:** desktop/mobile routes, direct-route refresh, seller application/evidence upload and admin review, product moderation, order lifecycle, and private digital download require real browser/API testing.
5. **Storage security:** verify actual private object ownership, signed URL expiry, MIME allowlist, size limits, and download behavior end-to-end.
6. **Payment/refund provider:** no provider is configured. Signed webhook verification, amount/currency validation, idempotency, settlement and refund integration must be implemented and tested only after disclosure of any cost and owner approval.
7. **Independent security/accounting review:** required before production release.
8. **Frontend deployment:** public Supabase URL and anon/publishable key must be configured safely; never expose service-role credentials. No verified TakiyaHub Render production service or public user URL is currently established.
9. **Live migration decision:** migration 013 is not live-applied. Present exact migration, backup/rollback plan and impact before asking for separate explicit Live approval.

## Release decision
**NOT RELEASED — not 100% complete.** Keep PR #4 Draft/Open. No production payment/refund/payout or digital delivery may be enabled until all blockers are closed and the owner separately approves Live rollout.
