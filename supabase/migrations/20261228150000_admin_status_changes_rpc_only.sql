-- Admin account status changes must go through the audited SECURITY DEFINER RPC.
-- Direct authenticated INSERTs into account_lifecycle_requests are owner-only;
-- the SECURITY DEFINER admin_set_account_status function performs its own
-- authorization, self-deactivation, deletion-state and last-Admin checks.
drop policy if exists account_lifecycle_insert on public.account_lifecycle_requests;
create policy account_lifecycle_insert
  on public.account_lifecycle_requests
  for insert
  to authenticated
  with check (
    user_id = (select auth.uid())
    and request_type in ('reactivation','deletion')
    and status = 'requested'
    and target_active is null
    and reviewed_by is null
    and reviewed_at is null
    and scheduled_for is null
    and completed_at is null
    and (
      (
        request_type = 'deletion'
        and exists (
          select 1 from public.profiles p
          where p.id = (select auth.uid())
        )
      )
      or
      (
        request_type = 'reactivation'
        and exists (
          select 1 from public.profiles p
          where p.id = (select auth.uid()) and p.is_active = false
        )
      )
    )
  );
