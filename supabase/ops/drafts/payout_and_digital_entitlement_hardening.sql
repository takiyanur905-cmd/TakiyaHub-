-- DRAFT ONLY — do not apply until the canonical schema is approved and tested.
-- Depends on main migrations 001-009. No payment provider is called.
-- Adds payout maker-checker and revalidates digital download entitlement against
-- the current verified payment, published product and active seller state.

begin;

alter table public.seller_payout_requests
  add column if not exists approved_by uuid references public.profiles(id),
  add column if not exists paid_by uuid references public.profiles(id),
  add column if not exists rejected_by uuid references public.profiles(id);

create table if not exists public.seller_payout_events (
  id uuid primary key default gen_random_uuid(),
  payout_request_id uuid not null references public.seller_payout_requests(id) on delete restrict,
  action text not null check (action in ('requested','approved','rejected','paid','cancelled')),
  actor_id uuid references public.profiles(id),
  note text,
  transfer_reference text,
  created_at timestamptz not null default now()
);
alter table public.seller_payout_events enable row level security;
revoke all on public.seller_payout_events from anon, authenticated;
drop policy if exists seller_payout_events_admin_read on public.seller_payout_events;
create policy seller_payout_events_admin_read on public.seller_payout_events
  for select to authenticated using (public.is_admin());
grant select on public.seller_payout_events to authenticated;

create or replace function public.reject_seller_payout_event_mutation()
returns trigger language plpgsql set search_path = ''
as $audit_guard$
begin
  raise exception 'Payout audit history is immutable';
end $audit_guard$;
revoke all on function public.reject_seller_payout_event_mutation() from public,anon,authenticated;
drop trigger if exists seller_payout_events_immutable on public.seller_payout_events;
create trigger seller_payout_events_immutable
before update or delete on public.seller_payout_events
for each row execute function public.reject_seller_payout_event_mutation();

create or replace function public.capture_seller_payout_event()
returns trigger language plpgsql security definer set search_path = ''
as $audit_capture$
declare v_action text; v_actor uuid;
begin
  if tg_op='INSERT' then
    v_action := 'requested'; v_actor := new.seller_id;
  elsif new.status is distinct from old.status then
    v_action := new.status;
    v_actor := case new.status
      when 'approved' then new.approved_by
      when 'rejected' then new.rejected_by
      when 'paid' then new.paid_by
      else auth.uid()
    end;
  else
    return new;
  end if;
  insert into public.seller_payout_events(payout_request_id,action,actor_id,note,transfer_reference)
  values(new.id,v_action,v_actor,case when tg_op='INSERT' then new.seller_note else new.admin_note end,new.transfer_reference);
  return new;
end $audit_capture$;
revoke all on function public.capture_seller_payout_event() from public,anon,authenticated;
drop trigger if exists seller_payout_event_capture on public.seller_payout_requests;
create trigger seller_payout_event_capture
after insert or update on public.seller_payout_requests
for each row execute function public.capture_seller_payout_event();

