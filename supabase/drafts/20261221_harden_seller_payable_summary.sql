-- TakiyaHub draft-only hardening patch
-- Target: primary marketplace project botosranvfrifjfudbtc
-- DO NOT APPLY until isolated PostgreSQL tests and frontend contract review pass.
-- Finding: get_seller_payable_summary previously aggregated every active seller-linked
-- account, while payout requests correctly restrict to active BDT liability accounts.

create or replace function public.get_seller_payable_summary()
returns table(currency character, accrued_payable_minor bigint)
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_user uuid := auth.uid();
  v_role public.account_role;
  v_active boolean;
begin
  if v_user is null then
    raise exception 'Authentication required';
  end if;

  select role, is_active
    into v_role, v_active
    from public.profiles
   where id = v_user;

  if not found or v_role <> 'seller' or v_active is distinct from true then
    raise exception 'Active seller account required';
  end if;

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
     select 1
       from public.ledger_accounts a
      where a.seller_id = v_user
        and a.account_type = 'liability'
        and a.currency = 'BDT'
        and a.is_active = true
   );
end
$function$;

-- No GRANT/REVOKE statements are included. Preserve the existing authenticated
-- EXECUTE contract. Review actual grants after application in a disposable test DB.

-- Suggested isolated tests (not run against production):
-- 1. Customer caller: must raise Active seller account required.
-- 2. Inactive seller caller: must raise Active seller account required.
-- 3. Seller with one BDT liability account: returns exact credits - debits.
-- 4. Seller with no BDT liability account: returns one BDT row with zero.
-- 5. Add a seller-linked asset/income account: result must not change.
-- 6. Add a non-BDT liability account: result must not change.
-- 7. Verify returned column names/types remain currency bpchar(3), bigint.
-- 8. Verify authenticated EXECUTE remains; anon/PUBLIC EXECUTE remains absent.
