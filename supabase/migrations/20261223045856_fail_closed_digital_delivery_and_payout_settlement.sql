-- Product file delivery is not released. Block direct Storage API access as well
-- as the disabled frontend controls; trusted service-side moderation can still
-- inspect storage.objects through its owner context.
drop policy if exists takiyah_private_read on storage.objects;
drop policy if exists takiyah_private_upload on storage.objects;
drop policy if exists takiyah_private_update on storage.objects;
drop policy if exists takiyah_private_delete on storage.objects;

revoke execute on function public.can_read_digital_product_file(text) from authenticated;
revoke execute on function public.get_entitled_product_file(uuid) from authenticated;

-- The maker-checker settlement implementation is retained for future review,
-- but cannot be activated through a direct RPC before the release gate.
create or replace function public.admin_review_seller_payout(
  p_request_id uuid,
  p_action text,
  p_admin_note text default null,
  p_transfer_reference text default null
)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_request public.seller_payout_requests%rowtype;
  v_actor uuid := auth.uid();
begin
  if v_actor is null or not public.is_admin() then
    raise exception 'Admin permission required';
  end if;

  if p_action = 'mark_paid' then
    raise exception 'Payout settlement is disabled pending the independent Release Gate';
  end if;

  if p_action is null or p_action not in ('approve','reject') then
    raise exception 'Unsupported payout action';
  end if;
  if p_admin_note is not null and length(trim(p_admin_note)) > 500 then
    raise exception 'Admin note must be 500 characters or fewer';
  end if;

  select * into v_request
    from public.seller_payout_requests
   where id=p_request_id
   for update;
  if not found then
    raise exception 'Payout request not found';
  end if;

  if p_action='approve' then
    if v_request.status <> 'requested' then
      raise exception 'Only requested payouts can be approved';
    end if;

    update public.seller_payout_requests
       set status='approved',
           admin_note=nullif(trim(p_admin_note),''),
           reviewed_by=v_actor,
           approved_by=v_actor,
           rejected_by=null,
           approved_at=now(),
           rejected_at=null,
           rejection_reason=null,
           reviewed_at=now(),
           updated_at=now()
     where id=p_request_id;
    return;
  end if;

  if v_request.status <> 'requested' then
    raise exception 'Only requested payouts can be rejected';
  end if;
  if p_admin_note is null or length(trim(p_admin_note)) < 5 then
    raise exception 'A rejection reason of at least 5 characters is required';
  end if;

  update public.seller_payout_requests
     set status='rejected',
         rejection_reason=trim(p_admin_note),
         rejected_at=now(),
         admin_note=trim(p_admin_note),
         reviewed_by=v_actor,
         rejected_by=v_actor,
         approved_at=null,
         reviewed_at=now(),
         updated_at=now()
   where id=p_request_id;
end
$function$;
