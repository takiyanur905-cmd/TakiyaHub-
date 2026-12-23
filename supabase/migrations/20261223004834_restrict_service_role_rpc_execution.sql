-- Restrict trusted backend execution to the explicitly backend-only RPC allowlist.
-- Browser RPCs remain callable by authenticated users as intended; anon/PUBLIC stay denied.
begin;
alter default privileges for role postgres in schema public
  revoke execute on functions from service_role;

revoke execute on function public.admin_advance_order(uuid,public.order_status,text) from service_role;
revoke execute on function public.admin_review_seller_payout(uuid,text,text,text) from service_role;
revoke execute on function public.apply_as_seller(text,text,text,text,text,text) from service_role;
revoke execute on function public.can_read_digital_product_file(text) from service_role;
revoke execute on function public.cancel_seller_payout_request(uuid) from service_role;
revoke execute on function public.cancel_unpaid_order(uuid) from service_role;
revoke execute on function public.create_order(jsonb) from service_role;
revoke execute on function public.get_entitled_product_file(uuid) from service_role;
revoke execute on function public.get_seller_order_items() from service_role;
revoke execute on function public.get_seller_payable_summary() from service_role;
revoke execute on function public.is_admin() from service_role;
revoke execute on function public.request_seller_payout(bigint,text) from service_role;
revoke execute on function public.review_product_listing(uuid,boolean,text) from service_role;
revoke execute on function public.review_seller_application(uuid,boolean,text) from service_role;
commit;
