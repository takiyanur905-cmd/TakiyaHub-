\\set ON_ERROR_STOP on
-- Behavioral regression for the draft Seller Payable Summary on the full
-- disposable Marketplace schema, after full_schema_payment_earning_runtime.sql.
-- Seller A has a real BDT liability balance of 5,001 after a 5,000 payout.

insert into public.ledger_accounts(code,name,account_type,currency,is_active,seller_id)
values
 ('test-seller-a-asset-bdt','Test seller asset BDT','asset','BDT',true,'11000000-0000-0000-0000-000000000001'),
 ('test-seller-a-income-bdt','Test seller income BDT','income','BDT',true,'11000000-0000-0000-0000-000000000001'),
 ('test-seller-a-expense-bdt','Test seller expense BDT','expense','BDT',true,'11000000-0000-0000-0000-000000000001'),
 ('test-seller-a-liability-usd','Test seller liability USD','liability','USD',true,'11000000-0000-0000-0000-000000000001'),
 ('test-seller-a-liability-inactive','Test seller inactive liability BDT','liability','BDT',false,'11000000-0000-0000-0000-000000000001');

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',false);

do $seller_payable_scope$
declare
  v_rows integer;
  v_currency char(3);
  v_balance bigint;
begin
  select count(*) into v_rows from public.get_seller_payable_summary();
  select currency,accrued_payable_minor into v_currency,v_balance
    from public.get_seller_payable_summary();

  if v_rows <> 1 then
    raise exception 'TEST FAILED: expected one BDT Seller Payable row, got %',v_rows;
  end if;
  if v_currency <> 'BDT' then
    raise exception 'TEST FAILED: expected BDT Seller Payable, got %',v_currency;
  end if;
  if v_balance <> 5001 then
    raise exception 'TEST FAILED: non-liability, non-BDT, or inactive accounts polluted Seller Payable; expected 5001, got %',v_balance;
  end if;
end
$seller_payable_scope$;

reset role;
\\echo 'Seller Payable Summary behavioral account-scope test passed.'
