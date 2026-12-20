-- TakiyaHub secure order, private delivery, and ledger foundation.
-- Apply AFTER 20261220000100_core_marketplace.sql and 20261220000200_security_hardening.sql.
-- Review on staging first. This migration does not connect a payment provider.
-- A trusted backend may call record_verified_order_payment ONLY after verifying
-- the provider webhook signature and payment amount. Never call it from browser code.

create table if not exists public.payment_records (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete restrict,
  provider text not null check (length(trim(provider)) between 2 and 40),
  provider_reference text not null check (length(trim(provider_reference)) between 3 and 200),
  amount_minor bigint not null check (amount_minor > 0),
  currency char(3) not null default 'BDT' check (currency='BDT'),
  status text not null default 'verified' check (status in ('verified','refunded','partially_refunded')),
  verified_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique(provider, provider_reference)
);
create unique index if not exists payment_records_one_verified_per_order
  on public.payment_records(order_id) where status='verified';

alter table public.payment_records enable row level security;
drop policy if exists payment_records_admin_read on public.payment_records;
create policy payment_records_admin_read on public.payment_records
  for select to authenticated using (public.is_admin());
revoke all on public.payment_records from anon, authenticated;
grant select on public.payment_records to authenticated; -- RLS limits this to admins.

-- A seller-specific payable account makes seller liabilities traceable.
alter table public.ledger_accounts
  add column if not exists seller_id uuid references public.profiles(id);
create unique index if not exists ledger_accounts_one_seller_payable
  on public.ledger_accounts(seller_id) where seller_id is not null;

create unique index if not exists ledger_transactions_reference_unique
  on public.ledger_transactions(reference_type, reference_id)
  where reference_id is not null;

-- Customers can create unpaid order drafts only. Prices, seller IDs, and totals
-- are read from published products inside the database, never trusted from browser input.
create or replace function public.create_order(p_items jsonb)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_customer uuid := auth.uid();
  v_order_id uuid;
  v_role public.account_role;
  v_active boolean;
  v_item record;
  v_subtotal numeric := 0;
  v_line numeric;
begin
  if v_customer is null then raise exception 'Authentication required'; end if;
  select role,is_active into v_role,v_active from public.profiles where id=v_customer;
  if not found or v_active is distinct from true or v_role <> 'customer' then
    raise exception 'Active customer account required';
  end if;
  if p_items is null or jsonb_typeof(p_items) is distinct from 'array' then
    raise exception 'Order items must be a JSON array';
  end if;
  if jsonb_array_length(p_items) < 1 or jsonb_array_length(p_items) > 20 then
    raise exception 'Order must contain between 1 and 20 items';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)
    where x.product_id is null or x.quantity is null or x.quantity < 1 or x.quantity > 20
  ) then raise exception 'Invalid product or quantity'; end if;
  if (select count(*) from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer))
     <> (select count(distinct product_id) from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)) then
    raise exception 'Duplicate product IDs are not allowed'; end if;

  for v_item in
    select x.product_id,x.quantity,p.seller_id,p.title,p.price_minor,p.currency,p.delivery_type
    from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)
    join public.products p on p.id=x.product_id
    join public.profiles seller_profile
      on seller_profile.id=p.seller_id
     and seller_profile.role='seller'
     and seller_profile.is_active=true
    where p.status='published'
    order by p.id
    for share of p, seller_profile
  loop
    if v_item.seller_id=v_customer then raise exception 'You cannot purchase your own listing'; end if;
    if v_item.currency <> 'BDT' then raise exception 'Unsupported currency'; end if;
    v_line := v_item.price_minor::numeric * v_item.quantity;
    if v_line > 9000000000000000 then raise exception 'Order amount exceeds supported limit'; end if;
    v_subtotal := v_subtotal + v_line;
  end loop;

  if (select count(*) from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer))
     <> (select count(*) from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)
         join public.products p on p.id=x.product_id and p.status='published'
         join public.profiles seller_profile on seller_profile.id=p.seller_id
           and seller_profile.role='seller' and seller_profile.is_active=true) then
    raise exception 'One or more products are unavailable'; end if;
  if v_subtotal <= 0 or v_subtotal > 9000000000000000 then
    raise exception 'Order total must be greater than zero and within supported limit';
  end if;

  insert into public.orders(customer_id,status,currency,subtotal_minor,commission_minor,total_minor)
  values(v_customer,'pending_payment','BDT',v_subtotal::bigint,0,v_subtotal::bigint)
  returning id into v_order_id;

  insert into public.order_items(order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor)
  select v_order_id,p.id,p.seller_id,p.title,p.price_minor,x.quantity,
         (p.price_minor::numeric*x.quantity)::bigint
  from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)
  join public.products p on p.id=x.product_id and p.status='published';

  return v_order_id;
