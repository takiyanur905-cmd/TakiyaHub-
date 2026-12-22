-- DRAFT ONLY — least-privilege browser grants for the canonical TakiyaHub schema.
-- Apply only to the reviewed TakiyaHub project after isolated CI passes.
-- This changes privileges only; no rows, business state, or RPC bodies are changed.
--
-- Browser access contract derived from app.js + RLS:
--   anon: published product catalog only.
--   authenticated: read own/admin-scoped rows through RLS; product CRUD via
--     seller policies; product file metadata insert/update; seller documents
--     insert/delete while application is pending; profile display_name/phone
--     column updates only. Orders and seller applications mutate only via RPC.
--
-- Default-privilege scope: PostgreSQL applies the postgres-owner defaults below
-- to objects created by postgres. The live project also has separate
-- supabase_admin-owned defaults; this migration cannot change those because
-- postgres is not a member of supabase_admin. Do not treat this migration as
-- hardening future supabase_admin-created objects; review those separately.

begin;

-- Remove table-level and column-level browser grants. Table-level REVOKE does
-- not clear separately granted column privileges, so enumerate and revoke them.
revoke all privileges on all tables in schema public from anon, authenticated;

do $revoke_column_grants$
declare
  r record;
begin
  for r in
    select table_schema, table_name,
           string_agg(format('%I', column_name), ', ' order by ordinal_position) as columns_sql
      from information_schema.columns
     where table_schema='public'
     group by table_schema, table_name
  loop
    execute format(
      'revoke all (%s) on table %I.%I from anon, authenticated',
      r.columns_sql, r.table_schema, r.table_name
    );
  end loop;
end
$revoke_column_grants$;

grant select on table public.products to anon;

grant select on table
  public.profiles,
  public.seller_applications,
  public.products,
  public.orders,
  public.order_items,
  public.ledger_accounts,
  public.ledger_transactions,
  public.ledger_entries,
  public.payment_records,
  public.product_files,
  public.order_status_events,
  public.seller_payout_requests,
  public.seller_payout_events,
  public.seller_application_documents
to authenticated;

grant insert, update on table public.products to authenticated;
grant insert, update on table public.product_files to authenticated;
grant insert, delete on table public.seller_application_documents to authenticated;

-- Keep the existing safe profile-edit contract; no role/status/admin fields.
grant update (display_name, phone) on table public.profiles to authenticated;

-- Prevent non-Data-API privileges (notably TRUNCATE) from remaining available.
revoke all privileges on all sequences in schema public from anon, authenticated;

-- Prevent future postgres-created public objects from being exposed by default.
alter default privileges for role postgres in schema public
  revoke all privileges on tables from anon, authenticated;
alter default privileges for role postgres in schema public
  revoke all privileges on sequences from anon, authenticated;
alter default privileges for role postgres in schema public
  revoke all privileges on functions from anon, authenticated;

-- PostgreSQL grants EXECUTE to PUBLIC on new functions by default. This global
-- revoke is intentional; grant EXECUTE explicitly to each API/RLS caller.
-- Existing function ACLs are not changed by ALTER DEFAULT PRIVILEGES.
alter default privileges for role postgres
  revoke execute on functions from public;

commit;

-- Verification assertions. Run in an isolated disposable database first.
do $assert$
declare
  t text;
  c record;
  has_maintain boolean;
  required_select text[] := array[
    'profiles','seller_applications','products','orders','order_items',
    'ledger_accounts','ledger_transactions','ledger_entries','payment_records',
    'product_files','order_status_events','seller_payout_requests',
    'seller_payout_events','seller_application_documents'
  ];
