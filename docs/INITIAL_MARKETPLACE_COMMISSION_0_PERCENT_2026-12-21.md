# Initial Marketplace Commission Policy — 0% (Owner Approved 2026-12-21)

## Decision and scope

The owner approved an initial Marketplace commission rate of **0%**. This is a policy/design approval for preparation and disposable testing only. It is **not** authorization to apply a migration to the live Supabase project, activate a payment provider, or release production checkout.

The rate is effective only after a separately approved live release. Any later rate change requires a new explicit owner approval and a versioned effective date; do not silently rewrite historic orders.

## Calculation contract

All amounts are integer BDT minor units (paisa).

- Marketplace commission = round-down-safe exact integer calculation of gross eligible item subtotal × 0% = **0 paisa**.
- Seller NET before any separately approved adjustments = gross eligible item value − Marketplace commission − other explicitly authorized, itemized deductions.
- Under the current order contract, order total equals item subtotal and no shipping/tax/other deduction fields are included. Therefore, for the current supported flow at 0%, total Seller NET equals captured order amount.
- Seller NET is a liability owed to sellers, never Marketplace income.
- Marketplace commission income account must receive 0.
- Unclassified retained-liability residual must also be 0 for this current no-other-deductions flow. Do not book the difference as revenue.
- For multi-seller orders, allocate Seller NET by each seller's gross line value. Use deterministic Largest Remainder allocation for any fractional minor units, seller UUID ascending as tie-break. At a 0% rate with no other deductions, each seller's allocated NET equals that seller's exact gross line total.
- A partial refund reduces the affected seller's payable proportionally to the refunded eligible gross value. Previously paid amounts that become negative remain a seller debt and offset future NET before a new payout. Refund posting remains blocked until the main-schema refund lifecycle and its journal tests are implemented.
- Payout remains maker-checker controlled; the payout settlement RPC records an externally completed transfer and does not send money.

## Existing schema compatibility warning

The current payment RPC parameter and `orders.commission_minor` column are historically named `p_commission_minor` / `commission_minor`, but migration 013 uses that value as the **total Seller NET payable**, not the Marketplace commission. Do not rename or reinterpret this field in live without a reviewed forward migration. For the 0% test path, the value passed to the current RPC is the full captured amount, so seller payable is gross and Marketplace commission is zero.

The current migration 013 books any captured amount less Seller NET to liability account `2200`, not income. With 0% and no other deductions, that residual must be zero.

## Prepared disposable PostgreSQL test

Updated `supabase/tests/full_schema_payment_earning_runtime.sql` to exercise the 0% path:

- Two sellers have gross line values 10,001 and 10,000 paisa; customer capture is 20,001 paisa.
- Trusted payment posting receives Seller NET total 20,001 paisa.
- Seller Payable credits must be exactly 10,001 and 10,000 paisa.
- Marketplace income account `4000` must remain 0.
- Retained-liability account `2200` must remain 0.
- Debits and credits must reconcile exactly to 20,001 paisa.
- The order snapshot must retain Seller NET total 20,001.
- Exact payment retry must return the original payment ID and not duplicate the journal.
- Mismatched retry, duplicate provider reference, wrong currency, wrong captured amount, excessive Seller NET, and browser-role execution must fail closed.
- Integrated 5,000-paisa seller payout must leave Seller A with 5,001 paisa payable; a 5,501-paisa payout request must be rejected.
- Two distinct finance admins remain required for approval and settlement.

## Additional release test cases (must pass before Live)

1. Single seller: gross 1 paisa, capture 1, Seller NET 1, commission 0, retained 0.
2. Single seller: gross 10,000 paisa, capture 10,000, Seller NET 10,000, commission 0.
3. Two sellers: 10,001 + 10,000 paisa, allocation exactly 10,001 + 10,000.
4. Three sellers with several line items each: sum of seller NET allocations equals captured total; each seller total equals its own gross total at 0%.
5. Duplicate callback/retry: exactly one payment record and one balanced journal.
6. Wrong amount/currency/provider reference: reject atomically; order remains unpaid and no journal remains.
7. Unauthenticated/customer/seller/admin browser role: cannot call trusted payment posting RPC.
8. Refund cases: full and partial refund, multiple partial refunds, replay, concurrent callbacks, and refund after seller payout. These are currently release blockers until main-schema refund RPC/journal lifecycle exists and is tested.
9. Payout cases: no payout above accrued Seller Payable; negative payable offsets future earnings; approval and settlement by different active admins; duplicate settlement blocked.
10. Reconciliation: seller payable liability = earned Seller NET − completed payouts − refund/debt offsets, seller by seller; Marketplace commission income = 0 for all orders under this approved 0% version.

## Safety boundary / release status

- No live Supabase schema or data was changed by this preparation.
- Do not apply migration 013 or any new migration to Live without presenting the exact migration, backup/rollback plan, test evidence, and obtaining separate explicit deployment approval.
- Keep real payment, refund, and payout-provider activation disabled until provider verification and the remaining release gates pass.
- CI passing on disposable PostgreSQL does not prove Live Auth/RLS or browser acceptance.
