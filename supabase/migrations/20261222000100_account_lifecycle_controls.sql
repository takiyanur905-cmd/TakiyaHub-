-- Account lifecycle controls: reactivation/deletion requests, Admin status controls,
-- Admin review, 30-day deletion cooling-off, and a service-role-only finalizer.
-- Apply only after the canonical migration history has been reconciled.
begin;

create table if not exists public.account_lifecycle_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  request_type text not null check (request_type in
    ('reactivation','deletion','self_deactivation','admin_status_change')),
  status text not null check (status in
    ('requested','approved','rejected','cancelled','processing','completed')),
  reason text not null check (length(trim(reason)) between 5 and 500),
  admin_note text check (admin_note is null or length(admin_note)<=500),
  target_active boolean,
  scheduled_for timestamptz,
  requested_at timestamptz not null default now(),
  reviewed_by uuid,
  reviewed_at timestamptz,
  completed_at timestamptz
);
create index if not exists account_lifecycle_user_history_idx
  on public.account_lifecycle_requests(user_id,requested_at desc);
create index if not exists account_lifecycle_queue_idx
  on public.account_lifecycle_requests(status,scheduled_for)
  where status in ('requested','approved','processing');
create unique index if not exists account_lifecycle_one_open_request
  on public.account_lifecycle_requests(user_id)
  where status in ('requested','approved','processing') and request_type<>'admin_status_change';

alter table public.account_lifecycle_requests enable row level security;
revoke all on public.account_lifecycle_requests from public,anon,authenticated;
grant select,insert,update on public.account_lifecycle_requests to authenticated;
grant select,update on public.account_lifecycle_requests to service_role;
grant select on public.orders,public.order_items,public.seller_payout_requests,
  public.products,public.seller_applications,public.ledger_accounts,public.ledger_entries,
  public.product_files to service_role;
grant select on public.profiles to service_role;
grant update (is_active,display_name,phone,updated_at) on public.profiles to service_role;
grant update (legal_name,shop_name,description,contact_phone,business_identifier_number,status,review_note,reviewed_at,updated_at)
  on public.seller_applications to service_role;
grant update (status,title,summary,description,category,slug,published_at,updated_at)
  on public.products to service_role;
grant select,delete on public.product_files to service_role;
grant select on public.seller_application_documents to service_role;


drop policy if exists account_lifecycle_owner_admin_read on public.account_lifecycle_requests;
create policy account_lifecycle_owner_admin_read
  on public.account_lifecycle_requests for select to authenticated
  using (user_id=(select auth.uid()) or public.is_admin());

drop policy if exists account_lifecycle_owner_insert on public.account_lifecycle_requests;
create policy account_lifecycle_owner_insert
  on public.account_lifecycle_requests for insert to authenticated
  with check (
    user_id=(select auth.uid())
    and (
      ((request_type in ('reactivation','deletion') and status='requested' and target_active is null)
       or (request_type='self_deactivation' and status='requested' and target_active=false))
    )
    and reviewed_by is null and reviewed_at is null
    and scheduled_for is null and completed_at is null
    and (
      (request_type='deletion' and exists(
        select 1 from public.profiles p where p.id=auth.uid()
      ))
      or (request_type='self_deactivation' and exists(
        select 1 from public.profiles p where p.id=auth.uid() and p.is_active=true
      ))
      or (request_type='reactivation' and exists(
        select 1 from public.profiles p where p.id=auth.uid() and p.is_active=false
      ))
    )
  );

drop policy if exists account_lifecycle_admin_insert on public.account_lifecycle_requests;
create policy account_lifecycle_admin_insert
  on public.account_lifecycle_requests for insert to authenticated
  with check (
    public.is_admin() and request_type='admin_status_change'
    and status='requested' and target_active is not null
    and reviewed_by=(select auth.uid()) and reviewed_at is not null
  );

drop policy if exists account_lifecycle_admin_update on public.account_lifecycle_requests;
create policy account_lifecycle_admin_update
  on public.account_lifecycle_requests for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists account_lifecycle_owner_cancel on public.account_lifecycle_requests;
create policy account_lifecycle_owner_cancel
  on public.account_lifecycle_requests for update to authenticated
  using (user_id=(select auth.uid()) and request_type='deletion' and status in ('requested','approved'))
  with check (user_id=(select auth.uid()) and request_type='deletion' and status='cancelled');

