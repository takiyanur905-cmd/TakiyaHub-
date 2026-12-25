-- Atomically post a server-verified PortPos payment and finalize its invoice attempt.
-- The existing ledger RPC owns payment/order/ledger posting. This wrapper adds the
-- attempt lock and state transition in the SAME transaction, so failures roll back both.
begin;

create or replace function public.record_verified_portpos_payment(
  p_attempt_id uuid,
  p_invoice_id text,
  p_provider_reference text,
  p_amount_minor bigint
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_attempt public.portpos_payment_attempts%rowtype;
  v_payment_id uuid;
  v_now timestamptz := now();
begin
  if coalesce(auth.jwt()->>'role','') is distinct from 'service_role' then
    raise exception 'Trusted payment backend required';
  end if;

  if p_attempt_id is null
     or p_invoice_id is null
     or length(trim(p_invoice_id)) not between 3 and 100
     or p_provider_reference is null
     or length(trim(p_provider_reference)) not between 3 and 100
     or p_amount_minor is null
     or p_amount_minor <= 0 then
    raise exception 'Invalid PortPos verification details';
  end if;

  -- Serialize duplicate/concurrent IPNs for this exact attempt.
  select * into v_attempt
    from public.portpos_payment_attempts
   where id = p_attempt_id
   for update;

  if not found then raise exception 'PortPos payment attempt not found'; end if;

  if v_attempt.provider_reference <> trim(p_provider_reference)
     or v_attempt.amount_minor <> p_amount_minor
     or v_attempt.currency <> 'BDT'
     or (v_attempt.invoice_id is not null and v_attempt.invoice_id <> trim(p_invoice_id)) then
    raise exception 'PortPos attempt reference, invoice, amount, or currency mismatch';
  end if;

  -- A retry after a committed success is idempotent only for the same exact invoice.
  if v_attempt.status = 'verified' then
    select id into v_payment_id
      from public.payment_records
     where order_id = v_attempt.order_id
       and provider = 'portpos'
       and provider_reference = trim(p_invoice_id)
       and amount_minor = p_amount_minor
       and currency = 'BDT'
       and status = 'verified';
    if v_payment_id is null then
      raise exception 'Verified attempt has no matching verified payment record';
    end if;
    return v_payment_id;
  end if;

  if v_attempt.status not in ('creating','pending','failed','needs_review') then
    raise exception 'PortPos payment attempt is not eligible for verification';
  end if;

  -- The approved accounting policy defines this argument as total Seller NET,
  -- not Marketplace revenue. With no approved commission deduction, Seller NET
  -- equals the full captured BDT amount.
  v_payment_id := public.record_verified_order_payment(
    v_attempt.order_id,
    'portpos',
    trim(p_invoice_id),
    p_amount_minor,
    p_amount_minor,
    'BDT'
  );

  update public.portpos_payment_attempts
     set invoice_id = trim(p_invoice_id),
         status = 'verified',
         provider_status = 'ACCEPTED',
         failure_code = null,
         verified_at = coalesce(verified_at, v_now),
         updated_at = v_now
   where id = p_attempt_id
     and status in ('creating','pending','failed','needs_review');

  if not found then
    raise exception 'PortPos attempt changed before finalization';
  end if;

  return v_payment_id;
end
$$;

revoke all on function public.record_verified_portpos_payment(uuid,text,text,bigint)
  from public, anon, authenticated;
grant execute on function public.record_verified_portpos_payment(uuid,text,text,bigint)
  to service_role;

comment on function public.record_verified_portpos_payment(uuid,text,text,bigint) is
  'Atomically posts a PortPos-verified order payment and marks its server-only invoice attempt verified.';

commit;
