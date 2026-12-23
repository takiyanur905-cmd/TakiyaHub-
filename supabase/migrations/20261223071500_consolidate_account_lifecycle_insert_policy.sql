-- Consolidate the owner and Admin INSERT checks into one permissive policy.
-- This preserves both existing authorization paths while removing the duplicate
-- permissive-policy performance warning for authenticated INSERT operations.

drop policy if exists account_lifecycle_admin_insert
  on public.account_lifecycle_requests;

drop policy if exists account_lifecycle_owner_insert
  on public.account_lifecycle_requests;

create policy account_lifecycle_insert
  on public.account_lifecycle_requests
  for insert
  to authenticated
  with check (
    (
      user_id = (select auth.uid())
      and request_type in ('reactivation', 'deletion')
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
            select 1
            from public.profiles p
            where p.id = (select auth.uid())
          )
        )
        or
        (
          request_type = 'reactivation'
          and exists (
            select 1
            from public.profiles p
            where p.id = (select auth.uid())
              and p.is_active = false
          )
        )
      )
    )
    or
    (
      public.is_admin()
      and request_type = 'admin_status_change'
      and status = 'requested'
      and target_active is not null
      and reviewed_by = (select auth.uid())
      and reviewed_at is not null
    )
  );
