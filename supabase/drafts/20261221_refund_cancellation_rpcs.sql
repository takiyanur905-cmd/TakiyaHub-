-- TakiyaHub refund cancellation RPCs
-- DRAFT ONLY. Depends on 20261221_refund_schema.sql and
-- 20261221_refund_request_admin_rpcs.sql.
-- Cancellation is allowed only before external settlement starts:
-- customer may cancel requested; admin may cancel approved.
-- Processing refunds must use provider reconciliation/failure recovery.

begin;

create or replace function public.customer_cancel_refund_request(
  p_refund_request_id uuid,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_profile_role public.account_role;
  v_profile_active boolean;
  v_refund public.refund_requests%rowtype;
begin
  if v_actor is null then
    raise exception 'Authentication required';
  end if;

  select role,is_active into v_profile_role,v_profile_active
    from public.profiles where id=v_actor;
  if not found or v_profile_role <> 'customer' or v_profile_active is distinct from true then
    raise exception 'Active customer account required';
  end if;

  if p_reason is null or length(trim(p_reason)) < 5 or length(trim(p_reason)) > 1000 then
    raise exception 'Cancellation reason must contain 5 to 1000 characters';
  end if;

  select * into v_refund
    from public.refund_requests
   where id=p_refund_request_id and customer_id=v_actor
   for update;
  if not found then
    raise exception 'Refund request not found for this customer';
  end if;
  if v_refund.status <> 'requested' then
    raise exception 'Customers may cancel only refund requests awaiting review';
  end if;

  update public.refund_requests
     set status='cancelled',
         admin_note=coalesce(admin_note,'Customer cancelled: '||trim(p_reason)),
         updated_at=now()
   where id=p_refund_request_id;

  insert into public.refund_events(
    refund_request_id,actor_id,event_type,from_status,to_status,note,metadata
  ) values (
    p_refund_request_id,v_actor,'cancelled','requested','cancelled',trim(p_reason),
    jsonb_build_object('cancelled_by','customer')
  );
end
$function$;

create or replace function public.admin_cancel_refund_request(
  p_refund_request_id uuid,
  p_admin_reason text
)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_refund public.refund_requests%rowtype;
begin
  if v_actor is null or not public.is_admin() then
    raise exception 'Active administrator permission required';
  end if;

  if p_admin_reason is null or length(trim(p_admin_reason)) < 5
     or length(trim(p_admin_reason)) > 1000 then
    raise exception 'Cancellation reason must contain 5 to 1000 characters';
  end if;

  select * into v_refund
    from public.refund_requests
   where id=p_refund_request_id
   for update;
  if not found then
    raise exception 'Refund request not found';
  end if;
  if v_refund.status <> 'approved' then
    raise exception 'Administrators may cancel only approved refunds before processing';
  end if;

  update public.refund_requests
     set status='cancelled',
         admin_note=trim(p_admin_reason),
         updated_at=now()
   where id=p_refund_request_id;

  insert into public.refund_events(
    refund_request_id,actor_id,event_type,from_status,to_status,note,metadata
  ) values (
    p_refund_request_id,v_actor,'cancelled','approved','cancelled',trim(p_admin_reason),
    jsonb_build_object('cancelled_by','admin')
  );
end
$function$;

revoke all on function public.customer_cancel_refund_request(uuid,text) from public, anon;
revoke all on function public.admin_cancel_refund_request(uuid,text) from public, anon;
grant execute on function public.customer_cancel_refund_request(uuid,text) to authenticated;
grant execute on function public.admin_cancel_refund_request(uuid,text) to authenticated;

commit;

-- REQUIRED TESTS (not executed):
-- 1. Customer A cannot cancel customer B's request.
-- 2. Inactive/non-customer profiles cannot use customer cancellation.
-- 3. Customer can cancel only requested; not approved, processing, completed,
--    failed, rejected, or already-cancelled requests.
-- 4. Admin can cancel only approved; not processing or terminal requests.
-- 5. Every cancellation requires a reason and writes an append-only event.
-- 6. Cancelled reservations are released by request_order_refund's status filter.
-- 7. Cancellation vs admin approval/processing race serializes on refund row;
--    only one legal transition commits.
-- 8. No ledger transaction or payment status change occurs on cancellation.
-- 9. Provider settlement must never be attempted after cancellation is committed.
