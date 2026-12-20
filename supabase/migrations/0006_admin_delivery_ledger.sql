-- TakiyaHub operational workflows: admin identity, seller verification,
-- listing moderation, digital delivery and balanced-ledger guardrails.
begin;

create table if not exists public.digital_product_deliveries (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id),
  product_id uuid not null references public.digital_products(id),
  customer_id uuid not null references auth.users(id),
  seller_id uuid not null references auth.users(id),
  storage_object_path text not null,
  product_version integer not null check(product_version > 0),
  download_limit integer not null default 5 check(download_limit between 1 and 100),
  download_count integer not null default 0 check(download_count between 0 and download_limit),
  expires_at timestamptz,
  created_at timestamptz not null default now(),
  unique(order_id, product_id)
);
alter table public.digital_product_deliveries enable row level security;
create policy digital_delivery_participant_read on public.digital_product_deliveries
 for select to authenticated using (customer_id=auth.uid() or seller_id=auth.uid());

create or replace function public.admin_list_users(p_search text default null,p_limit integer default 50,p_offset integer default 0)
returns table(user_id uuid,display_name text,phone text,created_at timestamptz,roles text[],seller_status text)
language plpgsql stable security definer set search_path=public
as $$
begin
 if auth.uid() is null or not public.has_any_role(array['super_admin','support_admin','seller_admin']) then
   raise exception 'administrator required';
 end if;
 return query
 select p.id,p.display_name,p.phone,p.created_at,
        coalesce(array_agg(distinct r.role) filter(where r.role is not null),array[]::text[]),
        sp.verification_status
 from public.profiles p
 left join public.user_roles r on r.user_id=p.id
 left join public.seller_profiles sp on sp.user_id=p.id
 where p_search is null or p.display_name ilike '%'||p_search||'%' or p.phone ilike '%'||p_search||'%'
 group by p.id,sp.verification_status
 order by p.created_at desc
 limit greatest(1,least(p_limit,100)) offset greatest(p_offset,0);
end $$;
revoke all on function public.admin_list_users(text,integer,integer) from public,anon;
grant execute on function public.admin_list_users(text,integer,integer) to authenticated;

create or replace function public.admin_set_user_role(p_user_id uuid,p_role text,p_grant boolean)
returns void language plpgsql security definer set search_path=public
as $$
begin
 if auth.uid() is null or not public.has_any_role(array['super_admin']) then raise exception 'super administrator required'; end if;
 if p_role not in ('customer','seller','support_admin','seller_admin','content_admin','finance_admin','analyst') then raise exception 'role is not assignable'; end if;
 if p_user_id=auth.uid() and p_role='super_admin' then raise exception 'self role change denied'; end if;
 if p_grant then
   insert into public.user_roles(user_id,role,granted_by) values(p_user_id,p_role,auth.uid()) on conflict do nothing;
 else
   delete from public.user_roles where user_id=p_user_id and role=p_role;
 end if;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id,after_data)
 values(auth.uid(),case when p_grant then 'user.role.grant' else 'user.role.revoke' end,'user',p_user_id,jsonb_build_object('role',p_role));
end $$;
revoke all on function public.admin_set_user_role(uuid,text,boolean) from public,anon;
grant execute on function public.admin_set_user_role(uuid,text,boolean) to authenticated;

create or replace function public.admin_review_seller(p_seller_id uuid,p_decision text,p_reason text)
returns void language plpgsql security definer set search_path=public
as $$
declare v_before jsonb;
begin
 if auth.uid() is null or not public.has_any_role(array['super_admin','seller_admin']) then raise exception 'seller administrator required'; end if;
 if p_decision not in ('approved','rejected','suspended') or length(trim(coalesce(p_reason,'')))<5 then raise exception 'invalid seller decision'; end if;
 select to_jsonb(sp) into v_before from public.seller_profiles sp where user_id=p_seller_id for update;
 if v_before is null then raise exception 'seller profile not found'; end if;
 update public.seller_profiles set verification_status=p_decision,verified_by=auth.uid(),
   verified_at=case when p_decision='approved' then now() else null end,updated_at=now()
 where user_id=p_seller_id;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id,before_data,after_data)
 values(auth.uid(),'seller.verification.'||p_decision,'seller_profile',p_seller_id,v_before,
        jsonb_build_object('verification_status',p_decision,'reason',trim(p_reason)));
