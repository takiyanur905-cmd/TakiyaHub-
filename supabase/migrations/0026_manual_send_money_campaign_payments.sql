-- Staging-first manual Send Money instructions for campaign checkout.
-- Records a customer-submitted provider + transaction ID for finance review.
-- This does not claim gateway verification or move funds automatically.

drop function if exists public.submit_campaign_payment_evidence(uuid,text,text);

create or replace function public.submit_campaign_manual_payment(
  p_payment_id uuid,
  p_payment_method text,
  p_transaction_id text
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_payment public.payments%rowtype;
  v_customer uuid;
  v_campaign_type text;
  v_method text := lower(trim(coalesce(p_payment_method,'')));
  v_transaction_id text := trim(coalesce(p_transaction_id,''));
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;

  if v_method not in ('bkash','rocket','nagad')
     or length(v_transaction_id) < 4
     or length(v_transaction_id) > 200 then
    raise exception 'valid payment method and transaction ID required';
  end if;

  select p.* into v_payment
  from public.payments p
  where p.id = p_payment_id
  for update;

  if not found then
    raise exception 'payment not found';
  end if;

  select o.customer_id, o.metadata->>'billable_type'
    into v_customer, v_campaign_type
  from public.orders o
  where o.id = v_payment.order_id;

  if v_customer is distinct from auth.uid() then
    raise exception 'payment not found';
  end if;

  if v_campaign_type not in ('advertising','sponsored_promotion')
     or v_payment.provider <> 'manual_review' then
    raise exception 'not a campaign payment';
  end if;

  if v_payment.status <> 'pending' then
    raise exception 'payment is not awaiting evidence';
  end if;

  update public.payments
  set provider = 'manual_' || v_method,
      provider_reference = v_transaction_id,
      evidence_uri = 'manual-payment://' || v_method || '/transaction-submitted',
      status = 'submitted'
  where id = p_payment_id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,after_data)
  values (
    auth.uid(),
    'campaign.payment.manual_send_money_submitted',
    'payment',
    p_payment_id,
    jsonb_build_object(
      'payment_method',v_method,
      'transaction_id',v_transaction_id,
      'campaign_type',v_campaign_type
    )
  );
end;
$function$;

revoke all on function public.submit_campaign_manual_payment(uuid,text,text) from public, anon;
grant execute on function public.submit_campaign_manual_payment(uuid,text,text) to authenticated;