create or replace function public.guard_account_lifecycle_request()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if tg_op='UPDATE' then
    if new.user_id is distinct from old.user_id
      or new.request_type is distinct from old.request_type
      or new.reason is distinct from old.reason
      or new.requested_at is distinct from old.requested_at then
      raise exception 'Account lifecycle request identity and reason are immutable';
    end if;
    if current_user not in ('postgres','supabase_admin')
      and auth.role() is distinct from 'service_role' and not public.is_admin() then
      if old.user_id is distinct from auth.uid()
        or old.request_type<>'deletion'
        or old.status not in ('requested','approved')
        or new.status<>'cancelled'
        or new.admin_note is distinct from old.admin_note
        or new.target_active is distinct from old.target_active
        or new.scheduled_for is distinct from old.scheduled_for
        or new.reviewed_by is distinct from old.reviewed_by
        or new.reviewed_at is distinct from old.reviewed_at
        or new.completed_at is distinct from old.completed_at then
        raise exception 'Only an owner may cancel their own pending deletion request';
      end if;
    end if;
  end if;
  return new;
end $$;
revoke all on function public.guard_account_lifecycle_request() from public,anon,authenticated;
drop trigger if exists guard_account_lifecycle_request_takiyahub on public.account_lifecycle_requests;
create trigger guard_account_lifecycle_request_takiyahub
before update on public.account_lifecycle_requests
for each row execute function public.guard_account_lifecycle_request();

-- Customers cannot change their own account status or roles; Admin status changes are audited.
create or replace function public.guard_profile_update()
returns trigger language plpgsql set search_path = ''
as $$
declare
  v_reason text;
  v_active_admins bigint;
begin
  if new.is_active is distinct from old.is_active then
    if current_user not in ('postgres','supabase_admin') and auth.role() is distinct from 'service_role' then
      v_reason := nullif(trim(current_setting('app.account_status_reason',true)),'');
      if length(coalesce(v_reason,''))<5 then
        raise exception 'An audited account-status reason is required';
      end if;
    end if;
    if old.role='admin' and old.is_active=true and new.is_active=false then
      perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('takiya-admin-account-status',0));
      select count(*) into v_active_admins from public.profiles where role='admin' and is_active=true;
      if v_active_admins<=1 then
        raise exception 'The last active Admin account cannot be deactivated';
      end if;
    end if;
  end if;
  if current_user not in ('postgres','supabase_admin') and auth.role() is distinct from 'service_role' then
    if new.role is distinct from old.role and not public.is_admin() then
      raise exception 'Role changes are admin controlled';
    end if;
    if new.is_active is distinct from old.is_active and not public.is_admin() then
      raise exception 'Account status changes are Admin controlled';
    end if;
  end if;
  return new;
end $$;
create or replace function public.process_account_lifecycle_request()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op='INSERT' and new.status='requested'
     and new.request_type in ('self_deactivation','admin_status_change') then
    perform pg_catalog.set_config('app.account_status_reason',new.reason,true);
    update public.profiles
       set is_active=new.target_active,updated_at=now()
     where id=new.user_id and (new.request_type<>'self_deactivation' or is_active=true);
    if not found then raise exception 'Target account profile not found or already inactive'; end if;
    update public.account_lifecycle_requests
       set status='completed',completed_at=now()
     where id=new.id;
  elsif tg_op='UPDATE' and new.request_type='reactivation' and new.status='approved' then
    perform pg_catalog.set_config('app.account_status_reason',coalesce(new.admin_note,'Admin-approved reactivation'),true);
    update public.profiles set is_active=true,updated_at=now()
     where id=new.user_id;
    if not found then raise exception 'Account profile not found'; end if;
    update public.account_lifecycle_requests
       set status='completed',completed_at=now()
     where id=new.id;
  end if;
  return new;
end $$;
revoke all on function public.process_account_lifecycle_request() from public,anon,authenticated;
drop trigger if exists process_account_lifecycle_request_takiyahub on public.account_lifecycle_requests;
create trigger process_account_lifecycle_request_takiyahub
after insert or update of status on public.account_lifecycle_requests
for each row execute function public.process_account_lifecycle_request();

create or replace function public.deactivate_own_account(p_reason text)
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_id uuid;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if length(trim(coalesce(p_reason,'')))<5 or length(trim(p_reason))>500 then raise exception 'A valid deactivation reason is required'; end if;
  if not exists(select 1 from public.profiles where id=v_user and is_active=true) then raise exception 'Only an active account can be deactivated'; end if;
  insert into public.account_lifecycle_requests(user_id,request_type,status,reason,target_active) values(v_user,'self_deactivation','requested',trim(p_reason),false) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.deactivate_own_account(text) from public,anon;
