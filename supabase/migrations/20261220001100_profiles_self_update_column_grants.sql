-- Prevent public/authenticated users from self-assigning privileged profile fields.
-- RLS controls which row may be updated; column grants control which fields.
begin;
revoke update on table public.profiles from public, anon, authenticated;
grant update (display_name, phone) on table public.profiles to authenticated;
commit;
