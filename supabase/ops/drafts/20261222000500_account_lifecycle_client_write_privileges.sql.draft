-- Restrict account-lifecycle client writes to the exact fields used by owner requests.
-- Worker lease tokens/expiry are backend-only; Admin review and status changes use RPCs.
begin;

revoke insert, update on table public.account_lifecycle_requests
  from public, anon, authenticated;

grant insert (
  user_id, request_type, status, reason,
  target_active, reviewed_by, reviewed_at
) on table public.account_lifecycle_requests to authenticated;

-- The only direct client update is an owner's pending-deletion cancellation.
-- RLS and the immutable-request trigger enforce the row and transition boundary.
grant update (status) on table public.account_lifecycle_requests to authenticated;

-- Admin decisions already use the authorization-checked SECURITY DEFINER RPC.
-- No browser role, including Admin sessions, should mutate lifecycle rows directly.
drop policy if exists account_lifecycle_admin_update on public.account_lifecycle_requests;

commit;
