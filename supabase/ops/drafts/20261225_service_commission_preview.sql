-- Draft-only Service Marketplace commission policy and estimate.
-- This does not alter payment capture, Seller NET ledger, refunds, or payouts.
-- Commission collection remains structurally disabled until separately approved.
begin;

create table if not exists public.service_commission_policy (
  singleton boolean primary key default true check (singleton=true),
  commission_bps integer not null default 0 check (commission_bps between 0 and 5000),
  preview_enabled boolean not null default false,
  collection_enabled boolean not null default false check (collection_enabled=false),
  updated_by uuid references public.profiles(id) on delete set null,
  updated_at timestamptz not null default now()
);

insert into public.service_commission_policy(singleton,commission_bps,preview_enabled,collection_enabled)
values(true,0,false,false)
on conflict(singleton) do nothing;

alter table public.service_commission_policy enable row level security;
revoke all on public.service_commission_policy from public,anon,authenticated;
grant select(singleton,commission_bps,preview_enabled,collection_enabled,updated_at)
  on public.service_commission_policy to authenticated;

drop policy if exists service_commission_policy_admin_read on public.service_commission_policy;
create policy service_commission_policy_admin_read on public.service_commission_policy
for select to authenticated using (public.is_admin());

create or replace function public.manage_service_commission_policy(
  p_commission_bps integer,
  p_preview_enabled boolean
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_commission_bps is null or p_commission_bps not between 0 and 5000 then
    raise exception 'Service commission preview rate must be 0–5000 basis points';
  end if;
  if p_preview_enabled is null then raise exception 'Preview status is required'; end if;
  update public.service_commission_policy
     set commission_bps=p_commission_bps,
         preview_enabled=p_preview_enabled,
         collection_enabled=false,
         updated_by=auth.uid(),
         updated_at=now()
   where singleton=true;
  if not found then raise exception 'Service commission policy row is missing'; end if;
end $$;
revoke all on function public.manage_service_commission_policy(integer,boolean) from public,anon,service_role;
grant execute on function public.manage_service_commission_policy(integer,boolean) to authenticated;

create or replace function public.get_service_commission_preview(p_order_id uuid)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_order public.orders%rowtype;
  v_policy public.service_commission_policy%rowtype;
  v_service_gross bigint;
  v_non_service_gross bigint;
  v_bps integer;
  v_fee bigint;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_order from public.orders where id=p_order_id;
  if not found then raise exception 'Order not found'; end if;
  if not (
    v_order.customer_id=auth.uid()
    or public.is_admin()
    or exists(select 1 from public.order_items oi where oi.order_id=p_order_id and oi.seller_id=auth.uid())
  ) then raise exception 'Order access denied'; end if;
  if v_order.status<>'pending_payment' then
    raise exception 'Commission preview is available only for unpaid order drafts';
  end if;
  select * into v_policy from public.service_commission_policy where singleton=true;
  if not found then raise exception 'Service commission policy is unavailable'; end if;

  select coalesce(sum(oi.line_total_minor) filter (where p.delivery_type='service'),0)::bigint
    into v_service_gross
    from public.order_items oi
    join public.products p on p.id=oi.product_id
   where oi.order_id=p_order_id;
  if v_service_gross<0 or v_service_gross>v_order.subtotal_minor then
    raise exception 'Service line totals do not reconcile with the order';
  end if;
  v_non_service_gross:=v_order.subtotal_minor-v_service_gross;
  v_bps:=case when v_policy.preview_enabled then v_policy.commission_bps else 0 end;
  v_fee:=floor(v_service_gross::numeric*v_bps/10000)::bigint;

  return jsonb_build_object(
    'order_id',p_order_id,
    'status',v_order.status,
    'currency',v_order.currency,
    'service_gross_minor',v_service_gross,
    'non_service_gross_minor',v_non_service_gross,
    'commission_bps',v_bps,
    'estimated_service_fee_minor',v_fee,
    'estimated_service_provider_net_minor',v_service_gross-v_fee,
    'estimated_total_seller_net_minor',v_order.subtotal_minor-v_fee,
    'preview_enabled',v_policy.preview_enabled,
    'collection_enabled',false,
    'preview_only',true
  );
end $$;
revoke all on function public.get_service_commission_preview(uuid) from public,anon,service_role;
grant execute on function public.get_service_commission_preview(uuid) to authenticated;

drop trigger if exists service_commission_policy_updated_at on public.service_commission_policy;
create trigger service_commission_policy_updated_at before update on public.service_commission_policy
for each row execute function public.set_updated_at();

commit;