end $$;
revoke all on function public.admin_review_seller(uuid,text,text) from public,anon;
grant execute on function public.admin_review_seller(uuid,text,text) to authenticated;

create or replace function public.admin_moderate_listing(p_table text,p_listing_id uuid,p_decision text,p_reason text)
returns void language plpgsql security definer set search_path=public
as $$
declare v_owner_column text; v_before jsonb; v_after_status text;
begin
 if auth.uid() is null or not public.has_any_role(array['super_admin','content_admin','seller_admin']) then raise exception 'content administrator required'; end if;
 if p_decision not in ('published','rejected','suspended') or length(trim(coalesce(p_reason,'')))<5 then raise exception 'invalid moderation decision'; end if;
 v_owner_column := case p_table
  when 'digital_products' then 'seller_id'
  when 'service_listings' then 'seller_id'
  when 'classified_listings' then 'seller_id'
  when 'physical_products' then 'seller_id'
  when 'courses' then 'instructor_id'
  when 'business_directory_entries' then 'owner_id'
  when 'job_posts' then 'employer_id'
  when 'events' then 'organizer_id'
  when 'print_products' then 'designer_id'
  else null end;
 if v_owner_column is null then raise exception 'listing type not supported'; end if;
 if p_decision='suspended' and p_table not in ('business_directory_entries','physical_products') then raise exception 'suspension is not supported for this listing type'; end if;
 execute format('select to_jsonb(t) from public.%I t where id=$1 for update',p_table) into v_before using p_listing_id;
 if v_before is null then raise exception 'listing not found'; end if;
 v_after_status := case when p_decision='suspended' then 'suspended' else p_decision end;
 execute format('update public.%I set status=$1 where id=$2',p_table) using v_after_status,p_listing_id;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id,before_data,after_data)
 values(auth.uid(),'listing.moderation.'||p_decision,p_table,p_listing_id,v_before,
        jsonb_build_object('status',v_after_status,'reason',trim(p_reason)));
end $$;
revoke all on function public.admin_moderate_listing(text,uuid,text,text) from public,anon;
grant execute on function public.admin_moderate_listing(text,uuid,text,text) to authenticated;

create or replace function public.seller_deliver_digital_product(p_order_id uuid,p_product_id uuid,p_storage_object_path text,p_idempotency_key text)
returns uuid language plpgsql security definer set search_path=public
as $$
declare v_order public.orders%rowtype; v_product public.digital_products%rowtype; v_id uuid;
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 if length(trim(coalesce(p_storage_object_path,'')))<3 or length(trim(coalesce(p_idempotency_key,'')))<12 then raise exception 'invalid delivery data'; end if;
 select * into v_order from public.orders where id=p_order_id for update;
 if not found or v_order.seller_id<>auth.uid() or v_order.status not in ('paid','processing','fulfilled') then raise exception 'paid seller order required'; end if;
 select * into v_product from public.digital_products where id=p_product_id and seller_id=auth.uid() and status='published';
 if not found then raise exception 'published product not found'; end if;
 if not exists(select 1 from public.orders where id=p_order_id and feature_key='digital_products') then raise exception 'order is not a digital product order'; end if;
 if coalesce(v_order.metadata->>'product_id','')<>p_product_id::text then raise exception 'product does not match order'; end if;
 insert into public.digital_product_deliveries(order_id,product_id,customer_id,seller_id,storage_object_path,product_version)
 values(p_order_id,p_product_id,v_order.customer_id,auth.uid(),p_storage_object_path,v_product.version)
 on conflict(order_id,product_id) do nothing returning id into v_id;
 if v_id is null then select id into v_id from public.digital_product_deliveries where order_id=p_order_id and product_id=p_product_id; end if;
 update public.orders set status='fulfilled',updated_at=now() where id=p_order_id;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id,after_data)
 values(auth.uid(),'digital_product.delivered','order',p_order_id,jsonb_build_object('delivery_id',v_id,'idempotency_key',p_idempotency_key));
 return v_id;
