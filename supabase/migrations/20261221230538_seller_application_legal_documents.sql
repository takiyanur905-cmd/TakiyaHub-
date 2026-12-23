-- Seller application legal credential and private evidence upload.
-- At least one qualifying business identifier must be supplied and its evidence
-- must be uploaded before an administrator can approve the seller.
begin;

alter table public.seller_applications
  add column if not exists business_identifier_type text,
  add column if not exists business_identifier_number text;

alter table public.seller_applications
  add constraint seller_applications_identifier_type_check
  check (business_identifier_type is null or business_identifier_type in
    ('trade_license','tin','vat_bin','dbid','ubid','pra'));

create table if not exists public.seller_application_documents (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references public.seller_applications(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  document_type text not null check (document_type in
    ('trade_license','tin','vat_bin','dbid','ubid','pra','supporting_document','product_permit','company_incorporation')),
  object_path text not null unique,
  original_name text not null check (length(original_name) between 1 and 180),
  mime_type text not null check (mime_type in ('application/pdf','image/jpeg','image/png')),
  byte_size bigint not null check (byte_size between 1 and 10485760),
  created_at timestamptz not null default now()
);
create index if not exists seller_application_documents_application_idx
  on public.seller_application_documents(application_id,created_at);

alter table public.seller_application_documents enable row level security;
revoke all on public.seller_application_documents from public, anon, authenticated;
grant select, insert, delete on public.seller_application_documents to authenticated;

drop policy if exists seller_application_documents_owner_admin_read on public.seller_application_documents;
create policy seller_application_documents_owner_admin_read
on public.seller_application_documents for select to authenticated
using (user_id=(select auth.uid()) or public.is_admin());

drop policy if exists seller_application_documents_owner_insert on public.seller_application_documents;
create policy seller_application_documents_owner_insert
on public.seller_application_documents for insert to authenticated
with check (
  user_id=(select auth.uid())
  and exists (
    select 1 from public.seller_applications a
    where a.id=application_id and a.user_id=(select auth.uid()) and a.status='pending'
  )
  and exists (
    select 1 from storage.objects o
    where o.bucket_id='seller-application-documents' and o.name=object_path
      and split_part(o.name,'/',1)=(select auth.uid())::text
      and split_part(o.name,'/',2)=application_id::text
  )
);

drop policy if exists seller_application_documents_owner_delete on public.seller_application_documents;
create policy seller_application_documents_owner_delete
on public.seller_application_documents for delete to authenticated
using (
  user_id=(select auth.uid())
  and exists (select 1 from public.seller_applications a
    where a.id=application_id and a.status='pending')
);

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('seller-application-documents','seller-application-documents',false,10485760,
        array['application/pdf','image/jpeg','image/png'])
on conflict (id) do update set
  public=false,file_size_limit=10485760,
  allowed_mime_types=array['application/pdf','image/jpeg','image/png'];

drop policy if exists seller_app_docs_insert on storage.objects;
create policy seller_app_docs_insert on storage.objects
for insert to authenticated
with check (
  bucket_id='seller-application-documents'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and exists (
    select 1 from public.seller_applications a
    where a.id::text=(storage.foldername(name))[2]
      and a.user_id=(select auth.uid()) and a.status='pending'
  )
);
drop policy if exists seller_app_docs_read on storage.objects;
create policy seller_app_docs_read on storage.objects
for select to authenticated
using (
  bucket_id='seller-application-documents'
  and (
    (storage.foldername(name))[1]=(select auth.uid())::text
    or public.is_admin()
  )
);
drop policy if exists seller_app_docs_delete on storage.objects;
create policy seller_app_docs_delete on storage.objects
for delete to authenticated
using (
  bucket_id='seller-application-documents'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and exists (
    select 1 from public.seller_applications a
    where a.id=((storage.foldername(name))[2])::uuid
      and a.user_id=(select auth.uid()) and a.status='pending'
  )
);

drop function if exists public.apply_as_seller(text,text,text,text);
create or replace function public.apply_as_seller(
  p_legal_name text,
  p_shop_name text,
  p_description text,
  p_contact_phone text,
  p_business_identifier_type text,
  p_business_identifier_number text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid; v_role public.account_role; v_active boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(auth.uid()::text,0));
  select role,is_active into v_role,v_active from public.profiles where id=auth.uid();
  if not found or v_active is distinct from true then raise exception 'Active account required'; end if;
  if v_role in ('seller','admin') then raise exception 'This account cannot submit a seller application'; end if;
  if length(trim(coalesce(p_legal_name,'')))<3
    or length(trim(coalesce(p_shop_name,'')))<2
    or length(trim(coalesce(p_description,'')))<20
    or length(trim(coalesce(p_contact_phone,'')))<7
    or p_business_identifier_type is null
    or p_business_identifier_type not in ('trade_license','tin','vat_bin','dbid','ubid','pra')
    or length(trim(coalesce(p_business_identifier_number,'')))<3 then
    raise exception 'Provide complete seller details and one valid business identifier';
  end if;
  if exists(select 1 from public.seller_applications where user_id=auth.uid() and status='pending') then
    raise exception 'A seller application is already pending review';
  end if;
  insert into public.seller_applications(
    user_id,legal_name,shop_name,description,contact_phone,
    business_identifier_type,business_identifier_number
  ) values (
    auth.uid(),trim(p_legal_name),trim(p_shop_name),trim(p_description),trim(p_contact_phone),
    p_business_identifier_type,trim(p_business_identifier_number)
  ) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.apply_as_seller(text,text,text,text,text,text) from public,anon;
grant execute on function public.apply_as_seller(text,text,text,text,text,text) to authenticated;

create or replace function public.review_seller_application(
  p_application_id uuid,p_approve boolean,p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
declare v_user_id uuid; v_user_active boolean; v_identifier_type text;
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_note is not null and length(trim(p_note))>500 then raise exception 'Review note must be 500 characters or fewer'; end if;
  if not p_approve and length(trim(coalesce(p_note,'')))<5 then
    raise exception 'A rejection reason of at least 5 characters is required';
  end if;
  select user_id,business_identifier_type into v_user_id,v_identifier_type
  from public.seller_applications where id=p_application_id and status='pending' for update;
  if v_user_id is null then raise exception 'Pending application not found'; end if;
  if p_approve then
    select is_active into v_user_active from public.profiles where id=v_user_id for update;
    if v_user_active is distinct from true then raise exception 'Only an active account can be approved as a seller'; end if;
    if not exists (
      select 1 from public.seller_application_documents d
      where d.application_id=p_application_id and d.user_id=v_user_id
        and d.document_type=v_identifier_type
    ) then raise exception 'Required business credential evidence has not been uploaded'; end if;
  end if;
  update public.seller_applications
  set status=case when p_approve then 'approved'::public.seller_application_status else 'rejected'::public.seller_application_status end,
      reviewer_id=auth.uid(),review_note=p_note,reviewed_at=now(),updated_at=now()
  where id=p_application_id;
  if p_approve then update public.profiles set role='seller',updated_at=now() where id=v_user_id; end if;
end $$;
revoke all on function public.review_seller_application(uuid,boolean,text) from public,anon;
grant execute on function public.review_seller_application(uuid,boolean,text) to authenticated;

commit;
