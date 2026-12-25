-- Classified Ads Marketplace core. No payment, promotion, or money movement.
create table if not exists public.classified_ads (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references public.profiles(id) on delete restrict,
  title text not null check (length(trim(title)) between 5 and 140),
  category text not null check (length(trim(category)) between 2 and 80),
  description text not null check (length(trim(description)) between 20 and 5000),
  price_minor bigint not null check (price_minor >= 0),
  currency char(3) not null default 'BDT' check (currency = 'BDT'),
  location text not null check (length(trim(location)) between 2 and 120),
  contact_method text not null check (contact_method in ('phone','email')),
  contact_value text not null check (length(trim(contact_value)) between 5 and 254),
  status text not null default 'pending_review'
    check (status in ('pending_review','published','rejected','archived')),
  review_note text,
  reviewer_id uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists classified_ads_public_catalog_idx
  on public.classified_ads(category, created_at desc)
  where status = 'published';
create index if not exists classified_ads_seller_status_idx
  on public.classified_ads(seller_id, status, created_at desc);
create index if not exists classified_ads_review_queue_idx
  on public.classified_ads(created_at)
  where status = 'pending_review';

drop trigger if exists classified_ads_set_updated_at on public.classified_ads;
create trigger classified_ads_set_updated_at
before update on public.classified_ads
for each row execute function public.set_updated_at();

alter table public.classified_ads enable row level security;
revoke all on public.classified_ads from public, anon, authenticated;
grant all on public.classified_ads to service_role;

create or replace view public.classified_ads_public
with (security_barrier = true) as
select a.id, a.title, a.category, a.description, a.price_minor, a.currency,
       a.location, a.created_at, a.updated_at
from public.classified_ads a
join public.profiles p on p.id = a.seller_id
where a.status = 'published' and p.role = 'seller' and p.is_active = true;
revoke all on public.classified_ads_public from public;
grant select on public.classified_ads_public to anon, authenticated;

create or replace function public.create_classified_ad(
  p_title text, p_category text, p_description text, p_price_minor bigint,
  p_location text, p_contact_method text, p_contact_value text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not exists(select 1 from public.profiles p where p.id=auth.uid()
                and p.role='seller' and p.is_active=true) then
    raise exception 'Active seller account required';
  end if;
  if length(trim(coalesce(p_title,''))) not between 5 and 140
     or length(trim(coalesce(p_category,''))) not between 2 and 80
     or length(trim(coalesce(p_description,''))) not between 20 and 5000
     or p_price_minor is null or p_price_minor < 0
     or length(trim(coalesce(p_location,''))) not between 2 and 120
     or p_contact_method not in ('phone','email')
     or length(trim(coalesce(p_contact_value,''))) not between 5 and 254 then
    raise exception 'Invalid classified ad details';
  end if;
  insert into public.classified_ads(
    seller_id,title,category,description,price_minor,location,contact_method,contact_value
  ) values (
    auth.uid(),trim(p_title),trim(p_category),trim(p_description),p_price_minor,
    trim(p_location),p_contact_method,trim(p_contact_value)
  ) returning id into v_id;
  return v_id;
end $$;

create or replace function public.update_classified_ad(
  p_ad_id uuid, p_title text, p_category text, p_description text,
  p_price_minor bigint, p_location text, p_contact_method text, p_contact_value text
) returns boolean
language plpgsql security definer set search_path = ''
as $$
declare v_rows integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if length(trim(coalesce(p_title,''))) not between 5 and 140
     or length(trim(coalesce(p_category,''))) not between 2 and 80
     or length(trim(coalesce(p_description,''))) not between 20 and 5000
     or p_price_minor is null or p_price_minor < 0
     or length(trim(coalesce(p_location,''))) not between 2 and 120
     or p_contact_method not in ('phone','email')
     or length(trim(coalesce(p_contact_value,''))) not between 5 and 254 then
    raise exception 'Invalid classified ad details';
  end if;
  update public.classified_ads a set
    title=trim(p_title),category=trim(p_category),description=trim(p_description),
    price_minor=p_price_minor,location=trim(p_location),
    contact_method=p_contact_method,contact_value=trim(p_contact_value),
    status='pending_review',review_note=null,reviewer_id=null,reviewed_at=null
  where a.id=p_ad_id and a.seller_id=auth.uid()
    and a.status in ('rejected','archived')
    and exists(select 1 from public.profiles p where p.id=auth.uid()
               and p.role='seller' and p.is_active=true);
  get diagnostics v_rows = row_count;
  return v_rows=1;
end $$;

create or replace function public.get_my_classified_ads()
returns table(
  id uuid,title text,category text,description text,price_minor bigint,currency char(3),
  location text,contact_method text,contact_value text,status text,review_note text,
  created_at timestamptz,updated_at timestamptz
)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  return query select a.id,a.title,a.category,a.description,a.price_minor,a.currency,
    a.location,a.contact_method,a.contact_value,a.status,a.review_note,a.created_at,a.updated_at
  from public.classified_ads a where a.seller_id=auth.uid()
  order by a.created_at desc;
end $$;

create or replace function public.admin_list_classified_ads()
returns table(
  id uuid,seller_id uuid,title text,category text,description text,price_minor bigint,
  currency char(3),location text,contact_method text,contact_value text,status text,
  review_note text,created_at timestamptz
)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  return query select a.id,a.seller_id,a.title,a.category,a.description,a.price_minor,
    a.currency,a.location,a.contact_method,a.contact_value,a.status,a.review_note,a.created_at
  from public.classified_ads a where a.status='pending_review'
  order by a.created_at asc;
end $$;

create or replace function public.review_classified_ad(
  p_ad_id uuid,p_approve boolean,p_note text default null
) returns boolean
language plpgsql security definer set search_path = ''
as $$
declare v_rows integer;
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_note is not null and length(trim(p_note))>500 then
    raise exception 'Review note must be 500 characters or fewer';
  end if;
  if not p_approve and length(trim(coalesce(p_note,'')))<5 then
    raise exception 'A rejection reason of at least 5 characters is required';
  end if;
  update public.classified_ads a set
    status=case when p_approve then 'published' else 'rejected' end,
    review_note=p_note,reviewer_id=auth.uid(),reviewed_at=now()
  where a.id=p_ad_id and a.status='pending_review';
  get diagnostics v_rows = row_count;
  return v_rows=1;
end $$;

revoke all on function public.create_classified_ad(text,text,text,bigint,text,text,text) from public,anon;
revoke all on function public.update_classified_ad(uuid,text,text,text,bigint,text,text,text) from public,anon;
revoke all on function public.get_my_classified_ads() from public,anon;
revoke all on function public.admin_list_classified_ads() from public,anon;
revoke all on function public.review_classified_ad(uuid,boolean,text) from public,anon;
grant execute on function public.create_classified_ad(text,text,text,bigint,text,text,text) to authenticated;
grant execute on function public.update_classified_ad(uuid,text,text,text,bigint,text,text,text) to authenticated;
grant execute on function public.get_my_classified_ads() to authenticated;
grant execute on function public.admin_list_classified_ads() to authenticated;
grant execute on function public.review_classified_ad(uuid,boolean,text) to authenticated;
