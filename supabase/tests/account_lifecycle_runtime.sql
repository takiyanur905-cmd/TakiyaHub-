\set ON_ERROR_STOP on
begin;

insert into auth.users(id,raw_user_meta_data) values
 ('81000000-0000-0000-0000-000000000001','{"display_name":"Lifecycle Customer"}'),
 ('82000000-0000-0000-0000-000000000001','{"display_name":"Lifecycle Admin"}')
on conflict(id) do nothing;
select set_config('request.jwt.claim.role','service_role',true);
update public.profiles set role='admin',is_active=true
 where id='82000000-0000-0000-0000-000000000001';
-- Keep this synthetic account as the only active Admin for the last-Admin guard test.
update public.profiles set is_active=false,updated_at=now()
 where role='admin' and id<>'82000000-0000-0000-0000-000000000001' and is_active=true;

-- Owner deactivation is allowed; direct owner reactivation is rejected.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000001',true);
select public.deactivate_own_account('User requested temporary account closure');
do $$ begin
  if (select is_active from public.profiles where id=auth.uid()) is distinct from false then
    raise exception 'Self-deactivation did not update the profile';
  end if;
  begin
    update public.profiles set is_active=true where id=auth.uid();
    raise exception 'Owner unexpectedly reactivated their own account';
  exception when others then
    if sqlerrm='Owner unexpectedly reactivated their own account' then raise; end if;
  end;
end $$;
select public.request_account_reactivation('Please restore my account access');

-- A customer cannot perform Admin actions.
do $$ begin
  begin
    perform public.admin_set_account_status('81000000-0000-0000-0000-000000000001',true,'Unauthorized action');
    raise exception 'Non-admin unexpectedly changed account status';
  exception when others then
    if sqlerrm='Non-admin unexpectedly changed account status' then raise; end if;
  end;
end $$;
reset role;

-- Admin approves reactivation and can suspend/reactivate with an audit record.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','82000000-0000-0000-0000-000000000001',true);
select public.admin_review_account_lifecycle_request(
 (select id from public.account_lifecycle_requests where user_id='81000000-0000-0000-0000-000000000001' and request_type='reactivation' and status='requested'),
 'approve','Identity and ownership verified'
);
select public.admin_set_account_status('81000000-0000-0000-0000-000000000001',false,'Temporary Admin suspension');
select public.admin_set_account_status('81000000-0000-0000-0000-000000000001',true,'Suspension review completed');
do $$ begin
  begin
    perform public.admin_set_account_status('82000000-0000-0000-0000-000000000001',false,'Try to disable final Admin');
    raise exception 'Last active Admin was unexpectedly deactivated';
  exception when others then
    if sqlerrm='Last active Admin was unexpectedly deactivated' then raise; end if;
    if sqlerrm not like '%last active Admin%' then raise; end if;
  end;
end $$;
do $$ begin
  if (select is_active from public.profiles where id='81000000-0000-0000-0000-000000000001') is distinct from true then
    raise exception 'Admin reactivation failed';
  end if;
  if (select count(*) from public.account_lifecycle_requests where user_id='81000000-0000-0000-0000-000000000001' and request_type='admin_status_change' and status='completed')<>2 then
    raise exception 'Admin status changes were not audited';
  end if;
end $$;
reset role;

-- Deletion approval must impose a 30-day cooling-off period; owner can cancel it.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000001',true);
select public.request_account_deletion('I want my account permanently deleted');
reset role;
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','82000000-0000-0000-0000-000000000001',true);
select public.admin_review_account_lifecycle_request(
 (select id from public.account_lifecycle_requests where user_id='81000000-0000-0000-0000-000000000001' and request_type='deletion' and status='requested'),
 'approve','Deletion request verified; cooling-off begins'
);
do $$ begin
  if not exists(select 1 from public.account_lifecycle_requests
    where user_id='81000000-0000-0000-0000-000000000001' and request_type='deletion'
      and status='approved' and scheduled_for>=now()+interval '29 days') then
    raise exception 'Deletion approval did not enforce the 30-day cooling-off period';
  end if;
end $$;
reset role;
set local role service_role;
select set_config('request.jwt.claim.role','service_role',true);
do $$ begin
  begin
    perform public.prepare_account_deletion(
      (select id from public.account_lifecycle_requests where user_id='81000000-0000-0000-0000-000000000001' and request_type='deletion' and status='approved')
    );
    raise exception 'Deletion worker bypassed the 30-day cooling-off period';
  exception when others then
    if sqlerrm='Deletion worker bypassed the 30-day cooling-off period' then raise; end if;
    if sqlerrm not like '%cooling-off period%' then raise; end if;
  end;
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000001',true);
select public.cancel_account_deletion(
 (select id from public.account_lifecycle_requests where user_id='81000000-0000-0000-0000-000000000001' and request_type='deletion' and status='approved')
);
do $$ begin
  if not exists(select 1 from public.account_lifecycle_requests
    where user_id='81000000-0000-0000-0000-000000000001' and request_type='deletion' and status='cancelled') then
    raise exception 'Owner could not cancel pending deletion';
  end if;
end $$;
reset role;
select set_config('request.jwt.claim.role','service_role',true);
insert into public.account_lifecycle_requests(user_id,request_type,status,reason,completed_at)
values('81000000-0000-0000-0000-000000000001','deletion','completed','Completed deletion fixture',now());
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','82000000-0000-0000-0000-000000000001',true);
do $$ begin
  begin
    perform public.admin_set_account_status('81000000-0000-0000-0000-000000000001',true,'Attempt to restore deleted account');
    raise exception 'Completed deletion was unexpectedly reactivated';
  exception when others then
    if sqlerrm='Completed deletion was unexpectedly reactivated' then raise; end if;
    if sqlerrm not like '%permanent deletion%' then raise; end if;
  end;
end $$;

rollback;
select 'Account lifecycle runtime tests passed' as result;
