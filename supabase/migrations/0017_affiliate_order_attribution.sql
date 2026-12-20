-- Connect affiliate referrals to paid orders and refund-adjusted affiliate earnings.
begin;

create table if not exists public.affiliate_commissions (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.orders(id),
  click_id uuid not null references public.affiliate_clicks(id),
  program_id uuid not null references public.affiliate_programs(id),
  referrer_user_id uuid not null references auth.users(id),
  amount_paisa bigint not null check(amount_paisa >= 0),
  rate_bps integer not null check(rate_bps between 0 and 10000),
  status text not null default 'approved' check(status in ('approved','reversed')),
  created_at timestamptz not null default now()
);

create table if not exists public.affiliate_commission_adjustments (
  id uuid primary key default gen_random_uuid(),
  commission_id uuid not null references public.affiliate_commissions(id),
  refund_id uuid not null references public.refunds(id),
  amount_paisa bigint not null check(amount_paisa > 0),
  reason text not null,
  created_at timestamptz not null default now(),
  unique(commission_id,refund_id)
);

create unique index if not exists affiliate_clicks_converted_order_uidx
  on public.affiliate_clicks(converted_order_id) where converted_order_id is not null;
create index if not exists affiliate_commissions_referrer_created_idx
  on public.affiliate_commissions(referrer_user_id,created_at desc);

drop policy if exists affiliate_programs_read_active on public.affiliate_programs;
create policy affiliate_programs_read_active on public.affiliate_programs
  for select to authenticated using(status='active');

alter table public.affiliate_commissions enable row level security;
alter table public.affiliate_commission_adjustments enable row level security;
drop policy if exists affiliate_commissions_read_owner on public.affiliate_commissions;
create policy affiliate_commissions_read_owner on public.affiliate_commissions
  for select to authenticated using(referrer_user_id=auth.uid() or public.has_any_role(array['super_admin','finance_admin','analyst']));
drop policy if exists affiliate_adjustments_read_owner on public.affiliate_commission_adjustments;
create policy affiliate_adjustments_read_owner on public.affiliate_commission_adjustments
  for select to authenticated using(
    exists(select 1 from public.affiliate_commissions c where c.id=commission_id and c.referrer_user_id=auth.uid())
    or public.has_any_role(array['super_admin','finance_admin','analyst'])
  );

drop policy if exists affiliate_clicks_read_referrer on public.affiliate_clicks;
create policy affiliate_clicks_read_referrer on public.affiliate_clicks
  for select to authenticated using(referrer_user_id=auth.uid());

create or replace function public.create_affiliate_click(p_program_id uuid,p_click_token_hash text)
returns uuid language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_id uuid; v_owner uuid; v_status text;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_click_token_hash !~ '^[a-f0-9]{64}$' then raise exception 'invalid click token hash'; end if;
  select owner_id,status into v_owner,v_status from public.affiliate_programs where id=p_program_id;
  if not found or v_status<>'active' then raise exception 'affiliate program unavailable'; end if;
  if v_owner=auth.uid() then raise exception 'self referral is not allowed'; end if;
  insert into public.affiliate_clicks(program_id,referrer_user_id,click_token_hash)
  values(p_program_id,auth.uid(),p_click_token_hash) returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.attribute_affiliate_order(p_order_id uuid,p_click_token_hash text)
returns uuid language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_click public.affiliate_clicks%rowtype; v_owner uuid; v_status text; v_existing uuid;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_click_token_hash !~ '^[a-f0-9]{64}$' then raise exception 'invalid click token hash'; end if;
  select * into v_click from public.affiliate_clicks
    where click_token_hash=p_click_token_hash for update;
  if not found or v_click.referrer_user_id is null or v_click.referrer_user_id=auth.uid() then
    raise exception 'affiliate attribution unavailable';
  end if;
  select owner_id,status into v_owner,v_status from public.affiliate_programs where id=v_click.program_id;
  if v_status<>'active' or v_owner=auth.uid() then raise exception 'affiliate program unavailable'; end if;
  if not exists(select 1 from public.orders where id=p_order_id and customer_id=auth.uid()
    and status in ('pending','awaiting_payment')) then raise exception 'eligible customer order not found'; end if;
  if v_click.converted_order_id is not null then
    if v_click.converted_order_id=p_order_id then return v_click.id; end if;
    raise exception 'affiliate click already attributed';
  end if;
  if exists(select 1 from public.affiliate_clicks where converted_order_id=p_order_id) then
    raise exception 'order already has affiliate attribution';
  end if;
  update public.affiliate_clicks set converted_order_id=p_order_id where id=v_click.id;
  return v_click.id;
end;
$$;

create or replace function public.create_affiliate_commission_after_payment()
returns trigger language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_click public.affiliate_clicks%rowtype; v_rate integer; v_amount bigint;
begin
  if old.status is distinct from new.status and new.status='paid' then
    select ac.* into v_click
      from public.affiliate_clicks ac
      join public.affiliate_programs ap on ap.id=ac.program_id
     where ac.converted_order_id=new.id and ap.status='active'
     for update of ac;
    if found and v_click.referrer_user_id is not null then
      select ap.commission_bps into v_rate from public.affiliate_programs ap where ap.id=v_click.program_id;
      v_amount:=floor((new.total_paisa::numeric*v_rate)/10000)::bigint;
      insert into public.affiliate_commissions(order_id,click_id,program_id,referrer_user_id,amount_paisa,rate_bps)
      values(new.id,v_click.id,v_click.program_id,v_click.referrer_user_id,v_amount,v_rate)
      on conflict(order_id) do nothing;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists orders_affiliate_commission_after_paid on public.orders;
create trigger orders_affiliate_commission_after_paid
after update of status on public.orders
for each row execute function public.create_affiliate_commission_after_payment();

