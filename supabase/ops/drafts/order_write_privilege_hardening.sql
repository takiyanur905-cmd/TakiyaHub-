-- DRAFT ONLY — least-privilege browser grants for the canonical TakiyaHub schema.
-- Apply only to the reviewed TakiyaHub project after isolated CI passes.
-- This is additive hardening: no rows, business state, or RPC bodies are changed.
--
-- Browser access contract derived from app.js + RLS:
--   anon: published product catalog only.
--   authenticated: read own/admin-scoped rows through RLS; product CRUD via
--     seller policies; product file metadata insert/update; seller documents
--     insert/delete while application is pending; profile display_name/phone
--     column updates only. Orders and seller applications mutate only via RPC.
--
-- Note: this sets defaults for objects created by postgres. Supabase-managed
-- supabase_admin defaults are not alterable by postgres in this project
-- (postgres is not a member of supabase_admin); separately verify the
-- Dashboard "Automatically expose new tables" setting is disabled.

begin;

-- Remove every existing table-level grant from browser roles, then explicitly
-- grant only the operations the current frontend and RLS policies require.
-- Column-level profile UPDATE grants are re-established below.
revoke all privileges on all tables in schema public from anon, authenticated;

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

  -- Customer/seller mutations must go through guarded RPCs except explicit
  -- product/file/document operations.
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

  if has_table_privilege('authenticated','public.profiles','INSERT')
     or has_table_privilege('authenticated','public.profiles','DELETE')
     or has_table_privilege('authenticated','public.profiles','UPDATE') then
    raise exception 'profiles has unexpected table-level write privilege';
  end if;
  if not has_column_privilege('authenticated','public.profiles','display_name','UPDATE')
     or not has_column_privilege('authenticated','public.profiles','phone','UPDATE') then
    raise exception 'safe profile column update grants were not preserved';
  end if;

  if not has_table_privilege('authenticated','public.products','INSERT')
     or not has_table_privilege('authenticated','public.products','UPDATE')
     or not has_table_privilege('authenticated','public.product_files','INSERT')
     or not has_table_privilege('authenticated','public.product_files','UPDATE')
     or not has_table_privilege('authenticated','public.seller_application_documents','INSERT')
     or not has_table_privilege('authenticated','public.seller_application_documents','DELETE') then
    raise exception 'Required seller product/file/document operation grant is missing';
  end if;

  -- Browser roles must not retain TRUNCATE/REFERENCES/TRIGGER on any public table.
  if exists (
    select 1
    from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relkind in ('r','p')
      and (
        has_table_privilege('anon',c.oid,'TRUNCATE')
        or has_table_privilege('authenticated',c.oid,'TRUNCATE')
        or has_table_privilege('anon',c.oid,'REFERENCES')
        or has_table_privilege('authenticated',c.oid,'REFERENCES')
        or has_table_privilege('anon',c.oid,'TRIGGER')
        or has_table_privilege('authenticated',c.oid,'TRIGGER')
      )
  ) then
    raise exception 'Browser roles retain non-application table privileges';
  end if;
end
$assert$;