grant execute on function public.deactivate_own_account(text) to authenticated;
create or replace function public.request_account_reactivation(p_reason text)
returns uuid language plpgsql set search_path = ''
as $$
declare v_user uuid := auth.uid(); v_id uuid;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if length(trim(coalesce(p_reason,'')))<5 or length(trim(p_reason))>500 then
    raise exception 'A reason between 5 and 500 characters is required';
  end if;
  if not exists(select 1 from public.profiles where id=v_user and is_active=false) then
    raise exception 'Only an inactive account may request reactivation';
  end if;
  insert into public.account_lifecycle_requests(user_id,request_type,status,reason)
  values(v_user,'reactivation','requested',trim(p_reason)) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.request_account_reactivation(text) from public,anon;
grant execute on function public.request_account_reactivation(text) to authenticated;

create or replace function public.request_account_deletion(p_reason text)
returns uuid language plpgsql set search_path = ''
as $$
declare v_user uuid := auth.uid(); v_id uuid;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if length(trim(coalesce(p_reason,'')))<5 or length(trim(p_reason))>500 then
    raise exception 'A reason between 5 and 500 characters is required';
  end if;
  if not exists(select 1 from public.profiles where id=v_user) then
    raise exception 'Account profile not found';
  end if;
  insert into public.account_lifecycle_requests(user_id,request_type,status,reason)
  values(v_user,'deletion','requested',trim(p_reason)) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.request_account_deletion(text) from public,anon;
grant execute on function public.request_account_deletion(text) to authenticated;

create or replace function public.cancel_account_deletion(p_request_id uuid)
returns boolean language plpgsql set search_path = ''
as $$
declare v_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  update public.account_lifecycle_requests set status='cancelled'
   where id=p_request_id and user_id=auth.uid()
     and request_type='deletion' and status in ('requested','approved');
  get diagnostics v_count=row_count;
  return v_count=1;
end $$;
revoke all on function public.cancel_account_deletion(uuid) from public,anon;
grant execute on function public.cancel_account_deletion(uuid) to authenticated;

create or replace function public.admin_review_account_lifecycle_request(
  p_request_id uuid,p_decision text,p_reason text
) returns void language plpgsql set search_path = ''
as $$
declare v_request public.account_lifecycle_requests%rowtype;
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_decision is null or p_decision not in ('approve','reject') then raise exception 'Unsupported account request decision'; end if;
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

create or replace function public.admin_set_account_status(
  p_user_id uuid,p_active boolean,p_reason text
) returns void language plpgsql set search_path = ''
as $$
declare v_target_role public.account_role; v_target_active boolean; v_admin_count bigint;
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_user_id is null or p_active is null then raise exception 'User and target status are required'; end if;
  if length(trim(coalesce(p_reason,'')))<5 or length(trim(p_reason))>500 then
    raise exception 'An Admin reason between 5 and 500 characters is required';
  end if;

  -- Serialize all Admin status changes before reading the active-Admin count.
  -- This protects the last-Admin invariant even if a trigger is bypassed by
  -- a privileged trigger execution context.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('takiya-admin-account-status',0)
  );
  select role,is_active into v_target_role,v_target_active
    from public.profiles where id=p_user_id for update;
  if not found then raise exception 'Target account not found'; end if;
  if p_active=true and exists(select 1 from public.account_lifecycle_requests
    where user_id=p_user_id and request_type='deletion'
      and status in ('approved','processing','completed')) then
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
end $$;
revoke all on function public.admin_set_account_status(uuid,boolean,text) from public,anon;
grant execute on function public.admin_set_account_status(uuid,boolean,text) to authenticated;

-- The trusted deletion worker uses this view to refuse deletion while obligations remain.
create or replace view public.account_deletion_blockers
with (security_invoker=true) as
select user_id,blocker_type,count(*)::bigint as blocker_count
from (
  select o.customer_id as user_id,'open_customer_orders'::text as blocker_type
    from public.orders o where o.status not in ('completed','cancelled','refunded')
  union all
  select oi.seller_id,'open_seller_orders'::text
    from public.order_items oi join public.orders o on o.id=oi.order_id
   where o.status not in ('completed','cancelled','refunded')
  union all
  select r.seller_id,'open_payout_requests'::text
    from public.seller_payout_requests r where r.status in ('requested','approved')
  union all
  select la.seller_id,'nonzero_seller_payable_balance'::text
    from public.ledger_accounts la join public.ledger_entries le on le.account_id=la.id
   where la.seller_id is not null and la.account_type='liability' and la.currency='BDT'
   group by la.id,la.seller_id having sum(le.credit_minor-le.debit_minor)<>0
) blockers
group by user_id,blocker_type;
revoke all on public.account_deletion_blockers from public,anon,authenticated;
grant select on public.account_deletion_blockers to service_role;