end $$;
revoke all on function public.seller_deliver_digital_product(uuid,uuid,text,text) from public,anon;
grant execute on function public.seller_deliver_digital_product(uuid,uuid,text,text) to authenticated;

-- Deferred guard ensures every committed journal entry balances, including direct privileged inserts.
create or replace function public.assert_journal_entry_balanced()
returns trigger language plpgsql set search_path=public
as $$
declare v_id uuid; v_debit numeric; v_credit numeric; v_count integer;
begin
 if tg_table_name='journal_entries' then v_id := new.id; else v_id := new.journal_entry_id; end if;
 select count(*),coalesce(sum(debit_paisa),0),coalesce(sum(credit_paisa),0)
 into v_count,v_debit,v_credit from public.journal_lines where journal_entry_id=v_id;
 if v_count<2 or v_debit<=0 or v_debit<>v_credit then
   raise exception 'journal entry % is not balanced',v_id;
 end if;
 return null;
end $$;
drop trigger if exists journal_entry_balance_guard on public.journal_entries;
create constraint trigger journal_entry_balance_guard
after insert on public.journal_entries deferrable initially deferred
for each row execute function public.assert_journal_entry_balanced();
drop trigger if exists journal_line_balance_guard on public.journal_lines;
create constraint trigger journal_line_balance_guard
after insert on public.journal_lines deferrable initially deferred
for each row execute function public.assert_journal_entry_balanced();


create or replace function public.admin_finance_reconciliation()
returns jsonb language plpgsql stable security definer set search_path=public
as $
declare v jsonb;
begin
 if auth.uid() is null or not public.has_any_role(array['super_admin','finance_admin','analyst']) then
   raise exception 'finance administrator required';
 end if;
 select jsonb_build_object(
  'generated_at',now(),
  'payments',jsonb_build_object('submitted_count',(select count(*) from public.payments where status='submitted'),
    'approved_total_paisa',(select coalesce(sum(amount_paisa),0) from public.payments where status='approved')),
  'refunds',jsonb_build_object('open_count',(select count(*) from public.refunds where status in ('requested','approved','processing')),
    'completed_total_paisa',(select coalesce(sum(amount_paisa),0) from public.refunds where status='completed')),
  'commissions',jsonb_build_object('pending_count',(select count(*) from public.commissions where status='pending'),
    'approved_total_paisa',(select coalesce(sum(amount_paisa),0) from public.commissions where status='approved'),
    'paid_total_paisa',(select coalesce(sum(amount_paisa),0) from public.commissions where status='paid')),
  'payouts',jsonb_build_object('open_count',(select count(*) from public.payouts where status in ('requested','under_review','approved','processing')),
    'paid_total_paisa',(select coalesce(sum(amount_paisa),0) from public.payouts where status='paid')),
  'commission_mismatches',(select count(*) from public.commissions c join public.orders o on o.id=c.order_id
    where c.seller_id<>o.seller_id or c.amount_paisa<>o.commission_paisa),
  'unbalanced_journals',(select count(*) from (
    select je.id from public.journal_entries je left join public.journal_lines jl on jl.journal_entry_id=je.id
    group by je.id having count(jl.id)<2 or coalesce(sum(jl.debit_paisa),0)<>coalesce(sum(jl.credit_paisa),0)
  ) x)
 ) into v;
 return v;
end $;
revoke all on function public.admin_finance_reconciliation() from public,anon;
grant execute on function public.admin_finance_reconciliation() to authenticated;


-- Private object bucket: sellers upload only under their own UUID prefix;
-- buyers can read only objects explicitly assigned to their delivery.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('digital-deliveries','digital-deliveries',false,104857600,null)
on conflict(id) do update set public=false,file_size_limit=excluded.file_size_limit;
drop policy if exists digital_delivery_seller_upload on storage.objects;
create policy digital_delivery_seller_upload on storage.objects for insert to authenticated
with check(bucket_id='digital-deliveries' and (storage.foldername(name))[1]=auth.uid()::text
 and exists(select 1 from public.seller_profiles sp where sp.user_id=auth.uid() and sp.verification_status='approved'));
