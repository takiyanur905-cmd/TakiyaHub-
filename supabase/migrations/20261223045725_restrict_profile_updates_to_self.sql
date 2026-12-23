-- Keep profile edits limited to the signed-in account.
-- Admin account activation/deactivation is performed only by the audited
-- account-lifecycle RPC and its SECURITY DEFINER trigger, not direct profile UPDATE.
drop policy if exists profiles_update_self_or_admin on public.profiles;

create policy profiles_update_self
on public.profiles
for update
to authenticated
using (id = (select auth.uid()))
with check (id = (select auth.uid()));
