# Staging Partial-Refund Commission Reversal — Regression and Safe-Fix Design (2026-12-21)

## Scope and safety

This is a design note based on read-only inspection of Staging project `gfayftyjrbpxnajxtcve` and a disposable PostgreSQL regression test committed to the repository. No live database objects, rows, grants, payment states, or provider transfers were changed.

## Confirmed defect

The live `public.admin_complete_refund` function calculates a cumulative target reversal:

```sql
target = least(
  original_commission,
  floor(original_commission * (completed_refunds_before + current_refund) / captured_payment)
)
```

But it inserts that entire cumulative target as the current refund's adjustment. It does not subtract commission adjustments already posted for the same commission.

Example (commission = 1,000; captured payment = 10,000):
- First 20% refund: cumulative target 200; adjustment 200 — correct.
- Next 20% refund: cumulative target 400; function inserts 400 again — cumulative adjustments become 600 instead of 400.
- Later refunds can overstate the reversal further, up to multiple times the commission.

The live schema has a unique key on `(commission_id, refund_id)`, positive-only adjustment amounts, and unique journal idempotency keys. Those constraints prevent duplicate rows for one refund, but do not prevent the cumulative-overstatement defect across different refunds.

## Correct calculation

Under the current proportional-refund model, calculate a target cumulative reversal and post only the remaining delta:

```sql
select coalesce(sum(amount_paisa), 0)
  into v_prior_adjustments
  from public.commission_adjustments
 where commission_id = v_comm.id;

v_target_reverse := least(
  v_comm.amount_paisa,
  floor(
    v_comm.amount_paisa::numeric
      * (v_refundable + v_ref.amount_paisa)
      / greatest(v_payment.amount_paisa, 1)
  )::bigint
);

v_reverse_delta := greatest(v_target_reverse - v_prior_adjustments, 0);

if v_reverse_delta > 0 then
  -- Insert this refund's delta only, not the cumulative target.
  insert into public.commission_adjustments(
    commission_id, refund_id, amount_paisa, reason
  ) values (
    v_comm.id, v_ref.id, v_reverse_delta, trim(p_reason)
  );
  -- Journal debit/credit lines must use v_reverse_delta too.
end if;
```

The function must use the same delta consistently for both the adjustment row and the journal. Do not write a zero-value adjustment because the current table check requires `amount_paisa > 0`.

## Concurrency and idempotency requirements before applying a fix

- Keep the existing row locks on refund, payment and order. Confirm all paths that can complete refunds serialize on the same payment row before reading prior adjustments.
- Keep one unique journal idempotency key per refund commission reversal.
- If an adjustment already exists for this refund, the function must not create a second journal or alter immutable journal history.
- A refund completion retry must return a safe idempotent result or fail before making any new financial entry; it must not post a second delta.
- Verify the deferred journal balance guard still passes for every successful completion.

## Disposable regression added

`supabase/tests/refund_commission_delta_math.sql` tests:
- 20% + next 20% refunds (200 + 200, not 200 + 400);
- a final refund reaching the full commission cap;
- cumulative rounding across two refunds;
- no additional reversal after the commission is fully reversed;
- cap behavior when the refund ratio is above 100%;
- an explicit reproduction of the historical overstatement.

The test is included in `.github/workflows/quality.yml` under the full-schema PostgreSQL release-gate job. It is a pure arithmetic regression test, not yet an end-to-end execution test of the live Staging function.

## Accounting decisions still unresolved

This delta correction fixes overstatement of the commission adjustment only. It does not establish the seller-liability accounting policy. The inspected Staging function currently debits `seller_commission_reversal` and credits `refunds_payable`; the live ledger account catalog does not include seller-specific payable accounts, and the payment-approval function does not recognize seller earnings into a seller-payable ledger. Therefore, do not treat this journal as a complete seller-balance correction or enable seller payout from it.

The owner must decide how to handle:
1. commission reversal on full and partial refunds;
2. refunds after seller earnings have already been paid (clawback vs negative seller balance vs platform loss);
3. provider refund confirmation and proof validation;
4. distinct finance-admin actors for refund approval and provider completion.

Until those decisions and end-to-end tests are complete, keep live refund/payout activation disabled.

## Next release-gate work

1. Build a Staging-shaped disposable database test that executes the actual corrected function, including sequential partial refunds, duplicate completion, concurrency and journal balance.
2. Add a distinct-actor guard to refund completion in a Staging-only draft and test approval/completion attribution.
3. Reconcile seller payable recognition, commission reversal and payout settlement into one balanced accounting lifecycle.
4. Only after review and explicit authorization, plan a forward-only live migration with backup and rollback controls. No current live changes are authorized by this note.
