\set ON_ERROR_STOP on
-- Full 14-RPC authorization matrix. Disposable PostgreSQL only.
-- Uses synthetic Auth identities and real owner-scoped order/payout rows.
-- Every insert/update is rolled back at the end.

begin;

insert into auth.users(id,raw_user_meta_data) values
 ('91000000-0000-0000-0000-000000000011','{"display_name":"RPC matrix customer A"}'),
 ('92000000-0000-0000-0000-000000000011','{"display_name":"RPC matrix customer B"}'),
 ('93000000-0000-0000-0000-000000000011','{"display_name":"RPC matrix Admin"}'),
 ('94000000-0000-0000-0000-000000000011','{"display_name":"RPC matrix Seller"}')
on conflict(id) do nothing;

update public.profiles set role='customer',is_active=true
 where id in ('91000000-0000-0000-0000-000000000011',
              '92000000-0000-0000-0000-000000000011');
update public.profiles set role='admin',is_active=true
 where id='93000000-0000-0000-0000-000000000011';
update public.profiles set role='seller',is_active=true
 where id='94000000-0000-0000-0000-000000000011';

insert into public.orders(id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor)
values ('81000000-0000-0000-0000-000000000011',
        '91000000-0000-0000-0000-000000000011','pending_payment','BDT',100,0,100);

insert into public.seller_payout_requests(id,seller_id,amount_minor,currency,status)
values ('82000000-0000-0000-0000-000000000011',
        '94000000-0000-0000-0000-000000000011',100,'BDT','requested');

set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);

do $rpc_authorization_matrix$
declare
  customer_a constant uuid := '91000000-0000-0000-0000-000000000011';
  customer_b constant uuid := '92000000-0000-0000-0000-000000000011';
  admin_id constant uuid := '93000000-0000-0000-0000-000000000011';
  seller_id constant uuid := '94000000-0000-0000-0000-000000000011';
  missing_id constant uuid := '99999999-9999-9999-9999-999999999999';
  application_id uuid;
  rpc_name text;
  rejected boolean;
