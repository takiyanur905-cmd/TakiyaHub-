-- TakiyaHub feature-domain schema for the 18 approved revenue streams.
begin;

create or replace function public.has_any_role(p_roles text[])
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists (
    select 1 from public.user_roles r
    where r.user_id = auth.uid() and r.role = any(p_roles)
  );
$$;
revoke all on function public.has_any_role(text[]) from public, anon;
grant execute on function public.has_any_role(text[]) to authenticated, service_role;

create table if not exists public.ad_campaigns (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id),
 title text not null, advertiser_name text not null, placement text not null,
 starts_at timestamptz, ends_at timestamptz, budget_paisa bigint not null default 0 check(budget_paisa>=0),
 status text not null default 'draft' check(status in ('draft','pending_review','active','paused','completed','rejected')),
 created_at timestamptz not null default now()
);
create table if not exists public.digital_products (
 id uuid primary key default gen_random_uuid(), seller_id uuid not null references auth.users(id),
 title text not null, description text, price_paisa bigint not null check(price_paisa>=0),
 file_object_path text not null, version integer not null default 1 check(version>0),
 status text not null default 'draft' check(status in ('draft','pending_review','published','rejected','archived')),
 created_at timestamptz not null default now()
);
create table if not exists public.affiliate_programs (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id),
 merchant_name text not null, program_name text not null, destination_url text not null,
 commission_bps integer not null check(commission_bps between 0 and 10000),
 status text not null default 'pending_review' check(status in ('pending_review','active','paused','rejected')),
 created_at timestamptz not null default now()
);
create table if not exists public.affiliate_clicks (
 id uuid primary key default gen_random_uuid(), program_id uuid not null references public.affiliate_programs(id),
 referrer_user_id uuid references auth.users(id), click_token_hash text not null unique,
 clicked_at timestamptz not null default now(), converted_order_id uuid references public.orders(id)
);
create table if not exists public.sponsored_campaigns (
 id uuid primary key default gen_random_uuid(), sponsor_id uuid not null references auth.users(id),
 title text not null, content jsonb not null default '{}'::jsonb,
 starts_at timestamptz, ends_at timestamptz, price_paisa bigint not null check(price_paisa>=0),
 status text not null default 'pending_review' check(status in ('pending_review','approved','active','completed','rejected')),
 created_at timestamptz not null default now()
);
create table if not exists public.service_listings (
 id uuid primary key default gen_random_uuid(), seller_id uuid not null references auth.users(id),
 title text not null, description text not null, price_paisa bigint not null check(price_paisa>=0),
 delivery_days integer check(delivery_days>=0), status text not null default 'draft'
 check(status in ('draft','pending_review','published','rejected','archived')), created_at timestamptz not null default now()
);
create table if not exists public.classified_listings (
 id uuid primary key default gen_random_uuid(), seller_id uuid not null references auth.users(id),
 title text not null, description text not null, price_paisa bigint check(price_paisa>=0),
 location_label text, expires_at timestamptz,
 status text not null default 'pending_review' check(status in ('pending_review','published','sold','expired','rejected')),
 created_at timestamptz not null default now()
);
create table if not exists public.business_directory_entries (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id),
 business_name text not null, category text not null, description text,
 contact_public jsonb not null default '{}'::jsonb, address_public text,
 status text not null default 'pending_review' check(status in ('pending_review','published','suspended','rejected')),
 created_at timestamptz not null default now()
);
create table if not exists public.job_posts (
 id uuid primary key default gen_random_uuid(), employer_id uuid not null references auth.users(id),
 title text not null, description text not null, employment_type text not null,
 location_label text, salary_min_paisa bigint check(salary_min_paisa>=0), salary_max_paisa bigint check(salary_max_paisa>=0),
 application_deadline timestamptz, listing_fee_paisa bigint not null default 0 check(listing_fee_paisa>=0),
 status text not null default 'pending_review' check(status in ('pending_review','published','closed','rejected')),
 created_at timestamptz not null default now(),
 check(salary_max_paisa is null or salary_min_paisa is null or salary_max_paisa>=salary_min_paisa)
);
create table if not exists public.courses (
 id uuid primary key default gen_random_uuid(), instructor_id uuid not null references auth.users(id),
 title text not null, description text, price_paisa bigint not null check(price_paisa>=0),
 content_manifest jsonb not null default '[]'::jsonb,
 status text not null default 'draft' check(status in ('draft','pending_review','published','archived','rejected')),
 created_at timestamptz not null default now()
);
create table if not exists public.membership_plans (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id),
 name text not null, description text, price_paisa bigint not null check(price_paisa>=0),
 billing_interval text not null check(billing_interval in ('monthly','quarterly','yearly')),
 benefits jsonb not null default '[]'::jsonb, is_active boolean not null default false,
 created_at timestamptz not null default now()
);
create table if not exists public.saas_products (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id),
 name text not null, description text, service_url text,
 status text not null default 'draft' check(status in ('draft','pending_review','published','suspended')),
 created_at timestamptz not null default now()
);
create table if not exists public.saas_plans (
 id uuid primary key default gen_random_uuid(), product_id uuid not null references public.saas_products(id) on delete cascade,
 name text not null, price_paisa bigint not null check(price_paisa>=0),
 billing_interval text not null check(billing_interval in ('monthly','quarterly','yearly')),
 quota jsonb not null default '{}'::jsonb, is_active boolean not null default false
);
create table if not exists public.events (
 id uuid primary key default gen_random_uuid(), organizer_id uuid not null references auth.users(id),
 title text not null, description text, venue text, starts_at timestamptz not null, ends_at timestamptz not null,
 status text not null default 'draft' check(status in ('draft','pending_review','published','cancelled','completed')),
 created_at timestamptz not null default now(), check(ends_at>starts_at)
);
create table if not exists public.event_ticket_types (
 id uuid primary key default gen_random_uuid(), event_id uuid not null references public.events(id) on delete cascade,
 name text not null, price_paisa bigint not null check(price_paisa>=0),
 capacity integer not null check(capacity>=0), sold_count integer not null default 0 check(sold_count between 0 and capacity)
);
create table if not exists public.appointment_services (
 id uuid primary key default gen_random_uuid(), provider_id uuid not null references auth.users(id),
 title text not null, duration_minutes integer not null check(duration_minutes between 5 and 1440),
 price_paisa bigint not null check(price_paisa>=0), timezone_name text not null default 'Asia/Dhaka',
 status text not null default 'draft' check(status in ('draft','published','paused')),
 created_at timestamptz not null default now()
);
create table if not exists public.appointment_slots (
 id uuid primary key default gen_random_uuid(), service_id uuid not null references public.appointment_services(id) on delete cascade,
 starts_at timestamptz not null, ends_at timestamptz not null,
 status text not null default 'available' check(status in ('available','held','booked','cancelled')),
 unique(service_id,starts_at), check(ends_at>starts_at)
);
create table if not exists public.physical_products (
 id uuid primary key default gen_random_uuid(), seller_id uuid not null references auth.users(id),
 title text not null, description text, sku text, price_paisa bigint not null check(price_paisa>=0),
 stock_quantity integer not null default 0 check(stock_quantity>=0),
 status text not null default 'draft' check(status in ('draft','pending_review','published','out_of_stock','archived')),
 created_at timestamptz not null default now(), unique(seller_id,sku)
);
create table if not exists public.reseller_offers (
 id uuid primary key default gen_random_uuid(), reseller_id uuid not null references auth.users(id),
 service_type text not null check(service_type in ('hosting','domain')),
 provider_name text not null, plan_name text not null, retail_price_paisa bigint not null check(retail_price_paisa>=0),
 terms_url text, status text not null default 'pending_review' check(status in ('pending_review','active','paused','rejected')),
 created_at timestamptz not null default now()
);
create table if not exists public.print_products (
 id uuid primary key default gen_random_uuid(), designer_id uuid not null references auth.users(id),
 title text not null, design_object_path text not null, product_type text not null,
 base_cost_paisa bigint not null check(base_cost_paisa>=0), retail_price_paisa bigint not null check(retail_price_paisa>=base_cost_paisa),
 status text not null default 'draft' check(status in ('draft','pending_review','published','archived')),
 created_at timestamptz not null default now()
);
create table if not exists public.lead_forms (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id),
 title text not null, fields_schema jsonb not null, consent_text text not null,
 status text not null default 'draft' check(status in ('draft','published','paused','archived')),
 created_at timestamptz not null default now()
);
create table if not exists public.leads (
 id uuid primary key default gen_random_uuid(), form_id uuid not null references public.lead_forms(id),
 submitted_by uuid references auth.users(id), response_data jsonb not null,
 consented_at timestamptz not null, status text not null default 'new' check(status in ('new','qualified','contacted','converted','closed')),
 created_at timestamptz not null default now()
);
create table if not exists public.newsletters (
 id uuid primary key default gen_random_uuid(), publisher_id uuid not null references auth.users(id),
 title text not null, description text, price_paisa bigint not null default 0 check(price_paisa>=0),
 cadence text not null check(cadence in ('weekly','monthly','quarterly')),
 status text not null default 'draft' check(status in ('draft','pending_review','published','paused')),
 created_at timestamptz not null default now()
);
create table if not exists public.newsletter_issues (
 id uuid primary key default gen_random_uuid(), newsletter_id uuid not null references public.newsletters(id) on delete cascade,
 subject text not null, body_markdown text not null, publish_at timestamptz,
 status text not null default 'draft' check(status in ('draft','scheduled','published','withdrawn')),
 created_at timestamptz not null default now()
);

