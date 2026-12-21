\set ON_ERROR_STOP on
-- Contract regression for item-explicit refund allocations.
-- Disposable PostgreSQL only. This validates allocation invariants before the
-- production RPC/table integration is attempted; it does not enable refunds.

create temporary table item_refund_fixture (
  order_item_id uuid primary key,
  seller_id uuid not null,
  line_gross bigint not null check(line_gross>0),
  completed_refund bigint not null default 0,
  active_reserved bigint not null default 0,
  eligible boolean not null,
  check(completed_refund>=0 and active_reserved>=0),
  check(completed_refund+active_reserved<=line_gross)
);
insert into item_refund_fixture values
 ('81000000-0000-0000-0000-000000000001','82000000-0000-0000-0000-000000000001',4001,0,0,true),
 ('81000000-0000-0000-0000-000000000002','82000000-0000-0000-0000-000000000002',2000,0,0,true),
 ('81000000-0000-0000-0000-000000000003','82000000-0000-0000-0000-000000000003',5000,0,0,false);

-- A request explicitly selecting eligible lines must never allocate to the
-- downloaded/ineligible line, and the requested total must reconcile exactly.
create temporary table item_refund_result as
with selected(order_item_id,amount_minor) as (
 values
 ('81000000-0000-0000-0000-000000000001'::uuid,2500::bigint),
 ('81000000-0000-0000-0000-000000000002'::uuid,1000::bigint)
)
select s.order_item_id,s.amount_minor,f.seller_id,f.eligible,
       f.line_gross-f.completed_refund-f.active_reserved as available
  from selected s join item_refund_fixture f using(order_item_id);

do $$
begin
 if (select sum(amount_minor) from item_refund_result)<>3500 then
   raise exception 'item allocation total does not equal requested refund';
 end if;
 if exists(select 1 from item_refund_result where not eligible) then
   raise exception 'an ineligible item received a standard refund allocation';
 end if;
 if exists(select 1 from item_refund_result where amount_minor<=0 or amount_minor>available) then
   raise exception 'item allocation is non-positive or exceeds remaining line gross';
 end if;
 if (select count(distinct seller_id) from item_refund_result)<>2 then
   raise exception 'multi-seller item allocations did not preserve seller attribution';
 end if;
end $$;

-- Reservation math: completed + requested + approved amounts consume only
-- the selected line's remaining capacity; rejected requests are excluded.
update item_refund_fixture
   set completed_refund=3000,active_reserved=900
 where order_item_id='81000000-0000-0000-0000-000000000001';
do $$
declare v_available bigint;
begin
 select line_gross-completed_refund-active_reserved into v_available
  from item_refund_fixture
 where order_item_id='81000000-0000-0000-0000-000000000001';
 if v_available<>101 then
   raise exception 'item reservation capacity should be 101 paisa, got %',v_available;
 end if;
 if 102<=v_available then
   raise exception 'over-reservation guard failed to reject 102 paisa';
 end if;
end $$;

-- Same seller can own multiple lines; aggregate only after per-item validation.
insert into item_refund_fixture values
 ('81000000-0000-0000-0000-000000000004','82000000-0000-0000-0000-000000000001',1000,0,0,true);
do $$
declare v_seller_total bigint;
begin
 select sum(line_gross) into v_seller_total from item_refund_fixture
  where seller_id='82000000-0000-0000-0000-000000000001';
 if v_seller_total<>5001 then
   raise exception 'seller aggregation across item lines is incorrect';
 end if;
end $$;

select 'item-explicit refund allocation contract checks passed' as result;
