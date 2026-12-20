-- TakiyaHub security hardening follow-up.
-- Apply after 20261220000100_core_marketplace.sql.
-- Review on a staging project before production.

-- PostgreSQL grants EXECUTE on new functions to PUBLIC by default.
-- Restrict callable RPCs explicitly; trigger-only functions are not client APIs.
revoke all on function public.handle_new_user() from public, anon, authenticated;
revoke all on function public.is_admin() from public, anon;
grant execute on function public.is_admin() to authenticated;

revoke all on function public.apply_as_seller(text,text,text,text) from public, anon;
grant execute on function public.apply_as_seller(text,text,text,text) to authenticated;

revoke all on function public.review_seller_application(uuid,boolean,text) from public, anon;
grant execute on function public.review_seller_application(uuid,boolean,text) to authenticated;

revoke all on function public.review_product_listing(uuid,boolean,text) from public, anon;
grant execute on function public.review_product_listing(uuid,boolean,text) to authenticated;

revoke all on function public.ledger_transaction_is_balanced(uuid) from public, anon, authenticated;

-- Replace seller application RPC with active-account enforcement.
create or replace function public.apply_as_seller(
  p_legal_name text, p_shop_name text, p_description text, p_contact_phone text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_id uuid;
  v_role public.account_role;
  v_active boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  -- Serialize applications per account; this later migration replaces the
  -- earlier RPC, so it must retain the duplicate-pending protection itself.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(auth.uid()::text, 0)
  );

  select role, is_active into v_role, v_active
  from public.profiles where id = auth.uid();

  if not found or v_active is distinct from true then
    raise exception 'Active account required';
  end if;
  if v_role = 'seller' or v_role = 'admin' then
    raise exception 'This account cannot submit a seller application';
  end if;
  if length(trim(coalesce(p_legal_name,''))) < 3
     or length(trim(coalesce(p_shop_name,''))) < 2
     or length(trim(coalesce(p_description,''))) < 20
     or length(trim(coalesce(p_contact_phone,''))) < 7 then
    raise exception 'Please provide complete seller application details';
  end if;
  if exists (
    select 1 from public.seller_applications
    where user_id=auth.uid() and status='pending'
  ) then
    raise exception 'A seller application is already pending review';
  end if;

  insert into public.seller_applications(user_id,legal_name,shop_name,description,contact_phone)
  values(auth.uid(),trim(p_legal_name),trim(p_shop_name),trim(p_description),trim(p_contact_phone))
  returning id into v_id;
  return v_id;
end $$;
revoke all on function public.apply_as_seller(text,text,text,text) from public, anon;
grant execute on function public.apply_as_seller(text,text,text,text) to authenticated;

-- Make all security-definer RPCs use a fixed empty search_path.
-- Fully-qualified object names are used in their bodies.
