-- DRAFT ONLY: narrow Seller Payable Summary to the actual Seller NET liability.
-- Do not apply to Live until this draft has been reviewed and approved.

create or replace function public.get_seller_payable_summary()
returns table(currency character, accrued_payable_minor bigint)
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
  if v_user is null then raise exception 'Authentication required'; end if;

  select role, is_active into v_role, v_active
    from public.profiles where id = v_user;

  if not found or v_role <> 'seller' or v_active is distinct from true then
    raise exception 'Active seller account required';
  end if;

  -- Seller NET is held only in the seller-owned BDT liability account.
  -- Exclude future seller-owned asset, income, expense, equity, and non-BDT
  -- accounts from this payable balance.
  return query
  select a.currency,
         coalesce(sum(e.credit_minor - e.debit_minor), 0)::bigint
    from public.ledger_accounts a
    left join public.ledger_entries e on e.account_id = a.id
   where a.seller_id = v_user
     and a.account_type = 'liability'
     and a.currency = 'BDT'
     and a.is_active = true
   group by a.currency
  union all
  select 'BDT'::char(3), 0::bigint
   where not exists (
     select 1 from public.ledger_accounts a
      where a.seller_id = v_user
        and a.account_type = 'liability'
        and a.currency = 'BDT'
        and a.is_active = true
   );
end
$$;

revoke all on function public.get_seller_payable_summary() from public, anon;
grant execute on function public.get_seller_payable_summary() to authenticated;