create or replace function public.adjust_affiliate_commission_after_refund()
returns trigger language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_payment public.payments%rowtype; v_commission public.affiliate_commissions%rowtype;
  v_adjustment bigint; v_prior_adjustment bigint; v_completed_refunds bigint; v_target_adjustment bigint;
begin
  if old.status is distinct from new.status and new.status='completed' then
    select * into v_payment from public.payments where id=new.payment_id;
    if found and v_payment.amount_paisa>0 then
      select * into v_commission from public.affiliate_commissions where order_id=v_payment.order_id for update;
      if found then
        select coalesce(sum(amount_paisa),0) into v_prior_adjustment
          from public.affiliate_commission_adjustments where commission_id=v_commission.id;
        select coalesce(sum(amount_paisa),0) into v_completed_refunds
          from public.refunds where payment_id=v_payment.id and status='completed';
        v_target_adjustment:=floor((v_commission.amount_paisa::numeric
          * least(v_completed_refunds,v_payment.amount_paisa))/v_payment.amount_paisa)::bigint;
        v_adjustment:=greatest(least(v_target_adjustment,v_commission.amount_paisa)-v_prior_adjustment,0);
        if v_adjustment>0 then
          insert into public.affiliate_commission_adjustments(commission_id,refund_id,amount_paisa,reason)
          values(v_commission.id,new.id,v_adjustment,'Pro-rata adjustment for completed customer refund')
          on conflict(commission_id,refund_id) do nothing;
          if (select coalesce(sum(amount_paisa),0) from public.affiliate_commission_adjustments where commission_id=v_commission.id)>=v_commission.amount_paisa then
            update public.affiliate_commissions set status='reversed' where id=v_commission.id;
          end if;
        end if;
      end if;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists refunds_adjust_affiliate_commission on public.refunds;
create trigger refunds_adjust_affiliate_commission
after update of status on public.refunds
for each row execute function public.adjust_affiliate_commission_after_refund();

create or replace function public.affiliate_commission_statement()
returns jsonb language plpgsql stable security definer set search_path=public,pg_temp
as $$
declare v_user uuid:=auth.uid(); v_result jsonb;
begin
  if v_user is null then raise exception 'authentication required'; end if;
  select jsonb_build_object(
    'generated_at',now(),
    'totals',jsonb_build_object(
      'approved_gross_paisa',coalesce((select sum(amount_paisa) from public.affiliate_commissions where referrer_user_id=v_user and status='approved'),0),
      'adjustments_paisa',coalesce((select sum(a.amount_paisa) from public.affiliate_commission_adjustments a join public.affiliate_commissions c on c.id=a.commission_id where c.referrer_user_id=v_user),0),
      'net_approved_paisa',greatest(
        coalesce((select sum(amount_paisa) from public.affiliate_commissions where referrer_user_id=v_user and status='approved'),0)
        - coalesce((select sum(a.amount_paisa) from public.affiliate_commission_adjustments a join public.affiliate_commissions c on c.id=a.commission_id where c.referrer_user_id=v_user),0),0),
      'reversed_gross_paisa',coalesce((select sum(amount_paisa) from public.affiliate_commissions where referrer_user_id=v_user and status='reversed'),0)
    ),
    'items',coalesce((select jsonb_agg(jsonb_build_object(
      'commission_id',c.id,'order_id',c.order_id,'amount_paisa',c.amount_paisa,
      'adjustments_paisa',coalesce(a.adjusted,0),'net_paisa',greatest(c.amount_paisa-coalesce(a.adjusted,0),0),
      'rate_bps',c.rate_bps,'status',c.status,'created_at',c.created_at
    ) order by c.created_at desc) from public.affiliate_commissions c
      left join lateral(select sum(x.amount_paisa) adjusted from public.affiliate_commission_adjustments x where x.commission_id=c.id) a on true
      where c.referrer_user_id=v_user),'[]'::jsonb)
  ) into v_result;
  return v_result;
end;
$$;

create or replace function public.admin_affiliate_reconciliation()
returns jsonb language plpgsql stable security definer set search_path=public,pg_temp
as $$
begin
  if auth.uid() is null or not public.has_any_role(array['super_admin','finance_admin','analyst']) then
    raise exception 'finance administrator required';
  end if;
  return jsonb_build_object(
    'generated_at',now(),
    'commission_count',(select count(*) from public.affiliate_commissions),
    'approved_gross_paisa',(select coalesce(sum(amount_paisa),0) from public.affiliate_commissions where status='approved'),
    'adjustments_paisa',(select coalesce(sum(amount_paisa),0) from public.affiliate_commission_adjustments),
    'net_payable_paisa',greatest(
      (select coalesce(sum(amount_paisa),0) from public.affiliate_commissions where status='approved')
      -(select coalesce(sum(amount_paisa),0) from public.affiliate_commission_adjustments),0),
    'unmatched_converted_clicks',(select count(*) from public.affiliate_clicks ac
      where ac.converted_order_id is not null and not exists(select 1 from public.affiliate_commissions c where c.order_id=ac.converted_order_id and c.click_id=ac.id))
  );
end;
$$;

revoke all on function public.create_affiliate_click(uuid,text) from public,anon;
revoke all on function public.attribute_affiliate_order(uuid,text) from public,anon;
revoke all on function public.affiliate_commission_statement() from public,anon;
revoke all on function public.admin_affiliate_reconciliation() from public,anon;
grant execute on function public.create_affiliate_click(uuid,text) to authenticated;
grant execute on function public.attribute_affiliate_order(uuid,text) to authenticated;
grant execute on function public.affiliate_commission_statement() to authenticated;
grant execute on function public.admin_affiliate_reconciliation() to authenticated;

commit;
