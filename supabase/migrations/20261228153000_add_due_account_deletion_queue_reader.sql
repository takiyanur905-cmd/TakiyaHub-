-- Bounded, service-role-only reader for the future scheduled account-deletion worker.
-- This does not schedule or execute deletion by itself.
begin;

create or replace function public.list_due_account_deletion_requests(
  p_limit integer default 10
) returns setof uuid
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Trusted backend required';
  end if;
  if p_limit is null or p_limit < 1 or p_limit > 25 then
    raise exception 'Batch limit must be between 1 and 25';
  end if;

  return query
    select r.id
      from public.account_lifecycle_requests r
      left join public.account_deletion_worker_claims c
        on c.request_id=r.id
     where r.request_type='deletion'
       and r.status in ('approved','processing')
       and r.scheduled_for is not null
       and r.scheduled_for<=now()
       and (c.request_id is null or c.claimed_until<=now())
     order by r.scheduled_for,r.requested_at,r.id
     limit p_limit;
end
$$;

revoke all on function public.list_due_account_deletion_requests(integer)
  from public,anon,authenticated;
grant execute on function public.list_due_account_deletion_requests(integer)
  to service_role;

commit;