end $$;
revoke all on function public.create_order(jsonb) from public, anon;
grant execute on function public.create_order(jsonb) to authenticated;

create or replace function public.cancel_unpaid_order(p_order_id uuid)
returns boolean
language plpgsql security definer set search_path = ''
as $$
declare v_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  update public.orders
     set status='cancelled',updated_at=now()
   where id=p_order_id and customer_id=auth.uid() and status='pending_payment';
  get diagnostics v_count = row_count;
  return v_count=1;
end $$;
revoke all on function public.cancel_unpaid_order(uuid) from public, anon;
grant execute on function public.cancel_unpaid_order(uuid) to authenticated;

-- Private storage. Object names must begin with the product UUID folder.
insert into storage.buckets(id,name,public,file_size_limit)
values('takiya-product-files','takiya-product-files',false,52428800)
on conflict(id) do update set public=false,file_size_limit=52428800;

create table if not exists public.product_files (
  product_id uuid primary key references public.products(id) on delete cascade,
  bucket_id text not null default 'takiya-product-files' check (bucket_id='takiya-product-files'),
  object_path text not null unique,
  original_name text not null,
  mime_type text not null,
  byte_size bigint not null check (byte_size between 1 and 52428800),
  uploaded_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);
alter table public.product_files enable row level security;
drop policy if exists product_files_owner_admin_read on public.product_files;
create policy product_files_owner_admin_read on public.product_files
for select to authenticated using (
  public.is_admin() or uploaded_by=(select auth.uid())
);
drop policy if exists product_files_seller_insert on public.product_files;
create policy product_files_seller_insert on public.product_files
for insert to authenticated with check (
  uploaded_by=(select auth.uid())
  and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id=product_id and p.seller_id=(select auth.uid())
      and p.delivery_type='digital_file'
      and p.status in ('draft','pending_review','rejected')
      and s.role='seller' and s.is_active=true)
  and object_path like product_id::text || '/%'
);
drop policy if exists product_files_seller_update on public.product_files;
create policy product_files_seller_update on public.product_files
for update to authenticated using (
  uploaded_by=(select auth.uid()) and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id=product_id and p.seller_id=(select auth.uid())
      and p.status in ('draft','pending_review','rejected')
      and s.role='seller' and s.is_active=true)
) with check (
  uploaded_by=(select auth.uid()) and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id=product_id and p.seller_id=(select auth.uid())
      and p.status in ('draft','pending_review','rejected')
      and s.role='seller' and s.is_active=true)
  and object_path like product_id::text || '/%'
);
revoke all on public.product_files from anon;
grant select,insert,update on public.product_files to authenticated;

-- Storage object access: seller owns upload; buyer can read only after a verified paid order.
drop policy if exists takiyah_private_upload on storage.objects;
create policy takiyah_private_upload on storage.objects
for insert to authenticated with check (
  bucket_id='takiya-product-files'
  and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1]
      and p.seller_id=(select auth.uid()) and p.delivery_type='digital_file'
      and p.status in ('draft','pending_review','rejected')
      and s.role='seller' and s.is_active=true)
);
-- Storage RLS cannot directly inspect buyer payment rows because payment_records
-- is admin-readable only. This narrowly scoped SECURITY DEFINER predicate rechecks
-- current buyer entitlement without exposing payment metadata to the browser.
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
      and pr.status='verified'
      and pr.amount_minor=o.total_minor
      and pr.currency=o.currency
      and p.id=v_product_id
      and p.delivery_type='digital_file'
      and p.status='published'
      and seller_profile.role='seller'
      and seller_profile.is_active=true
  );
end $$;
revoke all on function public.can_read_digital_product_file(text) from public,anon;
grant execute on function public.can_read_digital_product_file(text) to authenticated;