create table if not exists public.audit_logs (
 id bigint generated always as identity primary key, actor_id uuid references auth.users(id),
 action text not null, entity_type text not null, entity_id uuid,
 before_data jsonb, after_data jsonb, request_id text,
 created_at timestamptz not null default now()
);
create index if not exists audit_logs_created_idx on public.audit_logs(created_at desc);
create index if not exists affiliate_clicks_program_idx on public.affiliate_clicks(program_id,clicked_at desc);
create index if not exists leads_form_status_idx on public.leads(form_id,status);
create index if not exists appointment_slots_start_idx on public.appointment_slots(starts_at) where status='available';
create index if not exists event_ticket_types_event_idx on public.event_ticket_types(event_id);

-- RLS defaults: owners manage their own domain records; public reads only published/active catalog entries.
do $
declare r record;
begin
 for r in select * from (values
  ('ad_campaigns','owner_id'),('digital_products','seller_id'),('affiliate_programs','owner_id'),
  ('sponsored_campaigns','sponsor_id'),('service_listings','seller_id'),('classified_listings','seller_id'),
  ('business_directory_entries','owner_id'),('job_posts','employer_id'),('courses','instructor_id'),
  ('membership_plans','owner_id'),('saas_products','owner_id'),('events','organizer_id'),
  ('appointment_services','provider_id'),('physical_products','seller_id'),('reseller_offers','reseller_id'),
  ('print_products','designer_id'),('lead_forms','owner_id'),('newsletters','publisher_id')
 ) as x(table_name,owner_column)
 loop
   execute format('alter table public.%I enable row level security',r.table_name);
   execute format('create policy %I on public.%I for select to authenticated using (%I = auth.uid() or public.has_any_role(array[''super_admin'',''content_admin'',''seller_admin'']))',r.table_name||'_owner_or_admin_read',r.table_name,r.owner_column);
   execute format('create policy %I on public.%I for insert to authenticated with check (%I = auth.uid())',r.table_name||'_owner_insert',r.table_name,r.owner_column);
   execute format('create policy %I on public.%I for update to authenticated using (%I = auth.uid()) with check (%I = auth.uid())',r.table_name||'_owner_update',r.table_name,r.owner_column,r.owner_column);
 end loop;
