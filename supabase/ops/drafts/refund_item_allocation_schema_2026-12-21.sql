-- ITEM-LEVEL REFUND ALLOCATION — REVIEW DRAFT ONLY.
-- Apply only after the combined delivery/refund draft creates refund_requests.
-- DO NOT APPLY TO LIVE. This schema alone does not enable refund requests,
-- Admin approval/completion, provider execution, or money movement.
--
-- Contract:
-- * Every refund request records exactly one positive allocation to one immutable
--   order_items. Seller ownership is copied from order_items, never caller input.
-- * The request RPC must lock payment -> order -> ALL order_items in UUID order
--   before validating/inserting allocations.
-- * For each item, cumulative requested + approved + completed allocations
--   may not exceed line_total_minor. Rejected allocations do not reserve value.
-- * Only eligible item lines may be allocated in a standard request. Delivered,
--   accessed, completed-service, and unknown lines are not refundable by this
--   standard path. Exception review must be explicit and Admin-reasoned.
-- * Sum of allocations must equal refund_requests.amount_minor exactly.
-- * At the current 0% commission contract, item Seller NET equals item gross;
--   completion must reverse Seller NET by summing item allocations per seller.
--   Existing whole-payment proportional allocation is not valid for mixed carts.
--
-- This draft is intentionally schema-only. The existing refund completion RPC
-- remains hard-disabled. Do not enable the UI until the request/review/
-- completion RPCs and concurrency tests consume this table.

begin;

create table if not exists public.refund_request_items (
  id uuid primary key default gen_random_uuid(),
  refund_request_id uuid not null
    references public.refund_requests(id) on delete restrict,
  order_item_id uuid not null
    references public.order_items(id) on delete restrict,
  seller_id uuid not null
    references public.profiles(id) on delete restrict,
  delivery_type_snapshot text not null
    constraint refund_request_items_delivery_type_check
    check (delivery_type_snapshot in ('digital_file','service')),
  eligibility_class text not null
    constraint refund_request_items_eligibility_class_check
    check (eligibility_class in ('standard','exception_review')),
  amount_minor bigint not null check (amount_minor > 0),
  created_at timestamptz not null default now(),
  unique (refund_request_id, order_item_id)
);

-- Upgrade-safe for a disposable schema where an earlier version of this
-- review draft may already have been applied. Never infer missing historical
-- eligibility from a parent request: ambiguous rows fail closed.
alter table public.refund_request_items
  add column if not exists delivery_type_snapshot text;
alter table public.refund_request_items
  add column if not exists eligibility_class text;

do $$
begin
  if exists(select 1 from public.refund_request_items
    where delivery_type_snapshot not in ('digital_file','service')
       or eligibility_class not in ('standard','exception_review')
       or delivery_type_snapshot is null or eligibility_class is null) then
    raise exception 'Existing refund allocations lack trustworthy delivery/eligibility snapshots';
  end if;
  if not exists(select 1 from pg_constraint
    where conname='refund_request_items_delivery_type_check'
      and conrelid='public.refund_request_items'::regclass) then
    alter table public.refund_request_items
      add constraint refund_request_items_delivery_type_check
      check (delivery_type_snapshot in ('digital_file','service'));
  end if;
  if not exists(select 1 from pg_constraint
    where conname='refund_request_items_eligibility_class_check'
      and conrelid='public.refund_request_items'::regclass) then
    alter table public.refund_request_items
      add constraint refund_request_items_eligibility_class_check
      check (eligibility_class in ('standard','exception_review'));
  end if;
end $$;
alter table public.refund_request_items
  alter column delivery_type_snapshot set not null,
  alter column eligibility_class set not null;

create unique index if not exists refund_request_items_one_item_per_request_idx
  on public.refund_request_items(refund_request_id);

create index if not exists refund_request_items_item_idx
  on public.refund_request_items(order_item_id, refund_request_id);
create index if not exists refund_request_items_seller_idx
  on public.refund_request_items(seller_id, refund_request_id);

alter table public.refund_request_items enable row level security;

drop policy if exists refund_request_items_customer_admin_read
  on public.refund_request_items;
create policy refund_request_items_customer_admin_read
  on public.refund_request_items
  for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.refund_requests rr
      where rr.id=refund_request_items.refund_request_id
        and rr.customer_id=(select auth.uid())
    )
  );

revoke all on public.refund_request_items from public, anon, authenticated;
grant select on public.refund_request_items to authenticated;

-- The table is append-only to browser callers. Only the trusted request RPC
-- should insert rows; no browser INSERT/UPDATE/DELETE grant is provided.
-- A database trigger also prevents later mutation, including privileged
-- application mistakes. Controlled archival/deletion requires a separate,
-- audited maintenance procedure and is not part of the refund lifecycle.
create or replace function public.guard_refund_request_item_immutable()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'Refund item allocations are immutable';
end;
$$;

revoke all on function public.guard_refund_request_item_immutable()
  from public, anon, authenticated;
drop trigger if exists refund_request_items_immutable
  on public.refund_request_items;
create trigger refund_request_items_immutable
before update or delete on public.refund_request_items
for each row execute function public.guard_refund_request_item_immutable();

commit;

-- Required request-RPC validation before inserting allocations:
-- 1. Reject null/non-array/empty JSON; reject duplicate or unknown item IDs.
-- 2. Lock payment, order, and all order_items in stable UUID order.
-- 3. Resolve seller_id and line_total_minor from locked order_items.
-- 4. Reject item lines whose delivery snapshot is unknown or not eligible for
--    standard refund; classify exception lines for explicit Admin review only.
-- 5. For each item, reserve only its remaining line value:
--      line_total_minor - SUM(allocation.amount_minor)
--    across requests with status in ('requested','approved','completed').
-- 6. Require each submitted amount <= that remaining value.
-- 7. Require SUM(submitted item amounts) = p_amount_minor exactly.
-- 8. Insert refund_requests and refund_request_items in the same transaction.
--
-- Required completion-RPC replacement before any enablement:
-- * Keep the existing payment -> order -> items -> refund lock order.
-- * Aggregate this request's item allocations by seller_id.
-- * Verify seller_id still equals the immutable order_items.seller_id.
-- * Post Seller NET debit equal to each seller's allocated amount (0% policy).
-- * Verify total seller debits equal request amount and balanced journal.
-- * Update payment/order cumulative refund states only after reconciliation.
-- * Preserve maker-checker: completer differs from approver.