drop policy if exists takiyah_private_read on storage.objects;
create policy takiyah_private_read on storage.objects
for select to authenticated using (
  bucket_id='takiya-product-files'
  and (
    exists(select 1 from public.products p
      where p.id::text=(storage.foldername(name))[1] and p.seller_id=(select auth.uid()))
    or public.is_admin()
    or public.can_read_digital_product_file((storage.foldername(name))[1])
  )
);
drop policy if exists takiyah_private_update on storage.objects;
create policy takiyah_private_update on storage.objects
for update to authenticated using (
  bucket_id='takiya-product-files'
  and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1] and p.seller_id=(select auth.uid())
      and p.status in ('draft','pending_review','rejected')
      and s.role='seller' and s.is_active=true)
) with check (
  bucket_id='takiya-product-files'
  and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1] and p.seller_id=(select auth.uid())
      and p.status in ('draft','pending_review','rejected')
      and s.role='seller' and s.is_active=true)
);
drop policy if exists takiyah_private_delete on storage.objects;
create policy takiyah_private_delete on storage.objects
for delete to authenticated using (
  bucket_id='takiya-product-files'
  and exists(select 1 from public.products p
    join public.profiles s on s.id=p.seller_id
    where p.id::text=(storage.foldername(name))[1] and p.seller_id=(select auth.uid())
      and p.status in ('draft','pending_review','rejected')
      and s.role='seller' and s.is_active=true)
);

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
  join public.profiles seller_profile on seller_profile.id=p.seller_id
  where f.product_id=p_product_id
    and p.delivery_type='digital_file'
    and p.status='published'
    and seller_profile.role='seller'
    and seller_profile.is_active=true
    and exists(
      select 1
      from public.orders o
      join public.order_items oi on oi.order_id=o.id
      join public.payment_records pr on pr.order_id=o.id
      where o.customer_id=auth.uid()
        and o.status in ('paid','processing','completed')
        and pr.status='verified'
        and pr.amount_minor=o.total_minor
        and pr.currency=o.currency
        and oi.product_id=p_product_id
    );
  if not found then raise exception 'No paid entitlement or file available'; end if;
end $$;
revoke all on function public.get_entitled_product_file(uuid) from public, anon;
grant execute on function public.get_entitled_product_file(uuid) to authenticated;

