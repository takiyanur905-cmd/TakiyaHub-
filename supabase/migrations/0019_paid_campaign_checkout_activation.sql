-- Paid campaign checkout and two-key activation: finance payment approval plus content review.
begin;

alter table public.ad_campaigns
  add column if not exists payment_order_id uuid unique references public.orders(id),
  add column if not exists payment_status text not null default 'unpaid'
    check(payment_status in ('unpaid','pending','paid','failed')),
  add column if not exists review_status text not null default 'pending'
    check(review_status in ('pending','approved','rejected'));
alter table public.sponsored_campaigns
  add column if not exists payment_order_id uuid unique references public.orders(id),
  add column if not exists payment_status text not null default 'unpaid'
    check(payment_status in ('unpaid','pending','paid','failed')),
  add column if not exists review_status text not null default 'pending'
    check(review_status in ('pending','approved','rejected'));

create index if not exists ad_campaigns_owner_created_idx on public.ad_campaigns(owner_id,created_at desc);
create index if not exists sponsored_campaigns_owner_created_idx on public.sponsored_campaigns(sponsor_id,created_at desc);
alter table public.sponsored_campaigns drop constraint if exists sponsored_campaigns_status_check;
alter table public.sponsored_campaigns add constraint sponsored_campaigns_status_check
  check(status in ('pending_review','approved','active','paused','completed','rejected'));


create or replace function public.guard_campaign_owner_writes()
returns trigger language plpgsql security definer set search_path=public,pg_temp
as $fn$
declare v_owner uuid;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if current_setting('app.campaign_internal_write',true)='on' then return new; end if;
  if tg_table_name='ad_campaigns' then v_owner:=new.owner_id; else v_owner:=new.sponsor_id; end if;
  if tg_op='INSERT' then
    if v_owner<>auth.uid() and not public.has_any_role(array['super_admin']) then raise exception 'campaign owner mismatch'; end if;
    new.payment_order_id:=null; new.payment_status:='unpaid'; new.review_status:='pending';
    if tg_table_name='ad_campaigns' then new.status:='draft'; else new.status:='pending_review'; end if;
    return new;
  end if;
  if auth.uid()=v_owner then
    if new.payment_order_id is distinct from old.payment_order_id
      or new.payment_status is distinct from old.payment_status
      or new.review_status is distinct from old.review_status then
      raise exception 'campaign payment and review state are system controlled';
    end if;
    if tg_table_name='ad_campaigns' then
      if new.status is distinct from old.status and not (old.status='draft' and new.status='pending_review') then
        raise exception 'campaign status requires admin review';
      end if;
      if old.payment_order_id is not null and
        (new.budget_paisa is distinct from old.budget_paisa or new.starts_at is distinct from old.starts_at
         or new.ends_at is distinct from old.ends_at) then
        raise exception 'billed campaign terms are locked after checkout';
      end if;
      if new.owner_id is distinct from old.owner_id then raise exception 'campaign ownership is immutable'; end if;
    else
      if new.status is distinct from old.status then raise exception 'campaign status requires admin review'; end if;
      if old.payment_order_id is not null and
        (new.price_paisa is distinct from old.price_paisa or new.starts_at is distinct from old.starts_at
         or new.ends_at is distinct from old.ends_at) then
        raise exception 'billed campaign terms are locked after checkout';
      end if;
      if new.sponsor_id is distinct from old.sponsor_id then raise exception 'campaign ownership is immutable'; end if;
    end if;
  end if;
  return new;
end;
$fn$;

drop trigger if exists ad_campaign_owner_write_guard on public.ad_campaigns;
create trigger ad_campaign_owner_write_guard before insert or update on public.ad_campaigns
for each row execute function public.guard_campaign_owner_writes();
drop trigger if exists sponsored_campaign_owner_write_guard on public.sponsored_campaigns;
create trigger sponsored_campaign_owner_write_guard before insert or update on public.sponsored_campaigns
for each row execute function public.guard_campaign_owner_writes();

