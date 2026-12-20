-- TakiyaHub moderation decision compatibility: reject unsupported status transitions
-- before dynamic SQL so a valid admin action cannot violate a domain table CHECK constraint.
begin;

create or replace function public.admin_moderate_listing(
  p_table text,
  p_listing_id uuid,
  p_decision text,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_before jsonb;
  v_target_status text;
  v_supported boolean := false;
begin
  if auth.uid() is null
     or not public.has_any_role(array['super_admin','content_admin','seller_admin']) then
    raise exception 'content administrator required';
  end if;

  if p_listing_id is null
     or length(trim(coalesce(p_reason,''))) < 5 then
    raise exception 'invalid moderation request';
  end if;

  -- All supported listing domains accept publication.
  if p_decision = 'published' then
    v_supported := p_table in (
      'digital_products','service_listings','classified_listings',
      'physical_products','courses','business_directory_entries',
      'job_posts','events','print_products'
    );
    v_target_status := 'published';
  elsif p_decision = 'rejected' then
    v_supported := p_table in (
      'digital_products','service_listings','classified_listings',
      'courses','business_directory_entries','job_posts'
    );
    v_target_status := 'rejected';
  elsif p_decision = 'suspended' then
    -- Only this domain has a real suspended status in its CHECK constraint.
    v_supported := p_table = 'business_directory_entries';
    v_target_status := 'suspended';
  else
    raise exception 'moderation decision is not supported';
  end if;

  if not v_supported then
    raise exception 'decision is not supported for this listing type';
  end if;

  execute format(
    'select to_jsonb(t) from public.%I t where id = $1 for update',
    p_table
  ) into v_before using p_listing_id;

  if v_before is null then
    raise exception 'listing not found';
  end if;

  execute format(
    'update public.%I set status = $1 where id = $2',
    p_table
  ) using v_target_status, p_listing_id;

  insert into public.audit_logs(
    actor_id, action, entity_type, entity_id, before_data, after_data
  )
  values (
    auth.uid(),
    'listing.moderation.' || p_decision,
    p_table,
    p_listing_id,
    v_before,
    jsonb_build_object('status',v_target_status,'reason',trim(p_reason))
  );
end;
$$;

revoke all on function public.admin_moderate_listing(text,uuid,text,text) from public, anon;
grant execute on function public.admin_moderate_listing(text,uuid,text,text) to authenticated;

commit;
