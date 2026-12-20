-- Transactional workflows and security hardening for TakiyaHub.
-- All values are BDT paisa. No gateway is assumed or activated.
begin;

create table if not exists public.payment_reviews (
 id uuid primary key default gen_random_uuid(),
 payment_id uuid not null references public.payments(id),
 decision text not null check(decision in ('approved','rejected')),
 reviewer_id uuid not null references auth.users(id),
 reason text not null,
 created_at timestamptz not null default now(),
 unique(payment_id)
);

create table if not exists public.payout_reviews (
 id uuid primary key default gen_random_uuid(),
 payout_id uuid not null references public.payouts(id),
 decision text not null check(decision in ('approved','rejected','paid')),
 reviewer_id uuid not null references auth.users(id),
 reason text not null,
 proof_uri text,
 created_at timestamptz not null default now(),
 unique(payout_id,decision)
);

create table if not exists public.refund_reviews (
 id uuid primary key default gen_random_uuid(),
 refund_id uuid not null references public.refunds(id),
 decision text not null check(decision in ('approved','rejected','completed')),
 reviewer_id uuid not null references auth.users(id),
 reason text not null,
 created_at timestamptz not null default now(),
 unique(refund_id,decision)
);

create or replace function public.is_finance_admin()
returns boolean language sql stable security definer set search_path=public
as $$ select exists(select 1 from public.user_roles where user_id=auth.uid() and role in ('super_admin','finance_admin')); $$;
revoke all on function public.is_finance_admin() from public,anon;
grant execute on function public.is_finance_admin() to authenticated,service_role;

create or replace function public.request_refund(p_payment_id uuid,p_amount_paisa bigint,p_reason text,p_idempotency_key text)
returns uuid language plpgsql security definer set search_path=public
as $$
declare v_id uuid; v_paid bigint; v_used bigint; v_customer uuid; v_status text;
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 if p_amount_paisa<=0 or length(trim(coalesce(p_reason,'')))<5 or length(trim(coalesce(p_idempotency_key,'')))<12 then raise exception 'invalid refund request'; end if;
 select p.amount_paisa,p.status,o.customer_id into v_paid,v_status,v_customer
 from public.payments p join public.orders o on o.id=p.order_id
 where p.id=p_payment_id for update of p;
 if not found or v_customer<>auth.uid() then raise exception 'payment not found'; end if;
 if v_status<>'approved' then raise exception 'only approved payments can be refunded'; end if;
 select coalesce(sum(amount_paisa),0) into v_used from public.refunds where payment_id=p_payment_id and status not in ('rejected','failed');
 if p_amount_paisa>v_paid-v_used then raise exception 'refund exceeds remaining captured amount'; end if;
 insert into public.refunds(payment_id,idempotency_key,amount_paisa,reason,requested_by)
 values(p_payment_id,p_idempotency_key,p_amount_paisa,trim(p_reason),auth.uid())
 on conflict(idempotency_key) do update set idempotency_key=excluded.idempotency_key
 returning id into v_id;
 return v_id;
end $$;
revoke all on function public.request_refund(uuid,bigint,text,text) from public,anon;
grant execute on function public.request_refund(uuid,bigint,text,text) to authenticated;

create or replace function public.request_seller_payout(p_amount_paisa bigint,p_method text,p_destination_masked text,p_idempotency_key text)
returns uuid language plpgsql security definer set search_path=public
as $$
declare v_id uuid; v_available bigint; v_seller_status text; v_reserved bigint;
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 if p_amount_paisa<=0 or length(trim(coalesce(p_method,'')))<2 or length(trim(coalesce(p_destination_masked,'')))<4 or length(trim(coalesce(p_idempotency_key,'')))<12 then raise exception 'invalid payout request'; end if;
 select verification_status into v_seller_status from public.seller_profiles where user_id=auth.uid() for update;
 if v_seller_status<>'approved' then raise exception 'seller verification required'; end if;
 select coalesce(sum(amount_paisa),0) into v_available from public.commissions where seller_id=auth.uid() and status='approved';
 select coalesce(sum(amount_paisa),0) into v_reserved from public.payouts where seller_id=auth.uid() and status in ('requested','under_review','approved','processing','paid');
 if p_amount_paisa>v_available-v_reserved then raise exception 'payout exceeds available approved earnings'; end if;
 insert into public.payouts(seller_id,idempotency_key,amount_paisa,method,destination_masked)
 values(auth.uid(),p_idempotency_key,p_amount_paisa,trim(p_method),trim(p_destination_masked))
 on conflict(idempotency_key) do update set idempotency_key=excluded.idempotency_key
 returning id into v_id;
 return v_id;
end $$;
revoke all on function public.request_seller_payout(bigint,text,text,text) from public,anon;
grant execute on function public.request_seller_payout(bigint,text,text,text) to authenticated;

