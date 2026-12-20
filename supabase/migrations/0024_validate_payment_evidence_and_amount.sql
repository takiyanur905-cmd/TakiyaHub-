-- A payment can only be approved when evidence exists and the amount equals the order total.
create or replace function public.admin_review_payment(
  p_payment_id uuid,
  p_decision text,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_payment public.payments%rowtype;
  v_order public.orders%rowtype;
begin
  if auth.uid() is null or not public.is_finance_admin() then
    raise exception 'finance administrator required';
  end if;
  if p_decision not in ('approved','rejected')
     or length(trim(coalesce(p_reason,''))) < 5 then
    raise exception 'invalid review decision';
  end if;

  select * into v_payment from public.payments where id = p_payment_id for update;
  if not found or v_payment.status <> 'submitted' then
    raise exception 'payment is not awaiting review';
  end if;

  select * into v_order from public.orders where id = v_payment.order_id for update;
  if not found then raise exception 'payment order not found'; end if;
  if v_order.customer_id = auth.uid() then
    raise exception 'reviewer cannot review own order payment';
  end if;
  if v_order.status not in ('pending','awaiting_payment') then
    raise exception 'order state does not allow payment review';
  end if;
  if p_decision = 'approved' and v_payment.amount_paisa <> v_order.total_paisa then
    raise exception 'payment amount does not match order total';
  end if;
  if p_decision = 'approved'
     and nullif(trim(coalesce(v_payment.evidence_uri,'')),'') is null then
    raise exception 'payment evidence is required before approval';
  end if;

  update public.payments
  set status = p_decision, reviewed_by = auth.uid(), reviewed_at = now()
  where id = p_payment_id;

  if p_decision = 'approved' then
    update public.orders set status = 'paid', updated_at = now() where id = v_order.id;
    if v_order.seller_id is not null and v_order.commission_paisa > 0 then
      insert into public.commissions(order_id,seller_id,amount_paisa,rate_bps,status)
      values(v_order.id,v_order.seller_id,v_order.commission_paisa,null,'approved')
      on conflict(order_id,seller_id) do nothing;
    end if;
  end if;

  insert into public.payment_reviews(payment_id,decision,reviewer_id,reason)
  values(p_payment_id,p_decision,auth.uid(),trim(p_reason));
end;
$function$;

revoke all on function public.admin_review_payment(uuid,text,text) from public, anon;
grant execute on function public.admin_review_payment(uuid,text,text) to authenticated;
