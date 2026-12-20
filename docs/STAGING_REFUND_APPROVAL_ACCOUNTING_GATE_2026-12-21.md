# Refund approval accounting gate — 2026-12-21

## Live Staging evidence (read-only)

The live `admin_review_refund(uuid,text,text)` function currently:
- requires a finance administrator;
- accepts only `requested` refunds and `approved` / `rejected` decisions;
- prevents the requester from approving their own refund;
- updates the refund status and writes a `refund_reviews` row;
- does **not** post a journal entry when a refund is approved.

The live chart of accounts currently contains five active BDT accounts:
- `advertising_revenue` (revenue)
- `cash_clearing` (asset)
- `refunds_payable` (liability)
- `seller_commission_reversal` (expense)
- `sponsored_promotion_revenue` (revenue)

There is no dedicated customer-refund expense / sales-return / contra-revenue account.

The current draft `admin_complete_refund` debits `refunds_payable` and credits `cash_clearing` when provider completion is confirmed. The disposable runtime fixture seeds a refund-payable liability directly so it can test completion in isolation. That seed does not prove that live approval creates the liability.

## Required accounting lifecycle

A correct approval/completion lifecycle needs two separate balanced events:

1. **Refund approved (liability recognition):**
   - Debit an owner-approved refund expense / sales-return account.
   - Credit `refunds_payable`.
2. **Provider confirms refund paid:**
   - Debit `refunds_payable`.
   - Credit `cash_clearing`.

The first debit account is an accounting-policy decision. It should not be guessed from the existing advertising or sponsored-promotion revenue accounts. Depending on the Marketplace's accounting policy, the debit may be a contra-revenue / sales-returns account or an expense account. The current chart does not identify which treatment the owner intends.

## Release decision required

Before drafting an `admin_review_refund` override or applying any migration, the owner/accountant must confirm:
- whether customer refunds are classified as sales returns / contra-revenue or as an expense;
- the desired account name/code and account type;
- whether the ledger should recognize the liability at approval or only after a separate final authorization step.

Until confirmed:
- keep refunds disabled;
- do not treat the disposable fixture seed as live evidence;
- do not apply the draft to live Supabase;
- keep payout and digital delivery release flags disabled until their own release gates pass.

## Safety

This is a documentation-only release gate. No live Supabase DDL/DML, journal posting, refund, payment, or payout was performed.