create or replace function public.admin_review_payment(p_payment_id uuid,p_decision text,p_reason text)
returns void language plpgsql security definer set search_path=public
as $$
declare v_payment public.payments%rowtype; v_order public.orders%rowtype;
begin
 if auth.uid() is null or not public.is_finance_admin() then raise exception 'finance administrator required'; end if;
 if p_decision not in ('approved','rejected') or length(trim(coalesce(p_reason,'')))<5 then raise exception 'invalid review decision'; end if;
 select * into v_payment from public.payments where id=p_payment_id for update;
 if not found or v_payment.status<>'submitted' then raise exception 'payment is not awaiting review'; end if;
 select * into v_order from public.orders where id=v_payment.order_id for update;
 if v_order.status not in ('pending','awaiting_payment') then raise exception 'order state does not allow payment review'; end if;
 update public.payments set status=p_decision,reviewed_by=auth.uid(),reviewed_at=now() where id=p_payment_id;
 if p_decision='approved' then
   update public.orders set status='paid',updated_at=now() where id=v_order.id;
   if v_order.seller_id is not null then
     insert into public.commissions(order_id,seller_id,amount_paisa,rate_bps,status)
     values(v_order.id,v_order.seller_id,v_order.commission_paisa, nullif(v_order.commission_paisa,0), 'approved')
     on conflict(order_id,seller_id) do nothing;
   end if;
 end if;
 insert into public.payment_reviews(payment_id,decision,reviewer_id,reason)
 values(p_payment_id,p_decision,auth.uid(),trim(p_reason));
end $$;
revoke all on function public.admin_review_payment(uuid,text,text) from public,anon;
grant execute on function public.admin_review_payment(uuid,text,text) to authenticated;

create or replace function public.admin_review_payout(p_payout_id uuid,p_decision text,p_reason text,p_proof_uri text default null)
returns void language plpgsql security definer set search_path=public
as $$
declare v public.payouts%rowtype;
begin
 if auth.uid() is null or not public.is_finance_admin() then raise exception 'finance administrator required'; end if;
 if p_decision not in ('approved','rejected','paid') or length(trim(coalesce(p_reason,'')))<5 then raise exception 'invalid payout decision'; end if;
 select * into v from public.payouts where id=p_payout_id for update;
 if not found or v.status not in ('requested','under_review','approved','processing') then raise exception 'payout is not reviewable'; end if;
 if v.seller_id=auth.uid() then raise exception 'maker cannot approve own payout'; end if;
 if p_decision='paid' and (v.status not in ('approved','processing') or length(trim(coalesce(p_proof_uri,'')))<8) then raise exception 'approved payout and payment proof required'; end if;
 update public.payouts set status=p_decision,reviewed_by=auth.uid(),reviewed_at=now(),
   proof_uri=case when p_decision='paid' then p_proof_uri else proof_uri end,
   paid_at=case when p_decision='paid' then now() else paid_at end
 where id=p_payout_id;
 insert into public.payout_reviews(payout_id,decision,reviewer_id,reason,proof_uri)
 values(p_payout_id,p_decision,auth.uid(),trim(p_reason),p_proof_uri)
 on conflict(payout_id,decision) do nothing;
end $$;
revoke all on function public.admin_review_payout(uuid,text,text,text) from public,anon;
grant execute on function public.admin_review_payout(uuid,text,text,text) to authenticated;

create or replace function public.admin_review_refund(p_refund_id uuid,p_decision text,p_reason text)
returns void language plpgsql security definer set search_path=public
as $$
declare v public.refunds%rowtype;
begin
 if auth.uid() is null or not public.is_finance_admin() then raise exception 'finance administrator required'; end if;
 if p_decision not in ('approved','rejected') or length(trim(coalesce(p_reason,'')))<5 then raise exception 'invalid refund decision'; end if;
 select * into v from public.refunds where id=p_refund_id for update;
 if not found or v.status<>'requested' then raise exception 'refund is not awaiting review'; end if;
 if v.requested_by=auth.uid() then raise exception 'requester cannot approve own refund'; end if;
 update public.refunds set status=p_decision,approved_by=auth.uid() where id=p_refund_id;
 insert into public.refund_reviews(refund_id,decision,reviewer_id,reason)
 values(p_refund_id,p_decision,auth.uid(),trim(p_reason));
end $$;
revoke all on function public.admin_review_refund(uuid,text,text) from public,anon;
grant execute on function public.admin_review_refund(uuid,text,text) to authenticated;

-- Financial review history is visible only to finance administrators.
alter table public.payment_reviews enable row level security;
alter table public.payout_reviews enable row level security;
alter table public.refund_reviews enable row level security;
create policy payment_reviews_finance_read on public.payment_reviews for select to authenticated using(public.is_finance_admin());
create policy payout_reviews_finance_read on public.payout_reviews for select to authenticated using(public.is_finance_admin());
create policy refund_reviews_finance_read on public.refund_reviews for select to authenticated using(public.is_finance_admin());

commit;