drop policy if exists digital_delivery_participant_download on storage.objects;
create policy digital_delivery_participant_download on storage.objects for select to authenticated
using(bucket_id='digital-deliveries' and exists(
 select 1 from public.digital_product_deliveries d
 where d.storage_object_path=name and (d.customer_id=auth.uid() or d.seller_id=auth.uid())
));


-- Reconciliation-safe refund completion: provider confirmation is mandatory.
create table if not exists public.commission_adjustments (
 id uuid primary key default gen_random_uuid(),
 commission_id uuid not null references public.commissions(id),
 refund_id uuid not null references public.refunds(id),
 amount_paisa bigint not null check(amount_paisa>0),
 reason text not null,
 created_at timestamptz not null default now(),
 unique(commission_id,refund_id)
);
alter table public.commission_adjustments enable row level security;
drop policy if exists commission_adjustments_finance_read on public.commission_adjustments;
create policy commission_adjustments_finance_read on public.commission_adjustments
 for select to authenticated using(public.is_finance_admin());

insert into public.ledger_accounts(account_code,account_name,account_type)
values ('cash_clearing','Payment Provider Clearing','asset'),
       ('refunds_payable','Refunds Payable','liability'),
       ('seller_commission_reversal','Seller Commission Reversal','expense')
on conflict(account_code) do nothing;

create or replace function public.admin_complete_refund(
 p_refund_id uuid,p_provider_reference text,p_proof_uri text,p_reason text
) returns void language plpgsql security definer set search_path=public
as $
declare
 v_ref public.refunds%rowtype; v_payment public.payments%rowtype;
 v_order public.orders%rowtype; v_comm public.commissions%rowtype;
 v_reverse bigint; v_entry uuid; v_refundable bigint;
 v_cash uuid; v_refund_liability uuid; v_comm_expense uuid;
begin
 if auth.uid() is null or not public.is_finance_admin() then raise exception 'finance administrator required'; end if;
 if length(trim(coalesce(p_provider_reference,'')))<4 or length(trim(coalesce(p_proof_uri,'')))<8
    or length(trim(coalesce(p_reason,'')))<5 then raise exception 'provider reference, proof and reason required'; end if;
 select * into v_ref from public.refunds where id=p_refund_id for update;
 if not found or v_ref.status not in ('approved','processing') then raise exception 'refund is not ready for provider confirmation'; end if;
 select * into v_payment from public.payments where id=v_ref.payment_id for update;
 select * into v_order from public.orders where id=v_payment.order_id for update;
 select id into v_cash from public.ledger_accounts where account_code='cash_clearing' and is_active;
 select id into v_refund_liability from public.ledger_accounts where account_code='refunds_payable' and is_active;
 select id into v_comm_expense from public.ledger_accounts where account_code='seller_commission_reversal' and is_active;
 if v_cash is null or v_refund_liability is null or v_comm_expense is null then raise exception 'ledger accounts are not configured'; end if;
 -- Reversal uses a balanced cash-clearing / refund-payable journal.
 insert into public.journal_entries(idempotency_key,source_type,source_id,description,posted_by)
 values('refund:'||p_refund_id::text,'refund',p_refund_id,'Provider-confirmed customer refund',auth.uid())
 on conflict(idempotency_key) do nothing returning id into v_entry;
 if v_entry is not null then
   insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa)
   values(v_entry,v_refund_liability,v_ref.amount_paisa,0),(v_entry,v_cash,0,v_ref.amount_paisa);
 end if;
 if v_order.seller_id is not null then
   select * into v_comm from public.commissions where order_id=v_order.id and seller_id=v_order.seller_id for update;
   if found and v_comm.amount_paisa>0 then
     select coalesce(sum(amount_paisa),0) into v_refundable from public.refunds
      where payment_id=v_ref.payment_id and status='completed';
     v_reverse := least(v_comm.amount_paisa,
       floor(v_comm.amount_paisa::numeric * (v_refundable+v_ref.amount_paisa) / greatest(v_payment.amount_paisa,1))::bigint);
     if v_reverse>0 then
       insert into public.commission_adjustments(commission_id,refund_id,amount_paisa,reason)
       values(v_comm.id,v_ref.id,v_reverse,trim(p_reason)) on conflict(commission_id,refund_id) do nothing;
       if not exists(select 1 from public.journal_entries where idempotency_key='refund-commission:'||v_ref.id::text) then
         insert into public.journal_entries(idempotency_key,source_type,source_id,description,posted_by)
         values('refund-commission:'||v_ref.id::text,'commission_refund',v_ref.id,'Commission reversal for refund',auth.uid())
         returning id into v_entry;
         insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa)
         values(v_entry,v_comm_expense,v_reverse,0),(v_entry,v_refund_liability,0,v_reverse);
       end if;
     end if;
     if v_refundable+v_ref.amount_paisa>=v_payment.amount_paisa then
       update public.commissions set status='reversed' where id=v_comm.id;
     end if;
   end if;
 end if;
 update public.refunds set status='completed' where id=v_ref.id;
 insert into public.refund_reviews(refund_id,decision,reviewer_id,reason)
 values(v_ref.id,'completed',auth.uid(),trim(p_reason))
 on conflict(refund_id,decision) do nothing;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id,after_data)
 values(auth.uid(),'refund.provider_confirmed','refund',v_ref.id,
 jsonb_build_object('provider_reference',p_provider_reference,'proof_uri',p_proof_uri,'reason',trim(p_reason)));
