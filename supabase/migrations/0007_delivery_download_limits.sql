-- Enforce digital delivery expiry and download limits atomically.
begin;

create or replace function public.claim_digital_product_download(p_delivery_id uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_path text;
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;

  update public.digital_product_deliveries
     set download_count = download_count + 1
   where id = p_delivery_id
     and customer_id = auth.uid()
     and (expires_at is null or expires_at > now())
     and download_count < download_limit
  returning storage_object_path into v_path;

  if v_path is null then
    raise exception 'delivery unavailable or download limit reached';
  end if;

  return v_path;
end;
$$;

revoke all on function public.claim_digital_product_download(uuid) from public, anon;
grant execute on function public.claim_digital_product_download(uuid) to authenticated;

commit;
