-- Admin product moderation must use review_product_listing(), which validates
-- active seller status and verifies the private Storage object before publishing.
drop policy if exists products_seller_update on public.products;
create policy products_seller_update
on public.products
for update
to authenticated
using (
  seller_id = (select auth.uid())
  and status in ('draft'::public.listing_status,'rejected'::public.listing_status)
)
with check (
  seller_id = (select auth.uid())
  and status in (
    'draft'::public.listing_status,
    'pending_review'::public.listing_status,
    'rejected'::public.listing_status
  )
);

-- Lifecycle decisions must go through the audited state-machine RPCs.
-- Owner cancellation remains available through an ownership-checked RPC.
drop policy if exists account_lifecycle_admin_update on public.account_lifecycle_requests;
drop policy if exists account_lifecycle_owner_cancel on public.account_lifecycle_requests;

revoke update (admin_note, reviewed_at, reviewed_by, scheduled_for, status)
on public.account_lifecycle_requests from authenticated;

create or replace function public.admin_review_account_lifecycle_request(
  p_request_id uuid,
  p_decision text,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_request public.account_lifecycle_requests%rowtype;
begin
  if not public.is_admin() then
    raise exception 'Admin permission required';
  end if;
  if p_decision is null or p_decision not in ('approve','reject') then
    raise exception 'Unsupported account request decision';
  end if;
  if length(trim(coalesce(p_reason,''))) < 5 or length(trim(p_reason)) > 500 then
    raise exception 'An Admin decision reason between 5 and 500 characters is required';
  end if;

  select * into v_request
    from public.account_lifecycle_requests
   where id=p_request_id
     and request_type in ('reactivation','deletion')
     and status='requested'
   for update;
  if not found then
    raise exception 'Pending account lifecycle request not found';
  end if;

  if p_decision='reject' then
    update public.account_lifecycle_requests
       set status='rejected',
           admin_note=trim(p_reason),
           reviewed_by=auth.uid(),
           reviewed_at=now()
     where id=p_request_id;
    return;
  end if;

  if v_request.request_type='reactivation' then
    if exists (
      select 1
        from public.account_lifecycle_requests
       where user_id=v_request.user_id
         and request_type='deletion'
         and status in ('approved','processing','completed')
    ) then
      raise exception 'A pending or completed permanent deletion cannot be reactivated';
    end if;

    update public.account_lifecycle_requests
       set status='approved',
           admin_note=trim(p_reason),
           reviewed_by=auth.uid(),
           reviewed_at=now()
     where id=p_request_id;
  else
    update public.account_lifecycle_requests
       set status='approved',
           admin_note=trim(p_reason),
           reviewed_by=auth.uid(),
           reviewed_at=now(),
           scheduled_for=now()+interval '30 days'
     where id=p_request_id;
  end if;
end
$function$;

create or replace function public.cancel_account_deletion(p_request_id uuid)
returns boolean
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_count integer;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  update public.account_lifecycle_requests
     set status='cancelled'
   where id=p_request_id
     and user_id=auth.uid()
     and request_type='deletion'
     and status in ('requested','approved');

  get diagnostics v_count=row_count;
  return v_count=1;
end
$function$;