begin
  -- Customer A is not an Admin: every Admin-only RPC must stop at its role gate.
  perform set_config('request.jwt.claim.sub',customer_a::text,true);
  foreach rpc_name in array array[
    'admin_advance_order',
    'admin_review_seller_payout',
    'review_product_listing',
    'review_seller_application'
  ] loop
    rejected := false;
    begin
      case rpc_name
        when 'admin_advance_order' then
          perform public.admin_advance_order(missing_id,'processing',null);
        when 'admin_review_seller_payout' then
          perform public.admin_review_seller_payout(missing_id,'reject','test rejection',null);
        when 'review_product_listing' then
          perform public.review_product_listing(missing_id,true,null);
        when 'review_seller_application' then
          perform public.review_seller_application(missing_id,true,null);
      end case;
    exception when others then
      if sqlerrm='Admin permission required' then rejected:=true; else raise; end if;
    end;
    if not rejected then raise exception 'Customer passed Admin gate: %',rpc_name; end if;
  end loop;

  if public.is_admin() then raise exception 'Customer incorrectly identified as Admin'; end if;
  rejected := false;
  begin
    perform public.admin_review_account_lifecycle_request(
      missing_id,'reject','Customer must be denied'
    );
    raise exception 'Customer invoked Admin account lifecycle review';
  exception when others then
    if sqlerrm='Customer invoked Admin account lifecycle review' then raise; end if;
    if sqlerrm not like '%Admin permission required%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'Customer passed account lifecycle Admin gate'; end if;
  -- Storage helper is deliberately backend-only after the fail-closed migration.
  if has_function_privilege('authenticated','public.can_read_digital_product_file(text)','EXECUTE') then
    raise exception 'Authenticated role retained direct Storage helper execution';
  end if;
  if public.cancel_seller_payout_request('82000000-0000-0000-0000-000000000011') then
    raise exception 'Customer cancelled Seller payout request';
  end if;

  -- Entitlement lookup is also backend-only; browser access is tested through the Storage policy path.
  if has_function_privilege('authenticated','public.get_entitled_product_file(uuid)','EXECUTE') then
    raise exception 'Authenticated role retained direct entitlement RPC execution';
  end if;

  begin
    perform public.create_order('[{"product_id":"99999999-9999-9999-9999-999999999999","quantity":1}]'::jsonb);
    raise exception 'Customer ordered unavailable product';
  exception when others then
    if sqlerrm='Customer ordered unavailable product' then raise; end if;
    if sqlerrm not like '%unavailable%' then raise; end if;
  end;

  begin
    perform * from public.get_seller_order_items();
    raise exception 'Customer read seller order items';
  exception when others then
    if sqlerrm='Customer read seller order items' then raise; end if;
    if sqlerrm not like '%Active seller account required%' then raise; end if;
  end;
  begin
    perform * from public.get_seller_payable_summary();
    raise exception 'Customer read seller payable summary';
  exception when others then
    if sqlerrm='Customer read seller payable summary' then raise; end if;
    if sqlerrm not like '%Active seller account required%' then raise; end if;
  end;
  begin
    perform public.request_seller_payout(1,null);
    raise exception 'Customer requested seller payout';
  exception when others then
    if sqlerrm='Customer requested seller payout' then raise; end if;
    if sqlerrm not like '%Active seller account required%' then raise; end if;
  end;

  application_id := public.apply_as_seller(
    'DB Test Person','DB Test Shop',
    'A sufficiently long seller application description',
    '01700000000','trade_license','DBTEST-IDENTIFIER-001'
  );
  if application_id is null then raise exception 'Seller application did not return an id'; end if;

  -- Customer B cannot cancel Customer A's order or read Customer A's application.
  perform set_config('request.jwt.claim.sub',customer_b::text,true);
  if public.cancel_unpaid_order('81000000-0000-0000-0000-000000000011') then
    raise exception 'Customer B cancelled Customer A order';
  end if;
  if public.cancel_seller_payout_request('82000000-0000-0000-0000-000000000011') then
    raise exception 'Customer B cancelled Seller payout request';
  end if;
  if exists(select 1 from public.seller_applications where id=application_id) then
    raise exception 'Customer B read Customer A seller application';
  end if;

  -- Each owner can cancel only their own pending row.
  perform set_config('request.jwt.claim.sub',customer_a::text,true);
  if not public.cancel_unpaid_order('81000000-0000-0000-0000-000000000011') then
    raise exception 'Order owner could not cancel own unpaid order';
  end if;

  perform set_config('request.jwt.claim.sub',seller_id::text,true);
  if not public.cancel_seller_payout_request('82000000-0000-0000-0000-000000000011') then
    raise exception 'Payout owner could not cancel own request';
  end if;
  perform * from public.get_seller_order_items();
  perform * from public.get_seller_payable_summary();
  begin
    perform public.request_seller_payout(1,null);
    raise exception 'Seller requested payout without payable';
  exception when others then
    if sqlerrm='Seller requested payout without payable' then raise; end if;
    if sqlerrm not like '%No accrued seller payable%' then raise; end if;
  end;

  -- Admin profile role passes; the protected operation reaches its own row/credential checks.
  perform set_config('request.jwt.claim.sub',admin_id::text,true);
  if not public.is_admin() then raise exception 'Admin profile was not recognized'; end if;

  begin
    perform public.admin_advance_order(missing_id,'processing',null);
    raise exception 'Admin found missing order';
  exception when others then
    if sqlerrm='Admin found missing order' then raise; end if;
    if sqlerrm not like '%Order not found%' then raise; end if;
  end;
  begin
    perform public.admin_review_seller_payout(missing_id,'reject','test rejection',null);
    raise exception 'Admin found missing payout';
  exception when others then
    if sqlerrm='Admin found missing payout' then raise; end if;
    if sqlerrm not like '%Payout request not found%' then raise; end if;
  end;
  begin
    perform public.review_product_listing(missing_id,true,null);
    raise exception 'Admin found missing listing';
  exception when others then
    if sqlerrm='Admin found missing listing' then raise; end if;
    if sqlerrm not like '%Pending listing not found%' then raise; end if;
  end;
  begin
    perform public.review_seller_application(
      application_id,true,'Approved in rollback-only authorization test'
    );
    raise exception 'Admin review unexpectedly approved without credential file';
  exception when others then
    if sqlerrm='Admin review unexpectedly approved without credential file' then raise; end if;
    if sqlerrm not like '%Required business credential file is missing%' then raise; end if;
  end;
end
$rpc_authorization_matrix$;

rollback;

select 'All 14 SECURITY DEFINER RPC authorization matrix checks passed' as result;
