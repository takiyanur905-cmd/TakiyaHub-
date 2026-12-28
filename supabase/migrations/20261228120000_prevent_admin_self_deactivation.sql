-- Prevent an Admin from disabling their own account, even when another
-- active Admin exists. A separate Admin must perform account suspension.
create or replace function public.admin_set_account_status(
  p_user_id uuid,
  p_active boolean,
  p_reason text
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_target_role public.account_role;
  v_target_active boolean;
  v_admin_count bigint;
begin
  if not public.is_admin() then
    raise exception 'Admin permission required';
  end if;
  if p_user_id is null or p_active is null then
    raise exception 'User and target status are required';
  end if;
  if length(trim(coalesce(p_reason,''))) < 5 or length(trim(p_reason)) > 500 then
    raise exception 'An Admin reason between 5 and 500 characters is required';
  end if;
  if p_user_id = auth.uid() and p_active = false then
    raise exception 'An Admin cannot deactivate their own account; another Admin must perform this action';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('takiya-admin-account-status',0)
  );
  select role,is_active into v_target_role,v_target_active
    from public.profiles where id=p_user_id for update;
  if not found then
    raise exception 'Target account not found';
  end if;
  if p_active=true and exists(
    select 1 from public.account_lifecycle_requests
     where user_id=p_user_id and request_type='deletion'
       and status in ('approved','processing','completed')
  ) then
    raise exception 'A pending or completed permanent deletion cannot be reactivated';
  end if;

  if v_target_role='admin' and v_target_active=true and p_active=false then
    select count(*) into v_admin_count
      from public.profiles where role='admin' and is_active=true;
    if v_admin_count<=1 then
      raise exception 'The last active Admin account cannot be deactivated';
    end if;
  end if;

  insert into public.account_lifecycle_requests(
    user_id,request_type,status,reason,target_active,reviewed_by,reviewed_at
  ) values (
    p_user_id,'admin_status_change','requested',trim(p_reason),p_active,auth.uid(),now()
  );
end;
$$;

revoke all on function public.admin_set_account_status(uuid,boolean,text) from public,anon,service_role;
grant execute on function public.admin_set_account_status(uuid,boolean,text) to authenticated;
