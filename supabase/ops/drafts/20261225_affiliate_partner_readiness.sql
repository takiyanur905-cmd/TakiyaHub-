-- Draft-only affiliate partner registry. No links are enabled or tracked.
begin;

create table if not exists public.affiliate_partner_registry (
  id uuid primary key default gen_random_uuid(),
  partner_code text not null unique
    check (partner_code ~ '^[a-z0-9][a-z0-9_-]{1,39}$'),
  partner_name text not null check (length(trim(partner_name)) between 2 and 100),
  program_status text not null default 'not_submitted'
    check (program_status in ('not_submitted','pending','approved','rejected')),
  destination_host text not null
    check (destination_host ~ '^[A-Za-z0-9.-]+\.[A-Za-z]{2,}$'),
  affiliate_url text,
  disclosure_text text not null check (length(trim(disclosure_text)) between 20 and 500),
  is_enabled boolean not null default false check (is_enabled=false),
  created_by uuid references public.profiles(id) on delete set null,
  updated_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (
    affiliate_url is null
    or (
      program_status='approved'
      and affiliate_url ~ '^https://[A-Za-z0-9.-]+(/|[?#]|$)'
      and lower(substring(affiliate_url from '^https://([^/?#]+)'))=lower(destination_host)
    )
  ),
  check (program_status<>'approved' or affiliate_url is not null)
);

alter table public.affiliate_partner_registry enable row level security;
revoke all on public.affiliate_partner_registry from public,anon,authenticated;
grant select(partner_code,partner_name,program_status,destination_host,affiliate_url,disclosure_text,is_enabled,created_at,updated_at)
  on public.affiliate_partner_registry to anon,authenticated;

drop policy if exists affiliate_partner_admin_read on public.affiliate_partner_registry;
create policy affiliate_partner_admin_read on public.affiliate_partner_registry
for select to authenticated using (public.is_admin());
drop policy if exists affiliate_partner_public_read on public.affiliate_partner_registry;
create policy affiliate_partner_public_read on public.affiliate_partner_registry
for select to anon,authenticated using (program_status='approved' and is_enabled=true);

create or replace view public.active_affiliate_partners
with (security_invoker=true) as
select partner_code,partner_name,destination_host,affiliate_url,disclosure_text
from public.affiliate_partner_registry
where program_status='approved' and is_enabled=true;
revoke all on public.active_affiliate_partners from public;
grant select on public.active_affiliate_partners to anon,authenticated;

create or replace function public.manage_affiliate_partner(
  p_partner_code text,
  p_partner_name text,
  p_program_status text,
  p_destination_host text,
  p_affiliate_url text,
  p_disclosure_text text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_url text;
  v_id uuid;
begin
  if not public.is_admin() then raise exception 'Admin permission required'; end if;
  if p_partner_code is null or p_partner_code !~ '^[a-z0-9][a-z0-9_-]{1,39}$' then
    raise exception 'Partner code must be a lowercase slug';
  end if;
  if p_partner_name is null or length(trim(p_partner_name)) not between 2 and 100 then
    raise exception 'Partner name must be 2–100 characters';
  end if;
  if p_program_status is null or p_program_status not in ('not_submitted','pending','approved','rejected') then
    raise exception 'Invalid affiliate program status';
  end if;
  if p_destination_host is null or p_destination_host !~ '^[A-Za-z0-9.-]+\.[A-Za-z]{2,}$' then
    raise exception 'A valid destination host is required';
  end if;
  if p_disclosure_text is null or length(trim(p_disclosure_text)) not between 20 and 500 then
    raise exception 'A clear affiliate disclosure of 20–500 characters is required';
  end if;
  v_url:=nullif(trim(coalesce(p_affiliate_url,'')),'');
  if p_program_status='approved' and v_url is null then
    raise exception 'Approved affiliate partner requires its exact program URL';
  end if;
  if p_program_status<>'approved' and v_url is not null then
    raise exception 'Affiliate URL cannot be stored before program approval';
  end if;
  if v_url is not null and (
    v_url !~ '^https://[A-Za-z0-9.-]+(/|[?#]|$)'
    or lower(substring(v_url from '^https://([^/?#]+)'))<>lower(p_destination_host)
  ) then raise exception 'Affiliate URL must use HTTPS and match the approved destination host'; end if;

  insert into public.affiliate_partner_registry(
    partner_code,partner_name,program_status,destination_host,affiliate_url,disclosure_text,
    is_enabled,created_by,updated_by
  ) values (
    p_partner_code,trim(p_partner_name),p_program_status,lower(p_destination_host),v_url,
    trim(p_disclosure_text),false,auth.uid(),auth.uid()
  )
  on conflict(partner_code) do update set
    partner_name=excluded.partner_name,
    program_status=excluded.program_status,
    destination_host=excluded.destination_host,
    affiliate_url=excluded.affiliate_url,
    disclosure_text=excluded.disclosure_text,
    is_enabled=false,
    updated_by=auth.uid(),
    updated_at=now()
  returning id into v_id;
  return v_id;
end $$;
revoke all on function public.manage_affiliate_partner(text,text,text,text,text,text) from public,anon,service_role;
grant execute on function public.manage_affiliate_partner(text,text,text,text,text,text) to authenticated;

drop trigger if exists affiliate_partner_registry_updated_at on public.affiliate_partner_registry;
create trigger affiliate_partner_registry_updated_at before update on public.affiliate_partner_registry
for each row execute function public.set_updated_at();

commit;
