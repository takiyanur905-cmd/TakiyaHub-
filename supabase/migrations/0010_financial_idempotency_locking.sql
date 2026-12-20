-- Serialize first-use financial idempotency keys before checking for an existing row.
-- Unique constraints remain the final safeguard; advisory locks make retries return the
-- original record instead of racing into a unique-violation response.
begin;

create or replace function public.request_refund(
  p_payment_id uuid,
  p_amount_paisa bigint,
  p_reason text,
  p_idempotency_key text
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_paid bigint;
  v_used bigint;
  v_customer uuid;
  v_status text;
  v_existing public.refunds%rowtype;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_amount_paisa is null or p_amount_paisa <= 0
     or length(trim(coalesce(p_reason,''))) < 5
     or length(trim(coalesce(p_idempotency_key,''))) < 12 then
    raise exception 'invalid refund request';
  end if;

  perform pg_advisory_xact_lock(hashtext('takiya-refund-key'), hashtext(p_idempotency_key));

  select * into v_existing
    from public.refunds
   where idempotency_key = p_idempotency_key
   for update;

  if found then
    if v_existing.requested_by <> auth.uid()
       or v_existing.payment_id <> p_payment_id
       or v_existing.amount_paisa <> p_amount_paisa then
      raise exception 'idempotency key already used for a different request';
    end if;
    return v_existing.id;
  end if;

  select p.amount_paisa, p.status, o.customer_id
    into v_paid, v_status, v_customer
    from public.payments p
    join public.orders o on o.id = p.order_id
   where p.id = p_payment_id
   for update of p;

  if not found or v_customer <> auth.uid() then raise exception 'payment not found'; end if;
  if v_status <> 'approved' then raise exception 'only approved payments can be refunded'; end if;

  select coalesce(sum(amount_paisa),0) into v_used
    from public.refunds
   where payment_id = p_payment_id and status not in ('rejected','failed');

  if p_amount_paisa > v_paid - v_used then
    raise exception 'refund exceeds remaining captured amount';
  end if;

  insert into public.refunds(payment_id,idempotency_key,amount_paisa,reason,requested_by)
  values(p_payment_id,p_idempotency_key,p_amount_paisa,trim(p_reason),auth.uid())
  returning id into v_id;

  return v_id;
end;
$$;

create or replace function public.request_seller_payout(
  p_amount_paisa bigint,
  p_method text,
  p_destination_masked text,
  p_idempotency_key text
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_available bigint;
  v_seller_status text;
  v_reserved bigint;
  v_existing public.payouts%rowtype;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_amount_paisa is null or p_amount_paisa <= 0
     or length(trim(coalesce(p_method,''))) < 2
     or length(trim(coalesce(p_destination_masked,''))) < 4
     or length(trim(coalesce(p_idempotency_key,''))) < 12 then
    raise exception 'invalid payout request';
  end if;

  perform pg_advisory_xact_lock(hashtext('takiya-payout-key'), hashtext(p_idempotency_key));

  select * into v_existing
    from public.payouts
   where idempotency_key = p_idempotency_key
   for update;

  if found then
    if v_existing.seller_id <> auth.uid()
       or v_existing.amount_paisa <> p_amount_paisa
       or v_existing.method <> trim(p_method)
       or v_existing.destination_masked <> trim(p_destination_masked) then
      raise exception 'idempotency key already used for a different request';
    end if;
    return v_existing.id;
  end if;

  select verification_status into v_seller_status
    from public.seller_profiles
   where user_id = auth.uid()
   for update;
  if coalesce(v_seller_status,'') <> 'approved' then
    raise exception 'seller verification required';
  end if;

  select coalesce(sum(amount_paisa),0) into v_available
    from public.commissions
   where seller_id = auth.uid() and status = 'approved';

  select coalesce(sum(amount_paisa),0) into v_reserved
    from public.payouts
   where seller_id = auth.uid()
     and status in ('requested','under_review','approved','processing','paid');

  if p_amount_paisa > v_available - v_reserved then
    raise exception 'payout exceeds available approved earnings';
  end if;

  insert into public.payouts(seller_id,idempotency_key,amount_paisa,method,destination_masked)
  values(auth.uid(),p_idempotency_key,p_amount_paisa,trim(p_method),trim(p_destination_masked))
  returning id into v_id;

  return v_id;
end;
$$;

revoke all on function public.request_refund(uuid,bigint,text,text) from public,anon;
grant execute on function public.request_refund(uuid,bigint,text,text) to authenticated;
revoke all on function public.request_seller_payout(bigint,text,text,text) from public,anon;
grant execute on function public.request_seller_payout(bigint,text,text,text) to authenticated;

commit;
