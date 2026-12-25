-- Restrictive deny policy for browser roles on the internal account-deletion worker queue.
-- RLS is enabled and browser table privileges are revoked; this is defense in depth
-- and intersects with any permissive policy that might be added in the future.
create policy account_deletion_worker_claims_deny_client_roles
on public.account_deletion_worker_claims
as restrictive
for all
to anon, authenticated
using (false)
with check (false);