create or replace function public.request_campaign_checkout(
  p_campaign_type text,p_campaign_id uuid,p_idempotency_key text
) returns jsonb language plpgsql security definer set search_path=public,pg_temp
as $fn$
declare
  v_owner uuid; v_amount bigint; v_title text; v_order_id uuid; v_payment_id uuid;
  v_feature text; v_existing_order uuid; v_status text; v_payment_status text;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_campaign_type not in ('advertising','sponsored_promotion')
    or length(trim(coalesce(p_idempotency_key,'')))<12
    or length(trim(p_idempotency_key))>128 then raise exception 'invalid campaign checkout'; end if;
  perform pg_advisory_xact_lock(hashtext('campaign-checkout'),hashtext(p_idempotency_key));
  if p_campaign_type='advertising' then
    select owner_id,budget_paisa,title,payment_order_id,status into v_owner,v_amount,v_title,v_existing_order,v_status
      from public.ad_campaigns where id=p_campaign_id for update;
  else
    select sponsor_id,price_paisa,title,payment_order_id,status into v_owner,v_amount,v_title,v_existing_order,v_status
      from public.sponsored_campaigns where id=p_campaign_id for update;
  end if;
  if not found or v_owner<>auth.uid() then raise exception 'campaign not found'; end if;
  if v_status in ('active','completed','rejected','paused') then raise exception 'campaign cannot be checked out in current state'; end if;
  if v_amount is null or v_amount<=0 then raise exception 'campaign amount must be greater than zero'; end if;
  if v_existing_order is not null then
    select p.id,p.status into v_payment_id,v_payment_status from public.payments p
      where p.order_id=v_existing_order order by p.created_at desc limit 1 for update;
    if v_payment_status in ('pending','submitted','approved') then
      return jsonb_build_object('order_id',v_existing_order,'payment_id',v_payment_id,'amount_paisa',v_amount,'reused',true);
    end if;
    if v_payment_status is null or v_payment_status in ('rejected','failed') then
      insert into public.payments(order_id,provider,idempotency_key,amount_paisa,status)
      values(v_existing_order,'manual_review',trim(p_idempotency_key),v_amount,'pending')
      returning id into v_payment_id;
      perform set_config('app.campaign_internal_write','on',true);
      if p_campaign_type='advertising' then
        update public.ad_campaigns set payment_status='pending' where id=p_campaign_id;
      else
        update public.sponsored_campaigns set payment_status='pending' where id=p_campaign_id;
      end if;
      return jsonb_build_object('order_id',v_existing_order,'payment_id',v_payment_id,'amount_paisa',v_amount,'reused',false);
    end if;
  end if;
  v_feature:=case when p_campaign_type='advertising' then 'advertising' else 'sponsored_promotion' end;
  insert into public.orders(order_number,customer_id,seller_id,feature_key,status,currency,subtotal_paisa,commission_paisa,total_paisa,metadata)
  values('TH-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,12)),auth.uid(),null,v_feature,'awaiting_payment','BDT',
    v_amount,0,v_amount,jsonb_build_object('billable_type',p_campaign_type,'campaign_id',p_campaign_id))
  returning id into v_order_id;
  insert into public.payments(order_id,provider,idempotency_key,amount_paisa,status)
  values(v_order_id,'manual_review',trim(p_idempotency_key),v_amount,'pending') returning id into v_payment_id;
  perform set_config('app.campaign_internal_write','on',true);
  if p_campaign_type='advertising' then
    update public.ad_campaigns set payment_order_id=v_order_id,payment_status='pending' where id=p_campaign_id;
  else
    update public.sponsored_campaigns set payment_order_id=v_order_id,payment_status='pending' where id=p_campaign_id;
  end if;
  return jsonb_build_object('order_id',v_order_id,'payment_id',v_payment_id,'amount_paisa',v_amount,'reused',false);
end;
$fn$;

create or replace function public.submit_campaign_payment_evidence(
  p_payment_id uuid,p_provider_reference text,p_evidence_uri text
) returns void language plpgsql security definer set search_path=public,pg_temp
as $fn$
declare v_payment public.payments%rowtype; v_customer uuid; v_campaign_type text;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if length(trim(coalesce(p_provider_reference,'')))<4 or length(trim(p_provider_reference))>200
    or left(trim(coalesce(p_evidence_uri,'')),8)<>'https://' then
    raise exception 'valid provider reference and HTTPS evidence URL required';
  end if;
  select p into v_payment from public.payments p
    join public.orders o on o.id=p.order_id where p.id=p_payment_id for update of p;
  if not found then raise exception 'payment not found'; end if;
  select o.customer_id,o.metadata->>'billable_type' into v_customer,v_campaign_type
    from public.orders o where o.id=v_payment.order_id;
  if v_customer<>auth.uid() then raise exception 'payment not found'; end if;
  if v_campaign_type not in ('advertising','sponsored_promotion') or v_payment.provider<>'manual_review' then
    raise exception 'not a campaign payment';
  end if;
  if v_payment.status<>'pending' then raise exception 'payment is not awaiting evidence'; end if;
  update public.payments set provider_reference=trim(p_provider_reference),evidence_uri=trim(p_evidence_uri),status='submitted'
    where id=p_payment_id;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,after_data)
  values(auth.uid(),'campaign.payment.evidence_submitted','payment',p_payment_id,
    jsonb_build_object('provider_reference',trim(p_provider_reference),'campaign_type',v_campaign_type));
end;
$fn$;

insert into public.ledger_accounts(account_code,account_name,account_type)
values ('advertising_revenue','Advertising Campaign Revenue','revenue'),
       ('sponsored_promotion_revenue','Sponsored Promotion Revenue','revenue')
