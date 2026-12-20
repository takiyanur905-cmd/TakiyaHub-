-- Seller-facing commission statement: one source for earned, adjusted, reserved and paid balances.
begin;

create or replace function public.seller_commission_statement()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid := auth.uid();
  v_result jsonb;
begin
  if v_user is null then raise exception 'authentication required'; end if;
  if not exists(select 1 from public.user_roles where user_id=v_user and role='seller') then
    raise exception 'seller role required';
  end if;

  select jsonb_build_object(
    'generated_at', now(),
    'totals', jsonb_build_object(
      'pending_paisa', coalesce((select sum(amount_paisa) from public.commissions where seller_id=v_user and status='pending'),0),
      'approved_gross_paisa', coalesce((select sum(amount_paisa) from public.commissions where seller_id=v_user and status='approved'),0),
      'approved_adjustments_paisa', coalesce((select sum(ca.amount_paisa) from public.commission_adjustments ca join public.commissions c on c.id=ca.commission_id where c.seller_id=v_user and c.status='approved'),0),
      'paid_commission_paisa', coalesce((select sum(amount_paisa) from public.commissions where seller_id=v_user and status='paid'),0),
      'payout_reserved_paisa', coalesce((select sum(amount_paisa) from public.payouts where seller_id=v_user and status in ('requested','under_review','approved','processing')),0),
      'payout_paid_paisa', coalesce((select sum(amount_paisa) from public.payouts where seller_id=v_user and status='paid'),0),
      'available_paisa', greatest(
        coalesce((select sum(amount_paisa) from public.commissions where seller_id=v_user and status='approved'),0)
        - coalesce((select sum(ca.amount_paisa) from public.commission_adjustments ca join public.commissions c on c.id=ca.commission_id where c.seller_id=v_user and c.status='approved'),0)
        - coalesce((select sum(amount_paisa) from public.payouts where seller_id=v_user and status in ('requested','under_review','approved','processing','paid')),0),0)
    ),
    'items', coalesce((
      select jsonb_agg(jsonb_build_object(
        'commission_id',c.id,'order_id',c.order_id,'amount_paisa',c.amount_paisa,
        'adjustments_paisa',coalesce(a.adjusted,0),'net_paisa',greatest(c.amount_paisa-coalesce(a.adjusted,0),0),
        'rate_bps',c.rate_bps,'status',c.status,'created_at',c.created_at
      ) order by c.created_at desc)
      from public.commissions c
      left join lateral (select sum(ca.amount_paisa) adjusted from public.commission_adjustments ca where ca.commission_id=c.id) a on true
      where c.seller_id=v_user
    ),'[]'::jsonb)
  ) into v_result;
  return v_result;
end;
$$;

revoke all on function public.seller_commission_statement() from public, anon;
grant execute on function public.seller_commission_statement() to authenticated;

commit;
