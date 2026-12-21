-- TakiyaHub Refund System — additive schema draft
-- Target: primary marketplace schema (Supabase project botosranvfrifjfudbtc)
-- DRAFT ONLY: do not apply to production or staging.
-- This file creates the data model only. RPCs, ledger posting, frontend and
-- entitlement integration are separate implementation gates.

begin;

create table public.refund_requests (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete restrict,
  payment_record_id uuid not null references public.payment_records(id) on delete restrict,
  customer_id uuid not null references public.profiles(id) on delete restrict,
  currency char(3) not null default 'BDT' check (currency = 'BDT'),
  amount_minor bigint not null check (amount_minor > 0),
  status text not null default 'requested'
    check (status in ('requested','approved','rejected','processing','completed','failed','cancelled')),
  reason text not null check (length(trim(reason)) between 5 and 1000),
  customer_idempotency_key text not null
    check (length(trim(customer_idempotency_key)) between 8 and 120),
  provider_refund_reference text,
  provider_proof_note text,
  admin_note text,
  failure_reason text,
  reviewed_by uuid references public.profiles(id) on delete restrict,
  reviewed_at timestamptz,
  completed_by uuid references public.profiles(id) on delete restrict,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint refund_requests_review_pair check ((reviewed_by is null) = (reviewed_at is null)),
  constraint refund_requests_completion_pair check ((completed_by is null) = (completed_at is null)),
  constraint refund_requests_provider_reference_len check (
    provider_refund_reference is null or length(trim(provider_refund_reference)) between 4 and 200
  ),
  constraint refund_requests_provider_proof_len check (
    provider_proof_note is null or length(trim(provider_proof_note)) between 5 and 1000
  ),
  constraint refund_requests_admin_note_len check (
    admin_note is null or length(admin_note) <= 1000
  ),
  constraint refund_requests_failure_reason_len check (
    failure_reason is null or length(trim(failure_reason)) between 5 and 1000
  ),
  constraint refund_requests_completed_requires_proof check (
    status <> 'completed' or (
      completed_by is not null and completed_at is not null
      and reviewed_by is not null and reviewed_by <> completed_by
      and provider_refund_reference is not null
      and provider_proof_note is not null
    )
  ),
  constraint refund_requests_rejected_requires_review check (
    status <> 'rejected' or reviewed_by is not null
  ),
  constraint refund_requests_failed_requires_reason check (
    status <> 'failed' or failure_reason is not null
  )
);

create unique index refund_requests_customer_idempotency_uq
  on public.refund_requests(customer_id, customer_idempotency_key);

create index refund_requests_order_status_idx
  on public.refund_requests(order_id, status, created_at);

create index refund_requests_payment_status_idx
  on public.refund_requests(payment_record_id, status);

-- Prevent one external provider refund reference from settling two different
-- refund requests. Case/outer whitespace differences must not bypass uniqueness.
create unique index refund_requests_provider_reference_uq
  on public.refund_requests (lower(trim(provider_refund_reference)))
  where provider_refund_reference is not null;

create table public.refund_request_lines (
  id uuid primary key default gen_random_uuid(),
  refund_request_id uuid not null references public.refund_requests(id) on delete restrict,
  order_item_id uuid not null references public.order_items(id) on delete restrict,
  seller_id uuid not null references public.profiles(id) on delete restrict,
  gross_refund_minor bigint not null check (gross_refund_minor > 0),
  commission_reversal_minor bigint check (commission_reversal_minor is null or commission_reversal_minor >= 0),
  seller_net_refund_minor bigint check (seller_net_refund_minor is null or seller_net_refund_minor >= 0),
  created_at timestamptz not null default now(),
  constraint refund_request_lines_split_balances check (
    ((commission_reversal_minor is null and seller_net_refund_minor is null)
      or (commission_reversal_minor is not null and seller_net_refund_minor is not null
          and gross_refund_minor = commission_reversal_minor + seller_net_refund_minor))
  ),
  constraint refund_request_lines_one_item_per_request unique (refund_request_id, order_item_id)
);

create index refund_request_lines_order_item_idx
  on public.refund_request_lines(order_item_id);

