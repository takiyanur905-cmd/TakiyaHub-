\set ON_ERROR_STOP on
-- Run only against a disposable full-schema PostgreSQL database after applying
-- the draft guard. Never run against Live.
begin;

do $test$
declare
  v_blocked boolean := false;
begin
  begin
    update public.seller_payout_requests
       set status='paid'
     where false;
    -- The no-row UPDATE proves nothing; exercise the trigger with a temporary
    -- row using the schema's existing seeded seller fixture instead.
    insert into public.seller_payout_requests(seller_id,amount_minor,status)
    select id,1,'paid'
      from public.profiles
     where role='seller' and is_active=true
     limit 1;
  exception when sqlstate '55000' then
    if sqlerrm <> 'Payout settlement is disabled until the release gate is approved' then
      raise;
    end if;
    v_blocked := true;
  end;
  if not v_blocked then
    raise exception 'Fail-closed payout settlement guard did not block paid insert';
  end if;
end
$test$;

rollback;
select 'Payout settlement fail-closed trigger regression passed' as result;
