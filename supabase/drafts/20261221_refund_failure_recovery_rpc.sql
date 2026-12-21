-- TakiyaHub refund provider-failure recovery RPC
-- DRAFT ONLY. Depends on 20261221_refund_schema.sql and
-- 20261221_refund_processing_completion_rpcs.sql.
-- No provider calls, payment status mutation, or automatic retry occurs here.

begin;

create or replace function public.admin_mark_refund_failed(
  p_refund_request_id uuid,
  p_failure_reason text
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

  if p_failure_reason is null
     or length(trim(p_failure_reason)) < 5
     or length(trim(p_failure_reason)) > 1000 then
    raise exception 'A failure reason of 5 to 1000 characters is required';
  end if;

  select * into v_refund
    from public.refund_requests
   where id = p_refund_request_id
   for update;

  if not found then
    raise exception 'Refund request not found';
  end if;

  -- Only a refund still awaiting external settlement can be failed.
  -- A completed refund is immutable and cannot be reversed through this RPC.
  if v_refund.status <> 'processing' then
    raise exception 'Only processing refunds can be marked failed';
  end if;

  if v_refund.provider_refund_reference is not null
     or v_refund.completed_at is not null
     or v_refund.completed_by is not null then
    raise exception 'Refund has settlement evidence and cannot be marked failed';
  end if;

  update public.refund_requests
     set status = 'failed',
         failure_reason = trim(p_failure_reason),
         updated_at = now()
   where id = p_refund_request_id;

  insert into public.refund_events(
    refund_request_id, actor_id, event_type, from_status, to_status, note,
    metadata
  ) values (
    p_refund_request_id, v_actor, 'failed', 'processing', 'failed',
    trim(p_failure_reason),
    jsonb_build_object('failure_reason', trim(p_failure_reason))
  );
end
$function$;

revoke all on function public.admin_mark_refund_failed(uuid,text) from public, anon;
grant execute on function public.admin_mark_refund_failed(uuid,text) to authenticated;

commit;

-- REQUIRED TESTS (not executed):
-- 1. Only active admins can call this RPC.
-- 2. Only processing requests can transition to failed.
-- 3. Missing/short/oversized reasons are rejected.
-- 4. Completed refunds cannot be changed to failed.
-- 5. Failed requests release the per-order-item reservation because the
--    request RPC reserves only requested/approved/processing/completed.
-- 6. No ledger transaction or payment status change is created.
-- 7. Event history records actor, reason, and processing -> failed transition.
-- 8. Concurrent completion and failure serialize on the refund row: exactly
--    one terminal transition commits; the losing transaction sees new status.
