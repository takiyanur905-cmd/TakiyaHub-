\set ON_ERROR_STOP on
-- Run only against a disposable full-schema PostgreSQL database after applying
-- the draft guard. Never run against Live.
begin;

do $test$
declare
  v_request_id uuid;
  v_blocked boolean := false;
begin
  insert into public.seller_payout_requests(seller_id, amount_minor, currency, status)
  select id, 1, 'BDT', 'requested'
    from public.profiles
   where role='seller' and is_active=true
   limit 1
  returning id into v_request_id;

  if v_request_id is null then
    raise exception 'Test fixture missing: expected an active seller profile';
  end if;

  begin
    update public.seller_payout_requests
       set status='paid'
     where id=v_request_id;
  exception when sqlstate '55000' then
    if sqlerrm <> 'Payout settlement is disabled until the release gate is approved' then
      raise;
    end if;
    v_blocked := true;
  end;

  if not v_blocked then
    raise exception 'Fail-closed payout settlement guard did not block paid transition';
  end if;
end
$test$;

rollback;
select 'Payout settlement fail-closed transition regression passed' as result;
