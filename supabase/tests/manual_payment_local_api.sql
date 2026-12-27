\set ON_ERROR_STOP on
-- Disposable local Supabase API fixture. The local CLI has already applied
-- the repository migrations, including Auth -> profiles trigger and profile RLS.
-- Create only the draft-only Manual Payment table absent from production migrations.
create table if not exists public.manual_payment_provider_settings (
  provider text primary key check (provider in ('bkash','nagad')),
  enabled boolean not null default false,
  account_type text,
  recipient_name text,
  account_number_ciphertext text,
  approved_at timestamptz,
  approval_reference text
);
alter table public.manual_payment_provider_settings enable row level security;
grant all on public.manual_payment_provider_settings to service_role;

create policy "local integration users upload only to own storage folder"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'manual-payment-integration'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );
create policy "local integration users read only own storage folder"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'manual-payment-integration'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );
notify pgrst, 'reload schema';