create or replace function public.admin_review_seller_payout(
  p_request_id uuid,p_action text,p_admin_note text default null,p_transfer_reference text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_request public.seller_payout_requests%rowtype;
  v_account uuid;
  v_clearing uuid;
  v_tx uuid;
  v_balance bigint;
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_action is null or p_action not in ('approve','reject','mark_paid') then raise exception 'Unsupported payout action'; end if;
  if p_admin_note is not null and length(trim(p_admin_note))>500 then raise exception 'Admin note too long'; end if;

  select * into v_request from public.seller_payout_requests where id=p_request_id for update;
  if not found then raise exception 'Payout request not found'; end if;

  if p_action='approve' then
    if v_request.status<>'requested' then raise exception 'Only requested payouts can be approved'; end if;
    update public.seller_payout_requests
      set status='approved',approved_by=auth.uid(),reviewed_by=auth.uid(),
          reviewed_at=now(),admin_note=nullif(trim(p_admin_note),''),updated_at=now()
      where id=p_request_id;
    return;
  elsif p_action='reject' then
    if v_request.status<>'requested' then raise exception 'Only requested payouts can be rejected'; end if;
    update public.seller_payout_requests
      set status='rejected',rejected_by=auth.uid(),reviewed_by=auth.uid(),
          reviewed_at=now(),admin_note=nullif(trim(p_admin_note),''),updated_at=now()
      where id=p_request_id;
    return;
  end if;

  if v_request.status<>'approved' then raise exception 'Only approved payouts can be marked paid'; end if;
  if v_request.approved_by is null or v_request.approved_by=auth.uid() then
    raise exception 'A different finance administrator must confirm settlement';
  end if;
  if p_transfer_reference is null or length(trim(p_transfer_reference)) not between 4 and 200 then
    raise exception 'A verified external transfer reference is required';
  end if;

  select id into v_account from public.ledger_accounts
    where seller_id=v_request.seller_id and account_type='liability' and is_active and currency='BDT' for update;
  select id into v_clearing from public.ledger_accounts where code='1000' and is_active and currency='BDT';
  if v_account is null or v_clearing is null then raise exception 'Required ledger account is missing'; end if;
  select coalesce(sum(credit_minor-debit_minor),0)::bigint into v_balance
    from public.ledger_entries where account_id=v_account;
  if v_balance<v_request.amount_minor then raise exception 'Seller payable balance is insufficient'; end if;

  insert into public.ledger_transactions(reference_type,reference_id,memo,created_by)
    values('seller_payout',v_request.id,'Externally verified seller payout '||trim(p_transfer_reference),auth.uid())
    returning id into v_tx;
  insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
    values(v_tx,v_account,v_request.amount_minor,0),(v_tx,v_clearing,0,v_request.amount_minor);
  if not public.ledger_transaction_is_balanced(v_tx) then raise exception 'Payout journal is not balanced'; end if;

  update public.seller_payout_requests
    set status='paid',paid_by=auth.uid(),transfer_reference=trim(p_transfer_reference),
        admin_note=nullif(trim(p_admin_note),''),paid_at=now(),updated_at=now()
    where id=p_request_id;
end $$;
revoke all on function public.admin_review_seller_payout(uuid,text,text,text) from public,anon;
grant execute on function public.admin_review_seller_payout(uuid,text,text,text) to authenticated;

-- A download remains available only while a verified payment is current,
-- the order is paid/processing/completed, the product is published, and seller active.
create or replace function public.get_entitled_product_file(p_product_id uuid)
returns table(bucket_id text,object_path text,original_name text,mime_type text,byte_size bigint)
language plpgsql security definer set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  return query
  select f.bucket_id,f.object_path,f.original_name,f.mime_type,f.byte_size
  from public.product_files f
  join public.products p on p.id=f.product_id
  join public.profiles s on s.id=p.seller_id
  where f.product_id=p_product_id
    and p.status='published' and p.delivery_type='digital_file'
    and s.role='seller' and s.is_active=true
    and exists (
      select 1 from public.orders o
      join public.order_items oi on oi.order_id=o.id
      join public.payment_records pr on pr.order_id=o.id and pr.status='verified'
      where o.customer_id=auth.uid()
        and o.status in ('paid','processing','completed')
        and pr.amount_minor=o.total_minor and pr.currency=o.currency
        and oi.product_id=p_product_id
    );
  if not found then raise exception 'No current verified entitlement or file available'; end if;
end $$;
revoke all on function public.get_entitled_product_file(uuid) from public,anon;
grant execute on function public.get_entitled_product_file(uuid) to authenticated;

drop policy if exists takiyah_private_read on storage.objects;
create policy takiyah_private_read on storage.objects
for select to authenticated using (
  bucket_id='takiya-product-files'
  and (
    exists(select 1 from public.products p
      where p.id::text=(storage.foldername(name))[1] and p.seller_id=(select auth.uid())
        and p.delivery_type='digital_file' and p.status in ('draft','pending_review','published','rejected')
        and exists(select 1 from public.profiles s where s.id=p.seller_id and s.role='seller' and s.is_active=true))
    or public.is_admin()
    or exists(
      select 1 from public.orders o
      join public.order_items oi on oi.order_id=o.id
      join public.payment_records pr on pr.order_id=o.id and pr.status='verified'
      join public.products p on p.id=oi.product_id and p.status='published'
      join public.profiles s on s.id=p.seller_id and s.role='seller' and s.is_active=true
      where o.customer_id=(select auth.uid())
        and o.status in ('paid','processing','completed')
        and pr.amount_minor=o.total_minor and pr.currency=o.currency
        and p.delivery_type='digital_file'
        and oi.product_id::text=(storage.foldername(name))[1]
    )
  )
);

commit;