create or replace function public.order_item_download_entitlement_allowed(p_order_item_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_has_requests boolean := pg_catalog.to_regclass('public.refund_requests') is not null;
  v_has_items boolean := pg_catalog.to_regclass('public.refund_request_items') is not null;
  v_refunded boolean := false;
begin
  if p_order_item_id is null then return true; end if;
  if not v_has_requests and not v_has_items then return false; end if;
  if v_has_requests is distinct from v_has_items then return true; end if;
  execute 'select
    exists(
      select 1 from public.refund_request_items rri
      join public.refund_requests rr on rr.id=rri.refund_request_id
      where rri.order_item_id=$1 and rr.status=''completed''
    )
    or exists(
      select 1 from public.order_items oi
      join public.refund_requests rr on rr.order_id=oi.order_id
      where oi.id=$1 and rr.status=''completed''
        and not exists(
          select 1 from public.refund_request_items rri
          where rri.refund_request_id=rr.id
        )
    )' into v_refunded using p_order_item_id;
  return coalesce(v_refunded,false);
end $$;
revoke all on function public.order_item_download_entitlement_allowed(uuid) from public,anon,authenticated;
grant execute on function public.order_item_download_entitlement_allowed(uuid) to service_role;

create or replace view public.account_deletion_product_files_to_remove
with (security_invoker=true) as
select p.seller_id,f.product_id,f.bucket_id,f.object_path
from public.product_files f
join public.products p on p.id=f.product_id
where not exists (
  select 1
  from public.orders o
  join public.order_items oi on oi.order_id=o.id
  where oi.product_id=f.product_id
    and o.status in ('paid','processing','completed')
    and not public.order_item_download_entitlement_allowed(oi.id)
);
revoke all on public.account_deletion_product_files_to_remove from public,anon,authenticated;
grant select on public.account_deletion_product_files_to_remove to service_role;

-- Paid buyers keep their download entitlement if the seller temporarily closes
-- their account or permanently deletes it. Archived listings remain downloadable
-- only for verified paid orders and only while a deletion request is processing/completed.
create or replace function public.can_read_digital_product_file(p_product_folder text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_product_id uuid;
begin
  if auth.uid() is null or p_product_folder is null then return false; end if;
  if not exists(select 1 from public.profiles buyer_profile
    where buyer_profile.id=auth.uid() and buyer_profile.role='customer' and buyer_profile.is_active=true) then
    return false;
  end if;
  begin
    v_product_id := p_product_folder::uuid;
  exception when invalid_text_representation then
    return false;
  end;
  return exists(
    select 1
    from public.orders o
    join public.order_items oi on oi.order_id=o.id
    join public.payment_records pr on pr.order_id=o.id
    join public.products p on p.id=oi.product_id
    join public.profiles seller_profile on seller_profile.id=p.seller_id
    where o.customer_id=auth.uid()
      and o.status in ('paid','processing','completed')
      and pr.status in ('verified','partially_refunded')
      and not public.order_item_download_entitlement_allowed(oi.id)
      and pr.amount_minor=o.total_minor
      and pr.currency=o.currency
      and p.id=v_product_id
      and p.delivery_type='digital_file'
      and (
        p.status='published'
        or (p.status='archived' and exists(
          select 1 from public.account_lifecycle_requests alr
           where alr.user_id=p.seller_id and alr.request_type='deletion'
             and alr.status in ('processing','completed')
        ))
      )
      and seller_profile.role='seller'
  );
end $$;

create or replace function public.get_entitled_product_file(p_product_id uuid)
returns table(bucket_id text,object_path text,original_name text,mime_type text,byte_size bigint)
language plpgsql security definer set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not exists(select 1 from public.profiles buyer_profile
    where buyer_profile.id=auth.uid() and buyer_profile.role='customer' and buyer_profile.is_active=true) then
    raise exception 'Active customer account required';
  end if;
  return query
  select f.bucket_id,f.object_path,f.original_name,f.mime_type,f.byte_size
  from public.product_files f
  join public.products p on p.id=f.product_id
  join public.profiles seller_profile on seller_profile.id=p.seller_id
  where f.product_id=p_product_id
    and p.delivery_type='digital_file'
    and (
      p.status='published'
      or (p.status='archived' and exists(
        select 1 from public.account_lifecycle_requests alr
         where alr.user_id=p.seller_id and alr.request_type='deletion'
           and alr.status in ('processing','completed')
      ))
    )
    and seller_profile.role='seller'
    and exists(
      select 1
      from public.orders o
      join public.order_items oi on oi.order_id=o.id
      join public.payment_records pr on pr.order_id=o.id
      where o.customer_id=auth.uid()
        and o.status in ('paid','processing','completed')
        and pr.status in ('verified','partially_refunded')
        and not public.order_item_download_entitlement_allowed(oi.id)
        and pr.amount_minor=o.total_minor
        and pr.currency=o.currency
        and oi.product_id=p_product_id
    );
  if not found then raise exception 'No paid entitlement or file available'; end if;
end $$;


-- Two-phase finalization: the trusted Edge Function removes private files and
-- soft-deletes Auth; these RPCs prepare/anonymize and then close the audit request.
create or replace function public.prepare_account_deletion(p_request_id uuid)
returns uuid language plpgsql set search_path = ''
as $$
declare v_user uuid; v_status text; v_due timestamptz; v_has_refunds boolean := false;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'Trusted backend required'; end if;
  select user_id,status,scheduled_for into v_user,v_status,v_due
    from public.account_lifecycle_requests
   where id=p_request_id and request_type='deletion' for update;
  if not found or v_status not in ('approved','processing') then
    raise exception 'Approved deletion request not found';
  end if;
  if v_status='approved' and (v_due is null or v_due>now()) then
    raise exception 'Account deletion cooling-off period has not elapsed';
  end if;
  perform pg_catalog.set_config('app.account_status_reason','Approved account deletion',true);
  update public.profiles set is_active=false,updated_at=now() where id=v_user;
  if not found then raise exception 'Account profile not found'; end if;
  -- Archive listings and close any pending seller application inside this transaction.
  -- If a financial/order blocker exists, the exception rolls these changes back.
  update public.products
     set status='archived',title='Archived listing',summary='Listing content removed after account deletion.',
         description='Seller account deleted; original listing content removed.',category='archived',
         slug='deleted-'||id::text,published_at=null,updated_at=now()
   where seller_id=v_user;
  update public.seller_applications
     set legal_name='Deleted account',
         shop_name='Closed shop',
         description='Account data removed after approved deletion request.',
         contact_phone='REDACTED',
         business_identifier_number=null,
         status=case when status='pending' then 'rejected' else status end,
         review_note='Identity fields redacted after approved account deletion; verification documents retained privately for legal review.',
         reviewed_at=case when status='pending' then now() else reviewed_at end,
         updated_at=now()
   where user_id=v_user;
  if exists(select 1 from public.account_deletion_blockers where user_id=v_user) then
    raise exception 'Account has unresolved marketplace, financial, or seller obligations';
  end if;
  if pg_catalog.to_regclass('public.refund_requests') is not null then
    execute 'select exists(
      select 1 from public.refund_requests r
       where r.status in (''requested'',''approved'')
         and r.order_id in (
           select o.id from public.orders o where o.customer_id=$1
           union
           select oi.order_id from public.order_items oi where oi.seller_id=$1
         )
    )' into v_has_refunds using v_user;
    if v_has_refunds then raise exception 'Open refund requests block account deletion'; end if;
  end if;
  update public.profiles set display_name='Deleted account',phone=null,updated_at=now()
   where id=v_user;
  update public.account_lifecycle_requests set status='processing'
   where id=p_request_id;
  return v_user;
end $$;
revoke all on function public.prepare_account_deletion(uuid) from public,anon,authenticated;
grant execute on function public.prepare_account_deletion(uuid) to service_role;

create or replace function public.complete_account_deletion(p_request_id uuid)
returns void language plpgsql set search_path = ''
as $$
begin
  if auth.role() is distinct from 'service_role' then raise exception 'Trusted backend required'; end if;
  delete from public.product_files f
   using public.account_deletion_product_files_to_remove r
   where f.product_id=r.product_id and f.object_path=r.object_path
     and r.seller_id=(select user_id from public.account_lifecycle_requests where id=p_request_id);
  update public.account_lifecycle_requests
     set status='completed',completed_at=now()
   where id=p_request_id and request_type='deletion' and status='processing';
  if not found then raise exception 'Account deletion is not in processing state'; end if;
end $$;
revoke all on function public.complete_account_deletion(uuid) from public,anon,authenticated;
grant execute on function public.complete_account_deletion(uuid) to service_role;

commit;
