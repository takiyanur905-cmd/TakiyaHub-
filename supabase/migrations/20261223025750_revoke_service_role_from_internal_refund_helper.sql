-- Internal refund predicate is called by owner-context SECURITY DEFINER RPCs.
-- It is not a trusted backend entry point and must not be directly executable by service_role.
begin;
revoke execute on function public.order_item_has_settled_refund(uuid) from service_role;
commit;