on conflict(account_code) do nothing;

create or replace function public.sync_campaign_payment_approval()
returns trigger language plpgsql security definer set search_path=public,pg_temp
as $fn$
declare v_order public.orders%rowtype; v_type text; v_campaign_id uuid; v_cash uuid; v_revenue uuid; v_entry uuid;
begin
  if new.status='approved' and old.status is distinct from new.status then
    select * into v_order from public.orders where id=new.order_id;
    v_type:=v_order.metadata->>'billable_type';
    begin v_campaign_id:=(v_order.metadata->>'campaign_id')::uuid;
    exception when others then v_campaign_id:=null; end;
    if v_type in ('advertising','sponsored_promotion') then
      select id into v_cash from public.ledger_accounts where account_code='cash_clearing' and is_active;
      select id into v_revenue from public.ledger_accounts
        where account_code=case when v_type='advertising' then 'advertising_revenue' else 'sponsored_promotion_revenue' end
          and is_active;
      if v_cash is null or v_revenue is null then raise exception 'campaign revenue ledger accounts are not configured'; end if;
      insert into public.journal_entries(idempotency_key,source_type,source_id,description,posted_by)
      values('campaign-payment:'||new.id::text,'campaign_payment',new.id,'Approved campaign payment revenue',auth.uid())
      on conflict(idempotency_key) do nothing returning id into v_entry;
      if v_entry is not null then
        insert into public.journal_lines(journal_entry_id,account_id,debit_paisa,credit_paisa)
        values(v_entry,v_cash,new.amount_paisa,0),(v_entry,v_revenue,0,new.amount_paisa);
      end if;
    end if;
    perform set_config('app.campaign_internal_write','on',true);
    if v_type='advertising' and v_campaign_id is not null then
      update public.ad_campaigns set payment_status='paid',
        status=case when review_status='approved' and status<>'paused'
          and (starts_at is null or starts_at<=now()) and (ends_at is null or ends_at>now())
          then 'active' else status end
      where id=v_campaign_id and payment_order_id=new.order_id;
    elsif v_type='sponsored_promotion' and v_campaign_id is not null then
      update public.sponsored_campaigns set payment_status='paid',
        status=case when review_status='approved' and status<>'paused'
          and (starts_at is null or starts_at<=now()) and (ends_at is null or ends_at>now())
          then 'active' else status end
      where id=v_campaign_id and payment_order_id=new.order_id;
    end if;
  elsif new.status in ('rejected','failed') and old.status is distinct from new.status then
    update public.ad_campaigns set payment_status='failed' where payment_order_id=new.order_id;
    update public.sponsored_campaigns set payment_status='failed' where payment_order_id=new.order_id;
  end if;
  return new;
end;
$fn$;

drop trigger if exists payments_sync_campaign_activation on public.payments;
create trigger payments_sync_campaign_activation after update of status on public.payments
for each row execute function public.sync_campaign_payment_approval();

create or replace function public.admin_list_paid_campaigns(
  p_review_status text default 'pending',p_limit integer default 100
) returns table(
  campaign_type text,campaign_id uuid,owner_id uuid,title text,amount_paisa bigint,
  payment_status text,review_status text,starts_at timestamptz,ends_at timestamptz,created_at timestamptz
) language plpgsql stable security definer set search_path=public,pg_temp
as $fn$
begin
  if auth.uid() is null or not public.has_any_role(array['super_admin','content_admin','finance_admin']) then
    raise exception 'campaign administrator required';
  end if;
  if p_review_status not in ('all','pending','approved','rejected') or p_limit not between 1 and 100 then
    raise exception 'invalid campaign queue filter';
  end if;
  return query
    select 'advertising'::text,a.id,a.owner_id,a.title,a.budget_paisa,a.payment_status,a.review_status,a.starts_at,a.ends_at,a.created_at
      from public.ad_campaigns a where p_review_status='all' or a.review_status=p_review_status
    union all
    select 'sponsored_promotion'::text,s.id,s.sponsor_id,s.title,s.price_paisa,s.payment_status,s.review_status,s.starts_at,s.ends_at,s.created_at
      from public.sponsored_campaigns s where p_review_status='all' or s.review_status=p_review_status
    order by created_at asc limit p_limit;
end;
$fn$;

