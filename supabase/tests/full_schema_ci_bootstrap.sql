-- Minimal Supabase-compatible platform stubs for disposable PostgreSQL CI only.
-- This bootstraps Auth and Storage catalog shapes required by migrations 001–016.
-- Never run against a hosted Supabase project.
\set ON_ERROR_STOP on
create extension if not exists pgcrypto;
do $$ begin create role anon nologin; exception when duplicate_object then null; end $$;
do $$ begin create role authenticated nologin; exception when duplicate_object then null; end $$;
do $$ begin create role service_role nologin bypassrls; exception when duplicate_object then null; end $$;
create schema if not exists auth;
create schema if not exists storage;
create table auth.users(
 id uuid primary key,
 raw_user_meta_data jsonb not null default '{}'::jsonb
);
create or replace function auth.uid()
returns uuid language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
create or replace function auth.role()
returns text language sql stable
as $$ select nullif(current_setting('request.jwt.claim.role',true),'') $$;
create or replace function auth.jwt()
returns jsonb language sql stable
as $$ select jsonb_build_object('role',nullif(current_setting('request.jwt.claim.role',true),'')) $$;
create table storage.buckets(
 id text primary key,
 name text not null,
 public boolean not null default false,
 file_size_limit bigint,
 allowed_mime_types text[]
);
create table storage.objects(
 id uuid primary key default gen_random_uuid(),
 bucket_id text not null references storage.buckets(id),
 name text not null,
 metadata jsonb not null default '{}'::jsonb,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(bucket_id,name)
);
alter table storage.objects enable row level security;
-- Supabase grants object reads to authenticated clients; RLS remains the row gate.
grant select on storage.objects to authenticated;
-- Match Supabase's service-role access used by trusted Storage validation tests.
grant select,insert,update,delete on storage.objects to service_role;
create or replace function storage.foldername(name text)
returns text[] language sql immutable
as $$ select case when name is null or name='' then array[]::text[] else string_to_array(name,'/') end $$;
grant usage on schema auth,storage to anon,authenticated,service_role;
grant execute on function auth.uid() to public;
grant execute on function auth.role() to public;
grant execute on function auth.jwt() to public;
grant execute on function storage.foldername(text) to public;
