
begin;
alter default privileges for role postgres in schema public
  revoke all on tables from public, anon, authenticated;
alter default privileges for role postgres in schema public
  revoke all on sequences from public, anon, authenticated;
revoke update on table public.profiles from public, anon, authenticated;
grant update (display_name, phone) on table public.profiles to authenticated;
revoke delete, truncate, references, trigger
  on table public.products from public, anon, authenticated;
revoke insert, update
  on table public.account_lifecycle_requests from public, anon, authenticated;
grant insert (
  user_id, request_type, status, reason,
  target_active, reviewed_by, reviewed_at
) on table public.account_lifecycle_requests to authenticated;
grant update (
  status, admin_note, reviewed_by, reviewed_at, scheduled_for
) on table public.account_lifecycle_requests to authenticated;
commit;
