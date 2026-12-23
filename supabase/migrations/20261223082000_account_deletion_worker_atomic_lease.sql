-- Atomic, backend-only leases serialize account deletion workers.
-- This migration is source-only until separately reviewed and applied.
begin;

create table if not exists public.account_deletion_worker_claims (
  request_id uuid primary key references public.account_lifecycle_requests(id) on delete cascade,
  claim_token uuid not null,
  claimed_until timestamptz not null,
  prepared_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.account_deletion_worker_claims enable row level security;
revoke all on public.account_deletion_worker_claims from public,anon,authenticated;
grant select,insert,update,delete on public.account_deletion_worker_claims to service_role;

create or replace function public.claim_account_deletion(
  p_request_id uuid,p_claim_token uuid
) returns uuid
language plpgsql
set search_path = ''
as $$
declare
  v_user uuid;
  v_status text;
  v_due timestamptz;
  v_claimed uuid;
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Trusted backend required';
  end if;
  if p_request_id is null or p_claim_token is null then
    raise exception 'A request and claim token are required';
  end if;

  select user_id,status,scheduled_for
    into v_user,v_status,v_due
    from public.account_lifecycle_requests
   where id=p_request_id and request_type='deletion'
   for update;
  if not found then return null; end if;
  if v_status not in ('approved','processing') then return null; end if;
  if v_status='approved' and (v_due is null or v_due>now()) then return null; end if;

  insert into public.account_deletion_worker_claims(
    request_id,claim_token,claimed_until
  ) values (
    p_request_id,p_claim_token,now()+interval '10 minutes'
  )
  on conflict(request_id) do update
    set claim_token=excluded.claim_token,
        claimed_until=excluded.claimed_until,
        updated_at=now()
    where public.account_deletion_worker_claims.claimed_until<=now()
  returning claim_token into v_claimed;

  if v_claimed is null then return null; end if;
  update public.account_lifecycle_requests
     set status='processing'
   where id=p_request_id and status in ('approved','processing');
  return v_user;
end
$$;
revoke all on function public.claim_account_deletion(uuid,uuid) from public,anon,authenticated;
grant execute on function public.claim_account_deletion(uuid,uuid) to service_role;

create or replace function public.renew_account_deletion_claim(
  p_request_id uuid,p_claim_token uuid
) returns boolean
language plpgsql
set search_path = ''
as $$
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Trusted backend required';
  end if;
  if p_request_id is null or p_claim_token is null then
    raise exception 'A request and claim token are required';
  end if;
  update public.account_deletion_worker_claims
     set claimed_until=now()+interval '10 minutes',updated_at=now()
   where request_id=p_request_id and claim_token=p_claim_token
     and claimed_until>now();
  return found;
end
$$;
revoke all on function public.renew_account_deletion_claim(uuid,uuid) from public,anon,authenticated;
grant execute on function public.renew_account_deletion_claim(uuid,uuid) to service_role;

create or replace function public.release_account_deletion_claim(
  p_request_id uuid,p_claim_token uuid
) returns boolean
language plpgsql
set search_path = ''
as $$
declare v_released boolean := false;
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Trusted backend required';
  end if;
  if p_request_id is null or p_claim_token is null then
    raise exception 'A request and claim token are required';
  end if;
  perform 1 from public.account_lifecycle_requests
   where id=p_request_id and request_type='deletion'
   for update;
  if not found then return false; end if;

  delete from public.account_deletion_worker_claims
   where request_id=p_request_id and claim_token=p_claim_token
     and prepared_at is null;
  v_released := found;
  if v_released then
    update public.account_lifecycle_requests
       set status='approved'
     where id=p_request_id and status='processing';
  end if;
  return v_released;
end
$$;
revoke all on function public.release_account_deletion_claim(uuid,uuid) from public,anon,authenticated;
grant execute on function public.release_account_deletion_claim(uuid,uuid) to service_role;

-- Remove the former unleased RPC signatures so no stale worker path can bypass claims.
drop function if exists public.prepare_account_deletion(uuid);
drop function if exists public.complete_account_deletion(uuid);

create or replace function public.prepare_account_deletion(
  p_request_id uuid,p_claim_token uuid
) returns uuid
language plpgsql
set search_path = ''
as $$
declare
  v_user uuid;
  v_status text;
  v_due timestamptz;
  v_claim_until timestamptz;
  v_claim_token uuid;
  v_has_refunds boolean := false;
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Trusted backend required';
  end if;
  select user_id,status,scheduled_for
    into v_user,v_status,v_due
    from public.account_lifecycle_requests
   where id=p_request_id and request_type='deletion'
   for update;
  if not found or v_status not in ('approved','processing') then
    raise exception 'Approved deletion request not found';
  end if;
  if v_status='approved' and (v_due is null or v_due>now()) then
    raise exception 'Account deletion cooling-off period has not elapsed';
  end if;

  select claim_token,claimed_until
    into v_claim_token,v_claim_until
    from public.account_deletion_worker_claims
   where request_id=p_request_id
   for update;
  if not found or v_claim_token is distinct from p_claim_token
     or v_claim_until is null or v_claim_until<=now() then
    raise exception 'A valid active deletion worker claim is required';
  end if;

  if pg_catalog.to_regclass('public.refund_requests') is null
     or pg_catalog.to_regclass('public.refund_request_items') is null then
    raise exception 'Refund schema is unavailable; account deletion is blocked';
  end if;

  perform pg_catalog.set_config('app.account_status_reason','Approved account deletion',true);
  update public.profiles set is_active=false,updated_at=now() where id=v_user;
  if not found then raise exception 'Account profile not found'; end if;

  update public.products
     set status='archived',title='Archived listing',
         summary='Listing content removed after account deletion.',
         description='Seller account deleted; original listing content removed.',
         category='archived',slug='deleted-'||id::text,published_at=null,updated_at=now()
   where seller_id=v_user;

  update public.seller_applications
     set legal_name='Deleted account',shop_name='Closed shop',
         description='Account data removed after approved deletion request.',
         contact_phone='REDACTED',business_identifier_number=null,
         status=case when status='pending' then 'rejected' else status end,
         review_note='Identity fields redacted after approved account deletion; verification documents retained privately for legal review.',
         reviewed_at=case when status='pending' then now() else reviewed_at end,
         updated_at=now()
   where user_id=v_user;

  if exists(select 1 from public.account_deletion_blockers where user_id=v_user) then
    raise exception 'Account has unresolved marketplace, financial, or seller obligations';
  end if;

  execute 'select exists(
    select 1 from public.refund_requests r
     where r.status in (''requested'',''approved'')
       and r.order_id in (
         select o.id from public.orders o where o.customer_id=$1
         union
         select oi.order_id from public.order_items oi where oi.seller_id=$1
       )
  )' into strict v_has_refunds using v_user;
  if v_has_refunds then raise exception 'Open refund requests block account deletion'; end if;

  update public.profiles
     set display_name='Deleted account',phone=null,updated_at=now()
   where id=v_user;

  update public.account_deletion_worker_claims
     set prepared_at=coalesce(prepared_at,now()),updated_at=now()
   where request_id=p_request_id and claim_token=p_claim_token
     and claimed_until>now();
  if not found then raise exception 'Deletion worker claim expired during preparation'; end if;
  update public.account_lifecycle_requests set status='processing' where id=p_request_id;
  return v_user;
