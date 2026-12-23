\echo 'INDEXED PLAN: order_items seller lookup'
create schema if not exists perf_bench;
drop table if exists perf_bench.order_items;
drop table if exists perf_bench.ledger_entries;
drop table if exists perf_bench.refund_request_items;
create table perf_bench.order_items (
  id bigint primary key,
  seller_id uuid not null,
  order_id bigint not null,
  product_id uuid not null
);
create table perf_bench.ledger_entries (
  id bigint primary key,
  account_id uuid not null,
  debit_minor bigint not null,
  credit_minor bigint not null
);
create table perf_bench.refund_request_items (
  id bigint primary key,
  seller_id uuid not null,
  refund_request_id uuid not null,
  order_item_id uuid not null
);
insert into perf_bench.order_items
select g, md5('seller:' || (g % 250)::text)::uuid, g / 5,
       md5('product:' || (g % 10000)::text)::uuid
from generate_series(1,250000) g;
insert into perf_bench.ledger_entries
select g, md5('account:' || (g % 1000)::text)::uuid,
       (g % 700)::bigint, (g % 900)::bigint
from generate_series(1,250000) g;
insert into perf_bench.refund_request_items
select g, md5('seller:' || (g % 250)::text)::uuid,
       md5('refund:' || (g % 50000)::text)::uuid,
       md5('item:' || (g % 200000)::text)::uuid
from generate_series(1,250000) g;
create index perf_order_items_seller_order_idx
  on perf_bench.order_items(seller_id, order_id);
create index perf_ledger_entries_account_idx
  on perf_bench.ledger_entries(account_id);
create index perf_refund_items_seller_request_idx
  on perf_bench.refund_request_items(seller_id, refund_request_id);
analyze perf_bench.order_items;
analyze perf_bench.ledger_entries;
analyze perf_bench.refund_request_items;
\echo 'INDEXED PLAN: order_items'
explain (analyze, buffers, summary, format text)
select id, order_id from perf_bench.order_items
where seller_id=md5('seller:17')::uuid order by order_id limit 100;
\echo 'INDEXED PLAN: ledger_entries'
explain (analyze, buffers, summary, format text)
select sum(credit_minor-debit_minor) from perf_bench.ledger_entries
where account_id=md5('account:17')::uuid;
\echo 'INDEXED PLAN: refund_request_items'
explain (analyze, buffers, summary, format text)
select id from perf_bench.refund_request_items
where seller_id=md5('seller:17')::uuid
  and refund_request_id=md5('refund:170')::uuid;
drop index perf_bench.perf_order_items_seller_order_idx;
drop index perf_bench.perf_ledger_entries_account_idx;
drop index perf_bench.perf_refund_items_seller_request_idx;
analyze perf_bench.order_items;
analyze perf_bench.ledger_entries;
analyze perf_bench.refund_request_items;
\echo 'NO_INDEX PLAN: order_items'
explain (analyze, buffers, summary, format text)
select id, order_id from perf_bench.order_items
where seller_id=md5('seller:17')::uuid order by order_id limit 100;
\echo 'NO_INDEX PLAN: ledger_entries'
explain (analyze, buffers, summary, format text)
select sum(credit_minor-debit_minor) from perf_bench.ledger_entries
where account_id=md5('account:17')::uuid;
\echo 'NO_INDEX PLAN: refund_request_items'
explain (analyze, buffers, summary, format text)
select id from perf_bench.refund_request_items
where seller_id=md5('seller:17')::uuid
  and refund_request_id=md5('refund:170')::uuid;
\echo 'BENCHMARK COMPLETE'
