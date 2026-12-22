-- Canonical account deletion worker lease migration candidate.
-- Apply to hosted Supabase only after independent review and explicit release approval.
begin;
alter table public.account_lifecycle_requests
  add column if not exists worker_claim_token uuid,
  add column if not exists worker_claimed_until timestamptz;
grant select,update on public.account_lifecycle_requests to service_role;
create or replace function public.claim_account_deletion(p_request_id uuid,p_claim_token uuid)
returns uuid language plpgsql set search_path = ''
as $$
declare v_user uuid;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'Trusted backend required'; end if;
  if p_claim_token is null then raise exception 'A worker claim token is required'; end if;
  update public.account_lifecycle_requests
     set status='processing',worker_claim_token=p_claim_token,
         worker_claimed_until=now()+interval '10 minutes'
   where id=p_request_id and request_type='deletion'
     and scheduled_for is not null and scheduled_for<=now()
     and (
       status='approved'
       or (status='processing' and
           (worker_claim_token is null or worker_claimed_until is null or worker_claimed_until<=now()))
     )
  returning user_id into v_user;
  return v_user;
end $$;
revoke all on function public.claim_account_deletion(uuid,uuid) from public,anon,authenticated;
grant execute on function public.claim_account_deletion(uuid,uuid) to service_role;

create or replace function public.renew_account_deletion_claim(p_request_id uuid,p_claim_token uuid)
returns boolean language plpgsql set search_path = ''
as $$
begin
  if auth.role() is distinct from 'service_role' then raise exception 'Trusted backend required'; end if;
  if p_claim_token is null then raise exception 'A worker claim token is required'; end if;
  update public.account_lifecycle_requests
     set worker_claimed_until=now()+interval '10 minutes'
   where id=p_request_id and request_type='deletion' and status='processing'
     and worker_claim_token=p_claim_token and worker_claimed_until>now();
  return found;
end $$;
revoke all on function public.renew_account_deletion_claim(uuid,uuid) from public,anon,authenticated;
grant execute on function public.renew_account_deletion_claim(uuid,uuid) to service_role;
drop function if exists public.prepare_account_deletion(uuid);
create or replace function public.prepare_account_deletion(p_request_id uuid,p_claim_token uuid)
returns uuid language plpgsql set search_path = ''
as $$
declare v_user uuid; v_status text; v_due timestamptz; v_has_refunds boolean := false; v_claim_until timestamptz; v_claim_token uuid;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'Trusted backend required'; end if;
  select user_id,status,scheduled_for,worker_claimed_until,worker_claim_token into v_user,v_status,v_due,v_claim_until,v_claim_token
    from public.account_lifecycle_requests
   where id=p_request_id and request_type='deletion' for update;
  if not found or v_status<>'processing'
     or v_claim_token is distinct from p_claim_token
     or v_claim_until is null or v_claim_until<=now() then
    raise exception 'A valid active deletion worker claim is required';
  end if;
  if v_due is null or v_due>now() then
    raise exception 'Account deletion cooling-off period has not elapsed';
  end if;
  if pg_catalog.to_regclass('public.refund_requests') is null
     or pg_catalog.to_regclass('public.refund_request_items') is null then
    raise exception 'Refund schema is unavailable; account deletion is blocked';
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
  return v_user;
end $$;

revoke all on function public.prepare_account_deletion(uuid,uuid) from public,anon,authenticated;
grant execute on function public.prepare_account_deletion(uuid,uuid) to service_role;
drop function if exists public.complete_account_deletion(uuid);
create or replace function public.complete_account_deletion(p_request_id uuid,p_claim_token uuid)
returns void language plpgsql set search_path = ''
as $complete_account_deletion$
declare v_user uuid;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'Trusted backend required'; end if;
  -- Validate and consume the active lease before deleting any file metadata.
  update public.account_lifecycle_requests
     set status='completed',completed_at=now(),
         worker_claim_token=null,worker_claimed_until=null
   where id=p_request_id and request_type='deletion' and status='processing'
     and worker_claim_token=p_claim_token and worker_claimed_until>now()
  returning user_id into v_user;
  if not found then raise exception 'A valid active deletion worker claim is required'; end if;
  delete from public.product_files f
   using public.account_deletion_product_files_to_remove r
   where f.product_id=r.product_id and f.object_path=r.object_path
     and r.seller_id=v_user;
end $complete_account_deletion$;

revoke all on function public.complete_account_deletion(uuid,uuid) from public,anon,authenticated;
grant execute on function public.complete_account_deletion(uuid,uuid) to service_role;
commit;