create table public.refund_events (
  id uuid primary key default gen_random_uuid(),
  refund_request_id uuid not null references public.refund_requests(id) on delete restrict,
  actor_id uuid references public.profiles(id) on delete restrict,
  event_type text not null check (
    event_type in ('requested','approved','rejected','processing','completed','failed','cancelled','provider_proof_added')
  ),
  from_status text,
  to_status text,
  note text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  constraint refund_events_note_len check (note is null or length(note) <= 1000),
  constraint refund_events_metadata_object check (jsonb_typeof(metadata) = 'object')
);

create index refund_events_request_created_idx
  on public.refund_events(refund_request_id, created_at, id);

-- Enforce line ownership and order linkage even if an RPC is later changed.
create or replace function public.validate_refund_request_line()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_order_id uuid;
  v_seller_id uuid;
  v_refund_order_id uuid;
begin
  select rr.order_id into v_refund_order_id
    from public.refund_requests rr
   where rr.id = new.refund_request_id;

  select oi.order_id, oi.seller_id
    into v_order_id, v_seller_id
    from public.order_items oi
   where oi.id = new.order_item_id;

  if v_order_id is null or v_order_id <> v_refund_order_id then
    raise exception 'Refund line must reference an item from the same order';
  end if;

  if new.seller_id <> v_seller_id then
    raise exception 'Refund line seller does not match original order item';
  end if;

  return new;
end
$function$;

create trigger refund_request_lines_validate
before insert or update of refund_request_id, order_item_id, seller_id
on public.refund_request_lines
for each row execute function public.validate_refund_request_line();

-- Events are append-only. Request and line state changes will be mediated by
-- SECURITY DEFINER RPCs after the full lifecycle implementation is reviewed.
create or replace function public.prevent_refund_event_mutation()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
begin
  raise exception 'Refund events are append-only';
end
$function$;

create trigger refund_events_no_update
before update or delete on public.refund_events
for each row execute function public.prevent_refund_event_mutation();

alter table public.refund_requests enable row level security;
alter table public.refund_request_lines enable row level security;
alter table public.refund_events enable row level security;

-- Read-only access for the owning customer and authorized admins.
-- No client INSERT/UPDATE/DELETE policies are created.
create policy refund_requests_customer_or_admin_read
on public.refund_requests for select to authenticated
using (customer_id = (select auth.uid()) or public.is_admin());

create policy refund_lines_customer_or_admin_read
on public.refund_request_lines for select to authenticated
using (
  exists (
    select 1 from public.refund_requests rr
     where rr.id = refund_request_id
       and (rr.customer_id = (select auth.uid()) or public.is_admin())
  )
);

create policy refund_events_customer_or_admin_read
on public.refund_events for select to authenticated
using (
  exists (
    select 1 from public.refund_requests rr
     where rr.id = refund_request_id
       and (rr.customer_id = (select auth.uid()) or public.is_admin())
  )
);

revoke all on public.refund_requests from anon, authenticated;
revoke all on public.refund_request_lines from anon, authenticated;
revoke all on public.refund_events from anon, authenticated;

grant select on public.refund_requests to authenticated;
grant select on public.refund_request_lines to authenticated;
grant select on public.refund_events to authenticated;

-- Trigger helper functions are not client API endpoints.
revoke all on function public.validate_refund_request_line() from public, anon, authenticated;
revoke all on function public.prevent_refund_event_mutation() from public, anon, authenticated;

commit;

-- Important follow-up implementation requirements:
-- A. Customer request RPC must lock order/payment, verify ownership and verified
--    payment, and cap cumulative requested/approved/processing/completed amounts.
-- B. Insert refund lines only from original order_items; caller cannot choose seller_id.
-- C. Approval and completion must serialize against other refunds and payout locks.
-- D. Completion RPC calculates cumulative Largest Remainder line/seller allocations,
--    commission reversal from recorded orders.commission_minor, and seller net.
-- E. Balanced journal: debit seller payable + debit marketplace commission income;
--    credit payment clearing for total. Do not introduce refunds_payable.
-- F. Completion requires an external provider refund reference and proof note.
-- G. Payment status changes to refunded/partially_refunded only after the final
--    completed refund total is known. Current digital entitlement must then be
--    upgraded to line-aware refund logic before enabling partial digital refunds.
-- H. Add an admin maker-checker rule if owner requires it; current payout distinct
--    approver/payer rule is not automatically assumed for refunds.
