-- Align the seller-facing payable summary with the exact account scope
-- used by request_seller_payout(): active BDT liability only.
-- This is a forward-only function correction; it does not alter ledger data,
-- balances, payout requests, or any live payment capability.

begin;

create or replace function public.get_seller_payable_summary()
returns table(currency char(3), accrued_payable_minor bigint)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_role public.account_role;
  v_active boolean;
begin
  if v_user is null then
    raise exception 'Authentication required';
  end if;

  select role,is_active
    into v_role,v_active
    from public.profiles
   where id=v_user;

  if not found or v_role <> 'seller' or v_active is distinct from true then
    raise exception 'Active seller account required';
  end if;

  -- Match request_seller_payout(): only an active BDT liability account
  -- represents accrued seller payable. Always return one BDT row so the
  -- dashboard has a stable zero balance before the first earning.
  return query
  select 'BDT'::char(3),
         coalesce(sum(e.credit_minor-e.debit_minor),0)::bigint
    from public.ledger_accounts a
    left join public.ledger_entries e on e.account_id=a.id
   where a.seller_id=v_user
     and a.account_type='liability'
     and a.currency='BDT'
     and a.is_active=true;
end
$$;

revoke all on function public.get_seller_payable_summary() from public,anon;
grant execute on function public.get_seller_payable_summary() to authenticated;

commit;
