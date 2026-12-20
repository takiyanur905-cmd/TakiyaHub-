-- TakiyaHub administrator-controlled platform commission configuration.
-- This RPC allows a trusted admin to set the rate, but does not choose one.

create or replace function public.admin_set_commission_bps(p_rate integer)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin uuid := auth.uid();
begin
  if v_admin is null or not public.is_admin() then
    raise exception 'Administrator permission required' using errcode = '42501';
  end if;
  if p_rate is null or p_rate < 0 or p_rate > 5000 then
    raise exception 'Commission must be between 0 and 5000 basis points';
  end if;

  insert into public.platform_settings(setting_key, setting_value, updated_at, updated_by)
  values('commission_bps', jsonb_build_object('value',p_rate), now(), v_admin)
  on conflict (setting_key) do update
  set setting_value = excluded.setting_value,
      updated_at = excluded.updated_at,
      updated_by = excluded.updated_by;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,details)
  values(v_admin,'platform_commission_updated','platform_setting','commission_bps',
    jsonb_build_object('commission_bps',p_rate));

  return p_rate;
end;
$$;

revoke all on function public.admin_set_commission_bps(integer) from public, anon;
grant execute on function public.admin_set_commission_bps(integer) to authenticated;
