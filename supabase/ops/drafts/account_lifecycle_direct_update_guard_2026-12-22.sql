-- Remove direct authenticated UPDATE on lifecycle requests.
-- Mutations remain available only through narrowly checked owner/Admin RPCs.
-- Draft: apply only to disposable CI or an isolated TakiyaHub staging project.
begin;

alter function public.admin_review_account_lifecycle_request(uuid,text,text) security definer;
alter function public.cancel_account_deletion(uuid) security definer;

revoke update on public.account_lifecycle_requests from authenticated;

drop policy if exists account_lifecycle_admin_update on public.account_lifecycle_requests;
drop policy if exists account_lifecycle_owner_cancel on public.account_lifecycle_requests;

-- Reassert explicit execute boundaries after changing execution context.
revoke all on function public.admin_review_account_lifecycle_request(uuid,text,text) from public,anon;
grant execute on function public.admin_review_account_lifecycle_request(uuid,text,text) to authenticated;
revoke all on function public.cancel_account_deletion(uuid) from public,anon;
grant execute on function public.cancel_account_deletion(uuid) to authenticated;

commit;
