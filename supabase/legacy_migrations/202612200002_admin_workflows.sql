-- TakiyaHub admin workflows: server-side seller/product moderation and user controls.
-- Requires the initial marketplace migration to be applied first.

create or replace function public.admin_review_seller_application(
  p_application_id uuid,
  p_decision text,
  p_note text default null
) returns public.seller_applications
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin uuid := auth.uid();
  v_app public.seller_applications%rowtype;
begin
  if v_admin is null or not public.is_admin() then
    raise exception 'Administrator permission required' using errcode = '42501';
  end if;
  if p_decision not in ('approved','rejected') then
    raise exception 'Decision must be approved or rejected';
  end if;

  select * into v_app
  from public.seller_applications
  where id = p_application_id
  for update;

  if not found then raise exception 'Seller application not found'; end if;
  if v_app.status <> 'pending' then raise exception 'Application has already been reviewed'; end if;

  update public.seller_applications
  set status = p_decision,
      reviewer_id = v_admin,
      review_note = nullif(trim(coalesce(p_note,'')), ''),
      reviewed_at = now()
  where id = p_application_id
  returning * into v_app;

  if p_decision = 'approved' then
    update public.profiles
    set role = 'seller', updated_at = now()
    where id = v_app.user_id and account_status = 'active';
    if not found then raise exception 'Applicant profile is missing or inactive'; end if;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,details)
  values(v_admin,'seller_application_' || p_decision,'seller_application',p_application_id::text,
    jsonb_build_object('user_id',v_app.user_id,'note',v_app.review_note));

  return v_app;
end;
$$;

create or replace function public.admin_review_product(
  p_product_id uuid,
  p_decision text,
  p_note text default null
) returns public.products
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin uuid := auth.uid();
  v_product public.products%rowtype;
begin
  if v_admin is null or not public.is_admin() then
    raise exception 'Administrator permission required' using errcode = '42501';
  end if;
  if p_decision not in ('approved','rejected') then
    raise exception 'Decision must be approved or rejected';
  end if;

  select * into v_product from public.products where id = p_product_id for update;
  if not found then raise exception 'Product not found'; end if;
  if v_product.status not in ('pending','rejected') then
    raise exception 'Product is not awaiting moderation';
  end if;

  update public.products
  set status = p_decision, reviewed_by = v_admin, reviewed_at = now(), updated_at = now()
  where id = p_product_id
  returning * into v_product;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,details)
  values(v_admin,'product_' || p_decision,'product',p_product_id::text,
    jsonb_build_object('seller_id',v_product.seller_id,'note',nullif(trim(coalesce(p_note,'')),'')));

  return v_product;
end;
$$;

create or replace function public.admin_set_user_status(
  p_user_id uuid,
  p_status text,
  p_note text default null
) returns public.profiles
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin uuid := auth.uid();
  v_profile public.profiles%rowtype;
begin
  if v_admin is null or not public.is_admin() then
    raise exception 'Administrator permission required' using errcode = '42501';
  end if;
  if p_status not in ('active','suspended','closed') then
    raise exception 'Invalid account status';
  end if;
  if p_user_id = v_admin then
    raise exception 'Administrator cannot change own account status';
  end if;

  update public.profiles
  set account_status = p_status, updated_at = now()
  where id = p_user_id
  returning * into v_profile;
  if not found then raise exception 'User profile not found'; end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,details)
  values(v_admin,'user_status_' || p_status,'profile',p_user_id::text,
    jsonb_build_object('note',nullif(trim(coalesce(p_note,'')),'')));

  return v_profile;
end;
$$;

revoke all on function public.admin_review_seller_application(uuid,text,text) from public, anon;
revoke all on function public.admin_review_product(uuid,text,text) from public, anon;
revoke all on function public.admin_set_user_status(uuid,text,text) from public, anon;
grant execute on function public.admin_review_seller_application(uuid,text,text) to authenticated;
grant execute on function public.admin_review_product(uuid,text,text) to authenticated;
grant execute on function public.admin_set_user_status(uuid,text,text) to authenticated;

-- Payment-provider webhooks and financial posting are deliberately not enabled here.
-- They must be added only after a provider and its verified webhook/signature contract are selected.
