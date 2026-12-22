-- Keep private worker lease credentials out of authenticated account-history reads.
-- The application selects only the explicitly granted audit/history columns.
begin;

revoke select on table public.account_lifecycle_requests from public, anon, authenticated;
grant select (
  id, user_id, request_type, status, reason, admin_note, target_active,
  scheduled_for, requested_at, reviewed_by, reviewed_at, completed_at
) on table public.account_lifecycle_requests to authenticated;

-- Admin review reads the complete request row internally. Run this narrowly
-- scoped, authorization-checked operation as its owner so the client does not
-- need broad table SELECT (which would expose worker lease credentials).
create or replace function public.admin_review_account_lifecycle_request(
  p_request_id uuid,p_decision text,p_reason text
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare v_request public.account_lifecycle_requests%rowtype;
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'Admin permission required';
  end if;
  if p_decision is null or p_decision not in ('approve','reject') then
    raise exception 'Unsupported account request decision';
  end if;
  if length(trim(coalesce(p_reason,'')))<5 or length(trim(p_reason))>500 then
    raise exception 'An Admin decision reason between 5 and 500 characters is required';
  end if;

  select * into v_request from public.account_lifecycle_requests
   where id=p_request_id and request_type in ('reactivation','deletion')
     and status='requested' for update;
  if not found then raise exception 'Pending account lifecycle request not found'; end if;

  if p_decision='reject' then
    update public.account_lifecycle_requests
       set status='rejected',admin_note=trim(p_reason),reviewed_by=auth.uid(),reviewed_at=now()
     where id=p_request_id;
    return;
  end if;

  if v_request.request_type='reactivation' then
    if exists(select 1 from public.account_lifecycle_requests
      where user_id=v_request.user_id and request_type='deletion'
        and status in ('approved','processing','completed')) then
      raise exception 'A pending or completed permanent deletion cannot be reactivated';
    end if;
    update public.account_lifecycle_requests
       set status='approved',admin_note=trim(p_reason),reviewed_by=auth.uid(),reviewed_at=now()
     where id=p_request_id;
  else
    update public.account_lifecycle_requests
       set status='approved',admin_note=trim(p_reason),reviewed_by=auth.uid(),
           reviewed_at=now(),scheduled_for=now()+interval '30 days'
     where id=p_request_id;
  end if;
end $$;
revoke all on function public.admin_review_account_lifecycle_request(uuid,text,text) from public,anon;
grant execute on function public.admin_review_account_lifecycle_request(uuid,text,text) to authenticated;

commit;