end
$$;
revoke all on function public.prepare_account_deletion(uuid,uuid) from public,anon,authenticated;
grant execute on function public.prepare_account_deletion(uuid,uuid) to service_role;

-- Use an invoker-independent, backend-only reader instead of the older view:
-- that view calls an internal refund helper whose direct EXECUTE grant is revoked.
create or replace function public.get_account_deletion_product_files(p_seller_id uuid)
returns table(bucket_id text,object_path text,product_id uuid)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Trusted backend required';
  end if;
  if p_seller_id is null then raise exception 'Seller account is required'; end if;
  if pg_catalog.to_regclass('public.refund_requests') is null
     or pg_catalog.to_regclass('public.refund_request_items') is null then
    raise exception 'Refund schema is unavailable; account deletion is blocked';
  end if;

  return query execute $files$
    select f.bucket_id,f.object_path,f.product_id
      from public.product_files f
      join public.products p on p.id=f.product_id
     where p.seller_id=$1
       and not exists (
         select 1
           from public.orders o
           join public.order_items oi on oi.order_id=o.id
          where oi.product_id=f.product_id
            and o.status in ('paid','processing','completed')
            and not (
              exists (
                select 1
                  from public.refund_request_items rri
                  join public.refund_requests rr on rr.id=rri.refund_request_id
                 where rri.order_item_id=oi.id and rr.status='completed'
              )
              or exists (
                select 1
                  from public.refund_requests rr
                 where rr.order_id=oi.order_id and rr.status='completed'
                   and not exists (
                     select 1 from public.refund_request_items rri
                      where rri.refund_request_id=rr.id
                   )
              )
            )
       )
     order by f.product_id
  $files$ using p_seller_id;
end
$$;
revoke all on function public.get_account_deletion_product_files(uuid) from public,anon,authenticated;
grant execute on function public.get_account_deletion_product_files(uuid) to service_role;

create or replace function public.complete_account_deletion(
  p_request_id uuid,p_claim_token uuid
) returns void
language plpgsql
set search_path = ''
as $$
declare v_user uuid;
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Trusted backend required';
  end if;
  select user_id into v_user
    from public.account_lifecycle_requests
   where id=p_request_id and request_type='deletion' and status='processing'
   for update;
  if not found then raise exception 'Account deletion is not in processing state'; end if;

  perform 1 from public.account_deletion_worker_claims
   where request_id=p_request_id and claim_token=p_claim_token
     and claimed_until>now() and prepared_at is not null
   for update;
  if not found then raise exception 'A valid prepared worker claim is required'; end if;

  if pg_catalog.to_regclass('public.refund_requests') is null
     or pg_catalog.to_regclass('public.refund_request_items') is null then
    raise exception 'Refund schema is unavailable; account deletion is blocked';
  end if;

  execute $files$
    delete from public.product_files f
     using public.products p
     where p.id=f.product_id and p.seller_id=$1
       and not exists (
         select 1
           from public.orders o
           join public.order_items oi on oi.order_id=o.id
          where oi.product_id=f.product_id
            and o.status in ('paid','processing','completed')
            and not (
              exists (
                select 1
                  from public.refund_request_items rri
                  join public.refund_requests rr on rr.id=rri.refund_request_id
                 where rri.order_item_id=oi.id and rr.status='completed'
              )
              or exists (
                select 1
                  from public.refund_requests rr
                 where rr.order_id=oi.order_id and rr.status='completed'
                   and not exists (
                     select 1 from public.refund_request_items rri
                      where rri.refund_request_id=rr.id
                   )
              )
            )
       )
  $files$ using v_user;

  update public.account_lifecycle_requests
     set status='completed',completed_at=now()
   where id=p_request_id and status='processing';
  if not found then raise exception 'Account deletion completion failed'; end if;

  delete from public.account_deletion_worker_claims
   where request_id=p_request_id and claim_token=p_claim_token;
end
$$;
revoke all on function public.complete_account_deletion(uuid,uuid) from public,anon,authenticated;
grant execute on function public.complete_account_deletion(uuid,uuid) to service_role;

commit;
