# TakiyaHub release status — 2026-12-21

## Current release state

- Repository: `takiyanur905-cmd/TakiyaHub-`
- Release PR: #4, base `main`, head `fix/seller-payable-net-earnings`.
- PR remains Draft/Open; it is not merged or deployed.
- Canonical Supabase project: TakiyaHub (`botosranvfrifjfudbtc`). Staging (`gfayftyjrbpxnajxtcve`) is a separate schema generation and is not a source for Main migrations.
- No Live migration, RLS/grant, user creation, payment, refund, payout, provider connection, email, or paid service was initiated during this batch.

## Owner-approved accounting contract

- Initial Marketplace commission: **0%**.
- Under the current order contract (BDT captured amount equals item subtotal, with no separate tax/shipping/discount/fee fields), total Seller NET equals captured gross.
- Marketplace commission income = 0; retained residual = 0.
- Multi-seller Seller NET is allocated proportionally by seller gross line value; leftover paisa uses deterministic Largest Remainder with seller UUID tie-break.
- Seller NET is seller payable, never Marketplace revenue.
- Partial refunds reverse Seller NET proportionally using cumulative targets and incremental deltas. Multi-seller cumulative refund targets also use Largest Remainder so per-seller reversals sum exactly to refund gross.
- Seller debt created after a prior payout is offset by future Seller NET before another payout can be requested.
- Any change to commission rate/formula requires fresh owner approval.

## Branch-only implementation added in this batch

1. Fixed the stale zero-commission payment test assertion. CI runs #829 and #830 subsequently passed all six jobs on commit `8efccfcb`; this was before the new refund lifecycle and its tests were added.
2. Added Main-schema refund draft `supabase/ops/drafts/main_schema_refund_lifecycle_2026-12-21.sql`:
   - customer-owned refund request and reservation;
   - admin approval and different-admin completion;
   - payment-row locking and cumulative refund cap;
   - per-seller Largest Remainder cumulative targets and incremental Seller NET adjustments;
   - balanced refund journals, provider-reference uniqueness and audit events;
   - seller debt recovery through future Seller NET;
   - full refund changes order/payment state; completed-order eligibility and entitlement decisions remain blocked/open.
3. Added disposable Main-schema refund runtime tests for multi-seller partial/full refunds, payout debt, future NET offset, maker-checker, idempotency, journal balance, cross-customer RLS and state transitions.
4. Added a separate concurrent Main-schema refund completion fixture and race script. It verifies two concurrent, non-overlapping refund completions serialize against the same payment.
5. Added branch-only product Storage MIME allowlist draft and PostgreSQL metadata/bucket tests. The product bucket remains private and 50 MiB; the branch draft restricts MIME types and rejects generic binary/HTML metadata.
6. Added Main-schema adversarial JWT/RLS/RPC tests for customer ownership, profile role escalation, seller scoping, inactive seller rejection, admin-only RPCs and private payment visibility.
7. Updated the live schema inventory and SECURITY DEFINER review with fresh read-only catalog/Advisor findings.

All refund and Storage SQL drafts are under `supabase/ops/drafts/`, not `supabase/migrations/`. They are not applied to either Supabase project.

## Fresh live inventory — read-only

- 14 public Marketplace tables exist; all 14 have RLS enabled; zero public tables without RLS.
- Live migration history includes Marketplace migrations 001–012. Migration 013 is not applied.
- Auth users: 0; orders: 0; payment records: 0; ledger transactions: 0; ledger entries: 0; payout requests: 0.
- Both Marketplace Storage buckets are private. Seller evidence allows PDF/JPEG/PNG with a 10 MiB limit. Product files have a 50 MiB limit but the live `allowed_mime_types` value is NULL. Both buckets currently contain zero objects.
- Supabase Security Advisor reports 14 authenticated-callable SECURITY DEFINER functions; source/ACL review found no anon EXECUTE grant on the reviewed Marketplace RPCs. Do not revoke authenticated grants wholesale.
- Performance Advisor reports 17 foreign keys without covering indexes; review query patterns before adding indexes.
- The frontend repository config contains the public Supabase URL and publishable key, not a service-role key. No verified public TakiyaHub deployment URL/Render service has been established.
- No payment/refund provider is connected. Payout settlement records an externally completed transfer; it does not send money. Frontend payout settlement and digital file transfer remain fail-closed.

## CI status

- CI run **#881 completed successfully with all six jobs green** on code commit `e9bf8c0b`.
- Its Full-schema PostgreSQL job passed the complete sequence: canonical migrations 001–013 in disposable PostgreSQL, full database release assertions, seller-evidence RLS, payout lifecycle/RLS, verified payment earning, adversarial Main-schema RLS/RPC, Main-schema refund lifecycle and seller-debt recovery, fractional concurrent refund completion, product Storage MIME allowlist, cumulative partial-refund regression, and concurrent payout settlement.
- The fractional concurrent refund test used 3333/6667-paisa requests and confirmed exact 5000-paisa reversal for each seller, detecting per-seller rounding drift.
- All six jobs on #881 passed: static checks, migration release gate, Seller NET test, payout maker-checker test, Staging payout/refund test, and full-schema PostgreSQL release gate.
- The current branch head contains the payment-state revalidation plus release-status documentation updates. The six-job run #881 validates the preceding code; run #886 validates the final refund guard. Do not treat queued/in-progress jobs as passed until they finish.

## Remaining release blockers

1. Complete all six CI jobs on the latest head, including Main refund lifecycle, concurrent refund completion, and product Storage MIME tests.
2. Run real Auth/JWT tests with actual customer, seller, inactive seller, admin A/B sessions. The live Auth user count is zero, so these cannot be certified against Live now.
3. Run real Storage upload/download, cross-seller denial, MIME rejection, size limits, signed URL expiry and content-signature validation. Live product bucket MIME allowlist is currently NULL and no test objects exist.
4. Verify desktop/mobile browser routes, refresh, signup/login/logout/password recovery, seller onboarding, product moderation and order journeys. No verified deployed frontend URL or browser test environment is established.
5. Select and configure a payment/refund provider only after reviewing BDT methods, fees, contracts, signed webhook verification, refund APIs, payout capability and cost. No provider is connected.
6. Complete independent security/accounting review, including SECURITY DEFINER call graph, RLS, ledger classification and refund lifecycle.
7. Present exact migration, backup/rollback plan, expected impact and request separate approval before applying migration 013, refund SQL, Storage policy changes or any other Live changes.

## Release decision

**NOT RELEASED — not 100% complete.** Keep PR #4 Draft/Open. Do not accept live customer funds or enable refund, payout settlement or digital file transfer until all applicable gates pass and the owner separately approves Live rollout.
