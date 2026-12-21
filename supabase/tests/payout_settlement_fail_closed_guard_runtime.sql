\set ON_ERROR_STOP on
-- Run only against a disposable full-schema PostgreSQL database after applying
-- the draft guard. Never run against Live.
begin;

do $test$
declare
  v_request_id uuid;
  v_seller_id uuid;
  v_insert_blocked boolean := false;
  v_update_blocked boolean := false;
begin
  select id into v_seller_id
    from public.profiles
   where role='seller' and is_active=true
   limit 1;

  if v_seller_id is null then
    raise exception 'Test fixture missing: expected an active seller profile';
  end if;

  begin
    insert into public.seller_payout_requests(seller_id, amount_minor, currency, status)
    values (v_seller_id, 1, 'BDT', 'paid');
  exception when sqlstate '55000' then
    if sqlerrm <> 'Payout settlement is disabled until the release gate is approved' then
      raise;
    end if;
    v_insert_blocked := true;
  end;

  if not v_insert_blocked then
    raise exception 'Fail-closed payout settlement guard did not block direct paid insert';
  end if;

  insert into public.seller_payout_requests(seller_id, amount_minor, currency, status)
  values (v_seller_id, 1, 'BDT', 'requested')
  returning id into v_request_id;

  begin
    update public.seller_payout_requests
       set status='paid'
     where id=v_request_id;
  exception when sqlstate '55000' then
    if sqlerrm <> 'Payout settlement is disabled until the release gate is approved' then
      raise;
    end if;
    v_update_blocked := true;
  end;

  if not v_update_blocked then
    raise exception 'Fail-closed payout settlement guard did not block paid transition';
  end if;
end
$test$;

rollback;
select 'Payout settlement fail-closed INSERT and UPDATE regressions passed' as result;
