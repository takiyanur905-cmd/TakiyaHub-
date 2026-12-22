-- DRAFT ONLY: database-level fail-closed payout settlement guard.
-- Keep under supabase/ops/drafts until independently reviewed and approved.
-- This blocks any transition/insert to status='paid', including calls through
-- SECURITY DEFINER RPCs, until a separately approved release explicitly
-- replaces/removes this guard after all settlement gates pass.

begin;

create or replace function public.block_payout_settlement_until_release()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status = 'paid'
     and (tg_op = 'INSERT' or old.status is distinct from 'paid') then
    raise exception 'Payout settlement is disabled until the release gate is approved'
      using errcode = '55000';
  end if;
  return new;
end;
$$;

revoke all on function public.block_payout_settlement_until_release()
  from public, anon, authenticated, service_role;

drop trigger if exists payout_settlement_fail_closed on public.seller_payout_requests;
create trigger payout_settlement_fail_closed
before insert or update of status on public.seller_payout_requests
for each row
execute function public.block_payout_settlement_until_release();

commit;
