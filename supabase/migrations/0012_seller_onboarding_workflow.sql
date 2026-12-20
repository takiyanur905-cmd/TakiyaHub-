-- Seller onboarding: applicants can submit/update their own business name through a guarded RPC.
-- Approval is the only event that grants the seller role.
begin;

create or replace function public.submit_seller_application(p_business_name text)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_status text;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if length(trim(coalesce(p_business_name,''))) < 2
     or length(trim(p_business_name)) > 120 then
    raise exception 'business name must be between 2 and 120 characters';
  end if;

  insert into public.seller_profiles(user_id,business_name,verification_status)
  values(auth.uid(),trim(p_business_name),'pending')
  on conflict(user_id) do update
    set business_name = excluded.business_name,
        verification_status = case
          when public.seller_profiles.verification_status = 'rejected' then 'pending'
          else public.seller_profiles.verification_status
        end,
        updated_at = now()
    where public.seller_profiles.verification_status in ('pending','rejected')
  returning verification_status into v_status;

  if v_status is null then
    select verification_status into v_status
    from public.seller_profiles where user_id = auth.uid();
  end if;

  if v_status in ('approved','suspended') then
    raise exception 'seller application cannot be changed in its current state';
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,after_data)
  values(auth.uid(),'seller.application.submitted','seller_profile',auth.uid(),
         jsonb_build_object('business_name',trim(p_business_name),'verification_status',v_status));

  return v_status;
end;
$$;

revoke all on function public.submit_seller_application(text) from public,anon;
grant execute on function public.submit_seller_application(text) to authenticated;

-- Keep the review action and seller role grant/revocation in one transaction.
create or replace function public.admin_review_seller(
  p_seller_id uuid,
  p_decision text,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_before jsonb;
begin
  if auth.uid() is null
     or not public.has_any_role(array['super_admin','seller_admin']) then
    raise exception 'seller administrator required';
  end if;
  if p_decision not in ('approved','rejected','suspended')
     or length(trim(coalesce(p_reason,''))) < 5 then
    raise exception 'invalid seller decision';
  end if;

  select to_jsonb(sp) into v_before
  from public.seller_profiles sp
  where user_id = p_seller_id
  for update;

  if v_before is null then raise exception 'seller profile not found'; end if;

  update public.seller_profiles
     set verification_status = p_decision,
         verified_by = auth.uid(),
         verified_at = case when p_decision = 'approved' then now() else null end,
         updated_at = now()
   where user_id = p_seller_id;

  if p_decision = 'approved' then
    insert into public.user_roles(user_id,role,granted_by)
    values(p_seller_id,'seller',auth.uid())
    on conflict(user_id,role) do nothing;
  else
    delete from public.user_roles
    where user_id = p_seller_id and role = 'seller';
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,before_data,after_data)
  values(auth.uid(),'seller.verification.' || p_decision,'seller_profile',p_seller_id,v_before,
         jsonb_build_object('verification_status',p_decision,'reason',trim(p_reason)));
end;
$$;

revoke all on function public.admin_review_seller(uuid,text,text) from public,anon;
grant execute on function public.admin_review_seller(uuid,text,text) to authenticated;

commit;
