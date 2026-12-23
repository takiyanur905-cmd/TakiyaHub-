-- Explicit deny policy for browser roles on the internal account-deletion worker queue.
-- RLS was already enabled; no client table privileges are granted.
create policy account_deletion_worker_claims_deny_client_roles
on public.account_deletion_worker_claims
for all
to anon, authenticated
using (false)
with check (false);
