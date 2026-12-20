-- Prevent sellers from bypassing moderation or modifying delivery data after upload.
-- Sellers may only transition an unchanged, owned draft to pending_review.
-- Authorized listing moderators use the SECURITY DEFINER moderation RPC.
create or replace function public.guard_digital_product_seller_updates()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $function$
begin
  if auth.uid() is null then
    return new;
  end if;

  if public.has_any_role(array['super_admin','content_admin','seller_admin']) then
    return new;
  end if;

  if old.seller_id <> auth.uid()
     or new.seller_id <> old.seller_id
     or old.status <> 'draft'
     or new.status not in ('draft','pending_review')
     or (to_jsonb(new) - 'status') is distinct from (to_jsonb(old) - 'status') then
    raise exception 'seller may only submit an unchanged owned draft for review';
  end if;

  return new;
end;
$function$;

revoke all on function public.guard_digital_product_seller_updates() from public, anon, authenticated;

drop trigger if exists guard_digital_product_seller_updates on public.digital_products;
create trigger guard_digital_product_seller_updates
before update on public.digital_products
for each row execute function public.guard_digital_product_seller_updates();