create or replace function public.admin_campaign_reconciliation()
returns jsonb language plpgsql stable security definer set search_path=public,pg_temp
as $fn$
begin
  if auth.uid() is null or not public.has_any_role(array['super_admin','finance_admin','analyst']) then
    raise exception 'finance administrator required';
  end if;
  return jsonb_build_object(
    'paid_advertising_paisa',(select coalesce(sum(p.amount_paisa),0) from public.payments p
      join public.orders o on o.id=p.order_id where p.status='approved' and o.feature_key='advertising'),
    'paid_sponsored_paisa',(select coalesce(sum(p.amount_paisa),0) from public.payments p
      join public.orders o on o.id=p.order_id where p.status='approved' and o.feature_key='sponsored_promotion'),
    'campaign_payment_count',(select count(*) from public.payments p join public.orders o on o.id=p.order_id
      where p.status='approved' and o.feature_key in ('advertising','sponsored_promotion')),
    'posted_campaign_journals',(select count(*) from public.journal_entries where source_type='campaign_payment'),
    'missing_campaign_journals',(select count(*) from public.payments p join public.orders o on o.id=p.order_id
      where p.status='approved' and o.feature_key in ('advertising','sponsored_promotion')
        and not exists(select 1 from public.journal_entries je where je.idempotency_key='campaign-payment:'||p.id::text))
  );
end;
$fn$;

create or replace function public.admin_review_paid_campaign(
  p_campaign_type text,p_campaign_id uuid,p_decision text,p_reason text
) returns void language plpgsql security definer set search_path=public,pg_temp
as $fn$
declare v_owner uuid; v_before text; v_payment text; v_new_status text;
begin
  if auth.uid() is null or not public.has_any_role(array['super_admin','content_admin','finance_admin']) then
    raise exception 'campaign administrator required';
  end if;
  if p_campaign_type not in ('advertising','sponsored_promotion')
    or p_decision not in ('approved','rejected','paused')
    or length(trim(coalesce(p_reason,'')))<5 then raise exception 'invalid campaign review'; end if;
  if p_campaign_type='advertising' then
    select owner_id,review_status,payment_status into v_owner,v_before,v_payment
      from public.ad_campaigns where id=p_campaign_id for update;
  else
    select sponsor_id,review_status,payment_status into v_owner,v_before,v_payment
      from public.sponsored_campaigns where id=p_campaign_id for update;
  end if;
  if not found then raise exception 'campaign not found'; end if;
  if v_owner=auth.uid() then raise exception 'campaign owner cannot review own campaign'; end if;
  if p_decision='approved' and v_before not in ('pending','approved') then raise exception 'campaign is not reviewable'; end if;
  if p_decision='rejected' and v_before<>'pending' then raise exception 'campaign is not pending review'; end if;
  if p_decision='paused' and v_before<>'approved' then raise exception 'only approved campaigns can be paused'; end if;
  if p_decision='approved' then v_new_status:=case when v_payment='paid' then 'active' else 'approved' end;
  elsif p_decision='rejected' then v_new_status:='rejected';
  else v_new_status:='paused'; end if;
  perform set_config('app.campaign_internal_write','on',true);
  if p_campaign_type='advertising' then
    update public.ad_campaigns set review_status=case when p_decision='paused' then 'approved' else p_decision end,
      status=case when p_decision='approved' and (v_payment<>'paid'
        or (starts_at is not null and starts_at>now()) or (ends_at is not null and ends_at<=now()))
        then 'pending_review' else v_new_status end where id=p_campaign_id;
  else
    update public.sponsored_campaigns set review_status=case when p_decision='paused' then 'approved' else p_decision end,
      status=case when p_decision='approved' and v_payment='paid'
        and (starts_at is null or starts_at<=now()) and (ends_at is null or ends_at>now())
        then 'active' when p_decision='approved' then 'approved' else v_new_status end where id=p_campaign_id;
  end if;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,before_data,after_data)
  values(auth.uid(),'campaign.review.'||p_decision,p_campaign_type||'_campaign',p_campaign_id,
    jsonb_build_object('review_status',v_before,'payment_status',v_payment),
    jsonb_build_object('review_status',p_decision,'payment_status',v_payment,'reason',trim(p_reason)));
end;
$fn$;

revoke all on function public.guard_campaign_owner_writes() from public,anon,authenticated;
revoke all on function public.request_campaign_checkout(text,uuid,text) from public,anon;
revoke all on function public.submit_campaign_payment_evidence(uuid,text,text) from public,anon;
revoke all on function public.sync_campaign_payment_approval() from public,anon,authenticated;
revoke all on function public.admin_list_paid_campaigns(text,integer) from public,anon;
revoke all on function public.admin_review_paid_campaign(text,uuid,text,text) from public,anon;
revoke all on function public.admin_campaign_reconciliation() from public,anon;
grant execute on function public.request_campaign_checkout(text,uuid,text) to authenticated;
grant execute on function public.submit_campaign_payment_evidence(uuid,text,text) to authenticated;
grant execute on function public.admin_list_paid_campaigns(text,integer) to authenticated;
grant execute on function public.admin_review_paid_campaign(text,uuid,text,text) to authenticated;
grant execute on function public.admin_campaign_reconciliation() to authenticated;

commit;