end $;

alter table public.affiliate_clicks enable row level security;
create policy affiliate_clicks_read_owner on public.affiliate_clicks for select to authenticated
using (exists(select 1 from public.affiliate_programs p where p.id=program_id and p.owner_id=auth.uid()) or public.has_any_role(array['super_admin','analyst']));
alter table public.saas_plans enable row level security;
create policy saas_plans_read_parent_owner on public.saas_plans for select to authenticated
using (exists(select 1 from public.saas_products p where p.id=product_id and p.owner_id=auth.uid()) or public.has_any_role(array['super_admin','content_admin']));
alter table public.event_ticket_types enable row level security;
create policy ticket_types_read_event_owner on public.event_ticket_types for select to authenticated
using (exists(select 1 from public.events e where e.id=event_id and e.organizer_id=auth.uid()) or public.has_any_role(array['super_admin','content_admin']));
alter table public.appointment_slots enable row level security;
create policy appointment_slots_read_provider on public.appointment_slots for select to authenticated
using (exists(select 1 from public.appointment_services s where s.id=service_id and s.provider_id=auth.uid()));
alter table public.leads enable row level security;
create policy leads_read_form_owner on public.leads for select to authenticated
using (exists(select 1 from public.lead_forms f where f.id=form_id and f.owner_id=auth.uid()) or public.has_any_role(array['super_admin','analyst']));
alter table public.newsletter_issues enable row level security;
create policy newsletter_issues_read_publisher on public.newsletter_issues for select to authenticated
using (exists(select 1 from public.newsletters n where n.id=newsletter_id and n.publisher_id=auth.uid()));
alter table public.audit_logs enable row level security;
create policy audit_logs_read_admin on public.audit_logs for select to authenticated
using (public.has_any_role(array['super_admin','finance_admin','content_admin','seller_admin','support_admin','analyst']));
-- No client-side insert/update/delete policies for audit logs or affiliate conversion attribution.
commit;
