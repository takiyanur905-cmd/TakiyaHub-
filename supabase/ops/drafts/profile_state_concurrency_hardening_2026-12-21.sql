-- DRAFT ONLY: serialize account-state checks against concurrent Admin deactivation.
-- Apply to disposable PostgreSQL only; do not replay/edit already-applied migrations.
-- Both RPCs take a row-level SHARE lock on the authoritative profile row so an
-- account deactivation cannot commit between the active-state check and action.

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
  select role,is_active into v_role,v_active
    from public.profiles where id=v_customer
    for share;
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

create or replace function public.review_product_listing(
  p_product_id uuid,p_approve boolean,p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_delivery text;
  v_seller_id uuid;
  v_seller_active boolean;
  v_file_path text;
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_note is not null and length(trim(p_note)) > 500 then
    raise exception 'Review note must be 500 characters or fewer';
  end if;
  if not p_approve and length(trim(coalesce(p_note,''))) < 5 then
    raise exception 'A rejection reason of at least 5 characters is required';
  end if;

  select delivery_type,seller_id into v_delivery,v_seller_id
  from public.products
  where id=p_product_id and status='pending_review'
  for update;
  if not found then raise exception 'Pending listing not found'; end if;

  -- Lock the authoritative seller row until listing moderation commits.
  select (role='seller' and is_active=true) into v_seller_active
  from public.profiles where id=v_seller_id
  for share;
  if p_approve and v_seller_active is distinct from true then
    raise exception 'Only an active approved seller can publish a listing';
  end if;

  if p_approve and v_delivery='digital_file' then
    select f.object_path into v_file_path
    from public.product_files f
    join storage.objects o
      on o.bucket_id=f.bucket_id and o.name=f.object_path
    where f.product_id=p_product_id
      and f.uploaded_by=v_seller_id
      and f.bucket_id='takiya-product-files'
      and f.object_path like p_product_id::text || '/%'
    limit 1;
    if v_file_path is null then
      raise exception 'A real private Storage object must exist before digital listing approval';
    end if;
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
