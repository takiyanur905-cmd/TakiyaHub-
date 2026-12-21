\set ON_ERROR_STOP on
-- Catalog-level regression test for disposable full-schema PostgreSQL CI.
do $$
declare v_definition text;
begin
  select lower(pg_get_functiondef(
    'public.get_seller_payable_summary()'::regprocedure
  )) into v_definition;

  if position('a.account_type = ''liability''' in v_definition) = 0 then
    raise exception 'TEST FAILED: Seller Payable Summary must filter liability accounts';
  end if;
  if position('a.currency = ''bdt''' in v_definition) = 0 then
    raise exception 'TEST FAILED: Seller Payable Summary must filter BDT accounts';
  end if;
  if position('a.seller_id = v_user' in v_definition) = 0 then
    raise exception 'TEST FAILED: Seller Payable Summary must remain seller-scoped';
  end if;
  if position('a.is_active = true' in v_definition) = 0 then
    raise exception 'TEST FAILED: Seller Payable Summary must exclude inactive accounts';
  end if;
end
$$;

\echo 'Seller Payable Summary liability/currency scope assertions passed.'