begin
  -- Anonymous visitors can only read the public product catalog.
  foreach t in array required_select loop
    if t <> 'products' and has_table_privilege('anon', format('public.%I',t), 'SELECT') then
      raise exception 'anon unexpectedly has SELECT on public.%', t;
    end if;
  end loop;
  if not has_table_privilege('anon','public.products','SELECT') then
    raise exception 'anon cannot read the published product catalog';
  end if;

  -- No anon column-level write/reference grants may survive on any public table.
  for c in
    select table_name,column_name from information_schema.columns
     where table_schema='public'
  loop
    if has_column_privilege('anon',format('public.%I',c.table_name),c.column_name,'INSERT')
       or has_column_privilege('anon',format('public.%I',c.table_name),c.column_name,'UPDATE')
       or has_column_privilege('anon',format('public.%I',c.table_name),c.column_name,'REFERENCES') then
      raise exception 'anon retains column privilege on public.%.%', c.table_name,c.column_name;
    end if;
  end loop;

  -- Customer/seller mutations must go through guarded RPCs except explicit
  -- product/file/document operations. Check both table and column privileges.
  foreach t in array array['orders','order_items','seller_applications'] loop
    if has_table_privilege('anon',format('public.%I',t),'INSERT')
       or has_table_privilege('anon',format('public.%I',t),'UPDATE')
       or has_table_privilege('anon',format('public.%I',t),'DELETE')
       or has_table_privilege('authenticated',format('public.%I',t),'INSERT')
       or has_table_privilege('authenticated',format('public.%I',t),'UPDATE')
       or has_table_privilege('authenticated',format('public.%I',t),'DELETE')
       or has_table_privilege('anon',format('public.%I',t),'TRUNCATE')
       or has_table_privilege('authenticated',format('public.%I',t),'TRUNCATE') then
      raise exception 'Unexpected direct browser mutation privilege on public.%', t;
    end if;
  end loop;
  for c in
    select table_name,column_name from information_schema.columns
     where table_schema='public'
       and table_name in ('orders','order_items','seller_applications')
  loop
    if has_column_privilege('authenticated',format('public.%I',c.table_name),c.column_name,'INSERT')
       or has_column_privilege('authenticated',format('public.%I',c.table_name),c.column_name,'UPDATE')
       or has_column_privilege('authenticated',format('public.%I',c.table_name),c.column_name,'REFERENCES') then
      raise exception 'authenticated retains column mutation/reference privilege on public.%.%', c.table_name,c.column_name;
    end if;
  end loop;

  if has_table_privilege('authenticated','public.profiles','INSERT')
     or has_table_privilege('authenticated','public.profiles','DELETE')
     or has_table_privilege('authenticated','public.profiles','UPDATE') then
    raise exception 'profiles has unexpected table-level write privilege';
  end if;
  if not has_column_privilege('authenticated','public.profiles','display_name','UPDATE')
     or not has_column_privilege('authenticated','public.profiles','phone','UPDATE') then
    raise exception 'safe profile column update grants were not preserved';
  end if;
  for c in
    select column_name from information_schema.columns
     where table_schema='public' and table_name='profiles'
       and column_name not in ('display_name','phone')
  loop
    if has_column_privilege('authenticated','public.profiles',c.column_name,'UPDATE') then
      raise exception 'authenticated can update protected profiles column %',c.column_name;
    end if;
  end loop;

  if not has_table_privilege('authenticated','public.products','INSERT')
     or not has_table_privilege('authenticated','public.products','UPDATE')
     or not has_table_privilege('authenticated','public.product_files','INSERT')
     or not has_table_privilege('authenticated','public.product_files','UPDATE')
     or not has_table_privilege('authenticated','public.seller_application_documents','INSERT')
     or not has_table_privilege('authenticated','public.seller_application_documents','DELETE') then
    raise exception 'Required seller product/file/document operation grant is missing';
  end if;

  -- Browser roles must not retain TRUNCATE/REFERENCES/TRIGGER/MAINTAIN.
  if exists (
    select 1
    from pg_class pc join pg_namespace pn on pn.oid=pc.relnamespace
    where pn.nspname='public' and pc.relkind in ('r','p')
      and (
        has_table_privilege('anon',pc.oid,'TRUNCATE')
        or has_table_privilege('authenticated',pc.oid,'TRUNCATE')
        or has_table_privilege('anon',pc.oid,'REFERENCES')
        or has_table_privilege('authenticated',pc.oid,'REFERENCES')
        or has_table_privilege('anon',pc.oid,'TRIGGER')
        or has_table_privilege('authenticated',pc.oid,'TRIGGER')
      )
  ) then
    raise exception 'Browser roles retain non-application table privileges';
  end if;

  -- MAINTAIN is a PostgreSQL 17+ table privilege. Keep this draft runnable
  -- on the PostgreSQL 16 CI compatibility fixture while checking it on 17+.
  if current_setting('server_version_num')::integer >= 170000 then
    execute $maintain_check$
      select exists (
        select 1
          from pg_class pc
          join pg_namespace pn on pn.oid=pc.relnamespace
         where pn.nspname='public' and pc.relkind in ('r','p')
           and (
             has_table_privilege('anon',pc.oid,'MAINTAIN')
             or has_table_privilege('authenticated',pc.oid,'MAINTAIN')
           )
      )
    $maintain_check$ into has_maintain;
    if has_maintain then
      raise exception 'Browser roles retain MAINTAIN privilege on public tables';
    end if;
  end if;
end
$assert$;
