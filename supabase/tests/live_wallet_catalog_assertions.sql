-- TakiyaHub live game-wallet catalog assertions.
-- Read-only catalog checks for the currently deployed TakiyaHub schema.
-- Safe to run on production: this block performs no INSERT/UPDATE/DELETE/DDL.
-- It does NOT simulate JWTs, transfer money, or prove runtime RLS behavior.

do $$
declare
  v_table text;
  v_fn text;
  v_signature text;
begin
  foreach v_table in array array[
    'profiles','game_scores','demo_wallets','demo_coin_transactions',
    'wallet_balances','wallet_transactions','takiya_referrals',
    'takiya_referral_codes','game_result_events'
  ] loop
    if not exists (
      select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='public' and c.relname=v_table
        and c.relkind='r' and c.relrowsecurity
    ) then
      raise exception 'Expected RLS-enabled live table missing: public.%',v_table;
    end if;
  end loop;

  if has_table_privilege('anon','public.profiles','SELECT')
     or has_table_privilege('anon','public.wallet_balances','SELECT')
     or has_table_privilege('authenticated','public.wallet_balances','INSERT')
     or has_table_privilege('authenticated','public.wallet_balances','UPDATE')
     or has_table_privilege('authenticated','public.wallet_balances','DELETE')
     or has_table_privilege('authenticated','public.wallet_transactions','INSERT')
     or has_table_privilege('authenticated','public.wallet_transactions','UPDATE')
     or has_table_privilege('authenticated','public.wallet_transactions','DELETE') then
    raise exception 'Unexpected direct browser table privilege on private/wallet data';
  end if;

  if not exists (
    select 1 from pg_policies where schemaname='public'
      and tablename='wallet_balances' and policyname='wallet_balances_select_own'
      and cmd='SELECT' and roles @> array['authenticated']::name[]
  ) then
    raise exception 'Own-wallet SELECT policy missing';
  end if;

  if not exists (
    select 1 from pg_policies where schemaname='public'
      and tablename='wallet_transactions'
      and policyname='wallet_transactions_select_participant'
      and cmd='SELECT' and roles @> array['authenticated']::name[]
  ) then
    raise exception 'Wallet participant-only history policy missing';
  end if;

  foreach v_signature in array array[
    'public.apply_takiyahub_referral_code(text)',
    'public.convert_takiyahub_rewards(bigint,uuid)',
    'public.ensure_takiyahub_referral_code()',
    'public.ensure_takiyahub_wallet()',
    'public.transfer_takiyahub_cash_demo(uuid,numeric,uuid)'
  ] loop
    if not has_function_privilege('authenticated',v_signature,'EXECUTE')
       or has_function_privilege('anon',v_signature,'EXECUTE') then
      raise exception 'Authenticated/anon RPC grant boundary incorrect: %',v_signature;
    end if;
    if not exists (
      select 1 from pg_proc p
      where p.oid=v_signature::regprocedure and p.prosecdef
        and exists (
          select 1 from unnest(coalesce(p.proconfig,array[]::text[])) cfg(setting)
          where cfg.setting='search_path=""' or cfg.setting='search_path='
        )
    ) then
      raise exception 'SECURITY DEFINER or fixed empty search_path missing: %',v_signature;
    end if;
  end loop;

  if has_function_privilege('anon',
       'public.admin_record_takiyahub_game_result(uuid,text,integer,bigint,uuid)','EXECUTE')
     or has_function_privilege('authenticated',
       'public.admin_record_takiyahub_game_result(uuid,text,integer,bigint,uuid)','EXECUTE')
     or not has_function_privilege('service_role',
       'public.admin_record_takiyahub_game_result(uuid,text,integer,bigint,uuid)','EXECUTE') then
    raise exception 'Game-result RPC must remain service-role only';
  end if;
end $$;

select 'TakiyaHub live wallet catalog assertions passed' as result;
