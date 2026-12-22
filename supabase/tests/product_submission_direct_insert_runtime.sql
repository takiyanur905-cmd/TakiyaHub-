\set ON_ERROR_STOP on
-- Product submission direct-DML regression tests.
-- Runs after full_schema_payment_earning_runtime.sql and
-- main_schema_core_rls_rpc_runtime.sql on disposable PostgreSQL only.

do $acl$
begin
  if has_table_privilege('authenticated','public.products','INSERT') then
    raise exception 'authenticated unexpectedly has broad table-level INSERT on products';
  end if;
  if not has_column_privilege('authenticated','public.products','seller_id','INSERT')
     or not has_column_privilege('authenticated','public.products','title','INSERT')
     or not has_column_privilege('authenticated','public.products','slug','INSERT')
     or not has_column_privilege('authenticated','public.products','summary','INSERT')
     or not has_column_privilege('authenticated','public.products','description','INSERT')
     or not has_column_privilege('authenticated','public.products','category','INSERT')
     or not has_column_privilege('authenticated','public.products','price_minor','INSERT')
     or not has_column_privilege('authenticated','public.products','delivery_type','INSERT')
     or not has_column_privilege('authenticated','public.products','status','INSERT') then
    raise exception 'authenticated lacks a required product-submission column privilege';
  end if;
  if has_column_privilege('authenticated','public.products','id','INSERT')
     or has_column_privilege('authenticated','public.products','currency','INSERT')
     or has_column_privilege('authenticated','public.products','rejection_note','INSERT')
     or has_column_privilege('authenticated','public.products','published_at','INSERT')
     or has_column_privilege('authenticated','public.products','created_at','INSERT')
     or has_column_privilege('authenticated','public.products','updated_at','INSERT') then
    raise exception 'authenticated has an unexpected server-managed product INSERT column privilege';
  end if;
  if has_table_privilege('authenticated','public.products','UPDATE') then
    raise exception 'authenticated unexpectedly has table-level UPDATE on products';
  end if;
end
$acl$;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',false);
insert into public.products(
  seller_id,title,slug,summary,description,category,price_minor,delivery_type,status
) values (
  '11000000-0000-0000-0000-000000000001',
  'CI Seller Service','ci-seller-service-security-check',
  'Valid service summary for CI','Disposable CI service listing description.',
  'services',500,'service','pending_review'
);
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','21000000-0000-0000-0000-000000000001',false);
do $customer$
begin
  begin
    insert into public.products(
      seller_id,title,slug,summary,description,category,price_minor,delivery_type,status
    ) values (
      '21000000-0000-0000-0000-000000000001',
      'Customer Product Attempt','ci-customer-product-attempt',
      'Customer cannot submit seller product','Negative RLS test fixture.',
      'services',500,'service','pending_review'
    );
    raise exception 'customer inserted a seller product';
  exception when insufficient_privilege then null;
  end;
end
$customer$;
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000003',false);
do $inactive$
begin
  begin
    insert into public.products(
      seller_id,title,slug,summary,description,category,price_minor,delivery_type,status
    ) values (
      '11000000-0000-0000-0000-000000000003',
      'Inactive Seller Attempt','ci-inactive-seller-attempt',
      'Inactive seller cannot submit','Negative RLS test fixture.',
      'services',500,'service','pending_review'
    );
    raise exception 'inactive seller inserted a product';
  exception when insufficient_privilege then null;
  end;
end
$inactive$;
reset role;

set role authenticated;
select set_config('request.jwt.claim.role','authenticated',false);
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',false);
do $seller$
begin
  begin
    insert into public.products(
      seller_id,title,slug,summary,description,category,price_minor,delivery_type,status
    ) values (
      '11000000-0000-0000-0000-000000000002',
      'Cross Owner Attempt','ci-cross-owner-product-attempt',
      'Seller cannot submit for another seller','Negative RLS test fixture.',
      'services',500,'service','pending_review'
    );
    raise exception 'seller inserted a product for another seller';
  exception when insufficient_privilege then null;
  end;

  begin
    insert into public.products(
      seller_id,title,slug,summary,description,category,price_minor,delivery_type,status
    ) values (
      '11000000-0000-0000-0000-000000000001',
      'Published At Insert Attempt','ci-published-at-insert-attempt',
      'Seller cannot publish at submission','Negative RLS test fixture.',
      'services',500,'service','published'
    );
    raise exception 'seller published a product directly at submission';
  exception when insufficient_privilege then null;
  end;

  begin
    insert into public.products(
      seller_id,title,slug,summary,description,category,price_minor,delivery_type,status,published_at
    ) values (
      '11000000-0000-0000-0000-000000000001',
      'Server Timestamp Insert Attempt','ci-server-timestamp-insert-attempt',
      'Seller cannot set server-managed timestamp','Negative column privilege test.',
      'services',500,'service','pending_review',now()
    );
    raise exception 'seller set server-managed published_at during submission';
  exception when insufficient_privilege then null;
  end;
end
$seller$;
reset role;

select 'Product direct INSERT ACL and seller RLS runtime checks passed' as result;
