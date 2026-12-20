# Seller payout UI contract gap review — 2026-12-20

## Scope

Read-only source review of `index.html`, `app.js`, main migrations 008–009, and the maker-checker draft. No frontend code, database, or payment configuration was changed in this review.

## Current seller UI

The account page currently:
- displays the accrued seller ledger amount from `get_seller_payable_summary()`;
- allows a seller to request a payout and cancel a request while it is still `requested`;
- lists up to 10 payout requests with amount, status, creation time, and `admin_note`.

It does not currently show separate totals for requested/pending review, approved, paid, or rejected amounts. It does not show transfer reference, paid timestamp, reviewer/payer identities, or a full event timeline. The current summary is accrued ledger liability, not a net-available balance after subtracting open payout requests; the request RPC performs that reservation check server-side.

## Current admin UI

The admin page currently:
- lists requests in `requested` and `approved` states;
- shows seller UUID, amount, status, and seller note;
- offers approve/reject for requested requests;
- offers mark-paid for approved requests, with a transfer-reference input.

The UI does not show the original approver identity or a payout event timeline. The mark-paid action is currently available in the interface to any admin session; migration 009 does not enforce a different approver and payer. The maker-checker draft would enforce that server-side, but it is not an active migration and must not be represented as already protecting the live workflow.

## Contract requirements before UI enhancement

After the canonical schema is approved and the maker-checker migration has passed isolated runtime tests, update the UI to:
1. Show clearly labelled accrued payable and net available for a new request as separate values; calculate net available from the server, not browser-only subtraction.
2. Show payout totals grouped by requested, approved, paid, rejected, and cancelled states.
3. Show each payout's created time, last status, rejection reason/admin note, transfer reference, and paid timestamp where available.
4. Show an immutable event timeline, with actor identities/roles only where the database policy permits disclosure.
5. Show Finance A's approval as read-only to Finance B; explain that a different finance administrator must confirm the external transfer.
6. Never mark a payout paid from the browser unless the backend has verified the distinct actor, a real external transfer reference, and balanced journal posting.
7. Keep the UI explicit that the “mark paid” action records a transfer already completed elsewhere; it does not send money.

## Release blockers

- Main migrations 001–009 are not applied to Primary or Staging; neither live database matches the frontend contract.
- Maker-checker migration 010 remains a draft only.
- No external payment provider or transfer automation is configured.
- No authenticated browser test has verified the seller and two-admin lifecycle.
- A UI-only separation is not a security control. The database RPC and constraints must enforce the rule.

## Safe next step

Once the schema contract is selected and tested in a disposable database, revise the seller/admin payout UI against the exact approved RPC and table contract, then run authenticated browser tests with separate seller, Finance A, and Finance B sessions. Until then, preserve the current no-activation state.
