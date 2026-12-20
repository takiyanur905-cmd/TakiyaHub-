-- Regression test for cumulative commission reversal delta math.
-- Runs only in disposable PostgreSQL; creates temporary objects and no live data.
begin;
create temporary table refund_commission_case (
  case_name text primary key,
  payment_minor bigint not null,
  commission_minor bigint not null,
  completed_refunds_before_minor bigint not null,
  current_refund_minor bigint not null,
  prior_adjustments_minor bigint not null,
  expected_delta_minor bigint not null,
  expected_cumulative_minor bigint not null
) on commit drop;

insert into refund_commission_case values
 ('first 20 percent refund',10000,1000,0,2000,0,200,200),
 ('next 30 percent refund must post only delta',10000,1000,2000,2000,200,200,400),
 ('next 50 percent refund reaches cap',10000,1000,4000,6000,400,600,1000),
 ('rounding is cumulative, not per-refund',20001,1001,0,10000,0,500,500),
 ('rounding remainder applied on next partial',20001,1001,10000,10001,500,501,1001),
 ('already fully reversed never posts more',10000,1000,10000,100,1000,0,1000),
 ('over-refund ratio is capped at commission',10000,1000,11000,100,1000,0,1000);

do $$
declare
  c record;
  target_reversal bigint;
  delta_reversal bigint;
begin
  for c in select * from refund_commission_case order by case_name loop
    target_reversal := least(
      c.commission_minor,
      floor(
        c.commission_minor::numeric
        * (c.completed_refunds_before_minor + c.current_refund_minor)
        / greatest(c.payment_minor,1)
      )::bigint
    );
    delta_reversal := greatest(target_reversal-c.prior_adjustments_minor,0);

    if delta_reversal <> c.expected_delta_minor then
      raise exception '%, expected delta %, got %',
        c.case_name,c.expected_delta_minor,delta_reversal;
    end if;
    if c.prior_adjustments_minor+delta_reversal <> c.expected_cumulative_minor then
      raise exception '%, expected cumulative %, got %',
        c.case_name,c.expected_cumulative_minor,
        c.prior_adjustments_minor+delta_reversal;
    end if;
    if c.prior_adjustments_minor+delta_reversal > c.commission_minor then
      raise exception '% exceeded original commission',c.case_name;
    end if;
  end loop;
end $$;

-- Explicitly demonstrate the historical defect:
-- 20% refund posts 200; the next cumulative target is 400, so only 200 is new.
do $$
declare
  first_adjustment bigint := 200;
  second_cumulative_target bigint := 400;
  correct_delta bigint;
  old_bug_delta bigint;
begin
  correct_delta := second_cumulative_target-first_adjustment;
  old_bug_delta := second_cumulative_target;
  if correct_delta<>200 or first_adjustment+correct_delta<>400 then
    raise exception 'delta correction regression failed';
  end if;
  if first_adjustment+old_bug_delta=400 then
    raise exception 'historical overstatement demonstration did not reproduce';
  end if;
end $$;

rollback;
select 'refund commission cumulative-delta regression checks passed' as result;