-- Listing approval is blocked until digital products have a private file record.
create or replace function public.review_product_listing(
  p_product_id uuid,p_approve boolean,p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
declare v_delivery text;
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  select delivery_type into v_delivery from public.products
   where id=p_product_id and status='pending_review' for update;
  if not found then raise exception 'Pending listing not found'; end if;
  if p_approve and v_delivery='digital_file'
     and not exists(select 1 from public.product_files where product_id=p_product_id) then
    raise exception 'Upload and register the private product file before approval';
  end if;
  update public.products
    set status=case when p_approve then 'published'::public.listing_status else 'rejected'::public.listing_status end,
        rejection_note=case when p_approve then null else p_note end,
        published_at=case when p_approve then now() else null end,
        updated_at=now()
    where id=p_product_id;
end $$;
revoke all on function public.review_product_listing(uuid,boolean,text) from public,anon;
grant execute on function public.review_product_listing(uuid,boolean,text) to authenticated;

-- This is the only payment-to-ledger entry point. It must be called by a trusted
-- backend with the service_role JWT AFTER verifying the provider's webhook signature,
-- order reference, amount, currency, and idempotency. Never expose service_role to clients.
create or replace function public.record_verified_order_payment(
  p_order_id uuid,p_provider text,p_provider_reference text,p_amount_minor bigint,p_commission_minor bigint,p_currency text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_order public.orders%rowtype;
  v_payment_id uuid;
  v_tx_id uuid;
  v_clearing uuid;
  v_commission_account uuid;
  v_seller record;
  v_seller_account uuid;
  v_seller_count integer;
  v_seller_commission bigint;
  v_seller_gross bigint;
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Trusted payment backend required';
  end if;
  if p_provider is null or p_provider_reference is null
     or p_amount_minor is null or p_commission_minor is null or p_currency is null
     or length(trim(coalesce(p_provider,''))) < 2
     or length(trim(coalesce(p_provider_reference,''))) < 3
     or upper(trim(p_currency)) <> 'BDT'
     or p_amount_minor <= 0 or p_commission_minor < 0 then
    raise exception 'Invalid verified payment details';
  end if;

  select * into v_order from public.orders where id=p_order_id for update;
  if not found then raise exception 'Order not found'; end if;
  if v_order.status='paid' then
    select id into v_payment_id from public.payment_records
     where order_id=p_order_id and status='verified'
       and provider=p_provider and provider_reference=p_provider_reference
       and amount_minor=p_amount_minor and currency=upper(trim(p_currency))::char(3);
    if v_payment_id is not null then return v_payment_id; end if;
    if exists(select 1 from public.payment_records
      where order_id=p_order_id and status='verified'
        and provider=p_provider and provider_reference=p_provider_reference) then
      raise exception 'Payment retry details do not match the original verified record';
    end if;
    raise exception 'Order already paid with a different payment reference';
  end if;
  if v_order.status <> 'pending_payment' then raise exception 'Order is not awaiting payment'; end if;
  if p_amount_minor <> v_order.total_minor or p_commission_minor > p_amount_minor then
    raise exception 'Verified amount or commission does not match order';
  end if;

  insert into public.payment_records(order_id,provider,provider_reference,amount_minor,currency,status)
  values(p_order_id,trim(p_provider),trim(p_provider_reference),p_amount_minor,'BDT','verified')
  returning id into v_payment_id;

  select id into v_clearing from public.ledger_accounts where code='1000' and is_active;
  select id into v_commission_account from public.ledger_accounts where code='4000' and is_active;
  if v_clearing is null or v_commission_account is null then
    raise exception 'Required ledger accounts are missing or inactive';
  end if;

  insert into public.ledger_transactions(reference_type,reference_id,memo,created_by)
  values('order_payment',p_order_id,'Verified payment for order '||v_order.order_number,null)
  returning id into v_tx_id;

  insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
  values(v_tx_id,v_clearing,p_amount_minor,0);

  select count(*) into v_seller_count
  from (select seller_id from public.order_items where order_id=p_order_id group by seller_id) s;
  if v_seller_count=0 then raise exception 'Order has no line items'; end if;
  select coalesce(sum(line_total_minor),0)::bigint into v_seller_gross
  from public.order_items where order_id=p_order_id;
  if v_seller_gross <> v_order.subtotal_minor or v_order.total_minor <> v_order.subtotal_minor then
    raise exception 'Order totals do not reconcile with its line items';
  end if;

  -- Largest-remainder allocation: each seller receives floor(pro-rata share),
  -- then the remaining minor units go to the largest fractional remainders.
  -- This prevents a small final seller from absorbing all rounding remainder.
  for v_seller in
    with seller_gross as (
      select seller_id,sum(line_total_minor)::bigint as gross
      from public.order_items
      where order_id=p_order_id
      group by seller_id
    ),
    base_shares as (
      select seller_id,gross,
             floor(p_commission_minor::numeric*gross/v_order.subtotal_minor)::bigint as base_commission,
             mod(p_commission_minor::numeric*gross,v_order.subtotal_minor::numeric) as remainder_numerator
      from seller_gross
    ),
    ranked_shares as (
      select seller_id,gross,base_commission,
             (p_commission_minor::numeric-sum(base_commission) over ()) as residual_minor_units,
             row_number() over (order by remainder_numerator desc,seller_id) as remainder_rank
      from base_shares
    )
    select seller_id,gross,
           base_commission + case when remainder_rank<=residual_minor_units then 1 else 0 end as commission_minor
    from ranked_shares
    order by seller_id
  loop
    v_seller_gross := v_seller.gross;
    v_seller_commission := v_seller.commission_minor;
    if v_seller_commission<0 or v_seller_commission>v_seller_gross then
      raise exception 'Allocated seller commission exceeds seller gross';
    end if;

    insert into public.ledger_accounts(code,name,account_type,seller_id)
    values('SELLER-'||v_seller.seller_id::text,'Seller payable '||v_seller.seller_id::text,'liability',v_seller.seller_id)
    on conflict(seller_id) where seller_id is not null do update set is_active=true
    returning id into v_seller_account;

    if v_seller_gross-v_seller_commission > 0 then
      insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
      values(v_tx_id,v_seller_account,0,v_seller_gross-v_seller_commission);
    end if;
  end loop;

  if p_commission_minor > 0 then
    insert into public.ledger_entries(transaction_id,account_id,debit_minor,credit_minor)
    values(v_tx_id,v_commission_account,0,p_commission_minor);
  end if;

  if not public.ledger_transaction_is_balanced(v_tx_id) then
    raise exception 'Ledger journal is not balanced';
  end if;

  update public.orders set status='paid',commission_minor=p_commission_minor,updated_at=now()
   where id=p_order_id;
  return v_payment_id;
end $$;
revoke all on function public.record_verified_order_payment(uuid,text,text,bigint,bigint,text) from public,anon,authenticated;
grant execute on function public.record_verified_order_payment(uuid,text,text,bigint,bigint,text) to service_role;

-- Keep direct ledger writes unavailable to browser roles.
revoke all on public.payment_records,public.product_files from anon;
revoke insert,update,delete on public.ledger_accounts,public.ledger_transactions,public.ledger_entries from anon,authenticated;

-- Journal history is append-only. Corrections must be represented by new
-- reversing entries, never by editing or deleting posted history.
create or replace function public.reject_ledger_mutation()
returns trigger language plpgsql set search_path = ''
as $$
begin
  raise exception 'Ledger history is immutable; post a reversing transaction instead';
end $$;
revoke all on function public.reject_ledger_mutation() from public,anon,authenticated;
drop trigger if exists ledger_transactions_immutable on public.ledger_transactions;
create trigger ledger_transactions_immutable before update or delete
on public.ledger_transactions for each row execute function public.reject_ledger_mutation();
drop trigger if exists ledger_entries_immutable on public.ledger_entries;
create trigger ledger_entries_immutable before update or delete
on public.ledger_entries for each row execute function public.reject_ledger_mutation();
