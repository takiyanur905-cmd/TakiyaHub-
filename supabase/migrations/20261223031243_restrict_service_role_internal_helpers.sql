begin;
revoke execute on function public.capture_order_status_change() from service_role;
revoke execute on function public.capture_seller_payout_event() from service_role;
revoke execute on function public.handle_new_user() from service_role;
revoke execute on function public.ledger_transaction_is_balanced(uuid) from service_role;
revoke execute on function public.process_account_lifecycle_request() from service_role;
commit;