end $;
revoke all on function public.admin_complete_refund(uuid,text,text,text) from public,anon;
grant execute on function public.admin_complete_refund(uuid,text,text,text) to authenticated;

create or replace function public.admin_finance_reconciliation()
returns jsonb language plpgsql stable security definer set search_path=public
as $
declare v jsonb;
begin
 if auth.uid() is null or not public.has_any_role(array['super_admin','finance_admin','analyst']) then
   raise exception 'finance administrator required';
 end if;
 select jsonb_build_object(
  'generated_at',now(),
  'payments',jsonb_build_object('submitted_count',(select count(*) from public.payments where status='submitted'),
    'approved_total_paisa',(select coalesce(sum(amount_paisa),0) from public.payments where status='approved')),
  'refunds',jsonb_build_object('open_count',(select count(*) from public.refunds where status in ('requested','approved','processing')),
    'completed_total_paisa',(select coalesce(sum(amount_paisa),0) from public.refunds where status='completed')),
  'commissions',jsonb_build_object('pending_count',(select count(*) from public.commissions where status='pending'),
    'approved_total_paisa',(select coalesce(sum(amount_paisa),0) from public.commissions where status='approved'),
    'paid_total_paisa',(select coalesce(sum(amount_paisa),0) from public.commissions where status='paid'),
    'adjusted_total_paisa',(select coalesce(sum(amount_paisa),0) from public.commission_adjustments)),
  'payouts',jsonb_build_object('open_count',(select count(*) from public.payouts where status in ('requested','under_review','approved','processing')),
    'paid_total_paisa',(select coalesce(sum(amount_paisa),0) from public.payouts where status='paid')),
  'commission_mismatches',(select count(*) from public.commissions c join public.orders o on o.id=c.order_id
    where c.seller_id<>o.seller_id or c.amount_paisa<>o.commission_paisa),
  'unbalanced_journals',(select count(*) from (
    select je.id from public.journal_entries je left join public.journal_lines jl on jl.journal_entry_id=je.id
    group by je.id having count(jl.id)<2 or coalesce(sum(jl.debit_paisa),0)<>coalesce(sum(jl.credit_paisa),0)
  ) x)
 ) into v;
 return v;
end $;
revoke all on function public.admin_finance_reconciliation() from public,anon;
grant execute on function public.admin_finance_reconciliation() to authenticated;

commit;
