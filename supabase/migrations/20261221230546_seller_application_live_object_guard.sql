-- Forward-only security correction: seller approval must verify the live private
-- Storage object, not only a metadata row. This is branch/release preparation;
-- do not apply to the primary Supabase project without separate approval.

begin;

create or replace function public.review_seller_application(
  p_application_id uuid,p_approve boolean,p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_user_id uuid;
  v_user_active boolean;
  v_identifier_type text;
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_note is not null and length(trim(p_note))>500 then
    raise exception 'Review note must be 500 characters or fewer';
  end if;
  if not p_approve and length(trim(coalesce(p_note,'')))<5 then
    raise exception 'A rejection reason of at least 5 characters is required';
  end if;

  select user_id,business_identifier_type
    into v_user_id,v_identifier_type
    from public.seller_applications
   where id=p_application_id and status='pending'
   for update;
  if v_user_id is null then raise exception 'Pending application not found'; end if;

  if p_approve then
    select is_active into v_user_active
      from public.profiles where id=v_user_id for update;
    if v_user_active is distinct from true then
      raise exception 'Only an active account can be approved as a seller';
    end if;

    -- A metadata row is not proof that its Storage object still exists.
    -- Require the exact private bucket/path and owner/application path segments.
    if not exists (
      select 1
        from public.seller_application_documents d
        join storage.objects o
          on o.bucket_id='seller-application-documents'
         and o.name=d.object_path
       where d.application_id=p_application_id
         and d.user_id=v_user_id
         and d.document_type=v_identifier_type
         and split_part(d.object_path,'/',1)=v_user_id::text
         and split_part(d.object_path,'/',2)=p_application_id::text
    ) then
      raise exception 'Required business credential file is missing from private Storage';
    end if;
  end if;

  update public.seller_applications
     set status=case when p_approve then 'approved'::public.seller_application_status
                     else 'rejected'::public.seller_application_status end,
         reviewer_id=auth.uid(),review_note=p_note,reviewed_at=now(),updated_at=now()
   where id=p_application_id;

  if p_approve then
    update public.profiles set role='seller',updated_at=now() where id=v_user_id;
  end if;
end $$;

revoke all on function public.review_seller_application(uuid,boolean,text) from public,anon;
grant execute on function public.review_seller_application(uuid,boolean,text) to authenticated;

commit;
