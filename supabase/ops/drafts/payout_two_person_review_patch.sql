-- DRAFT ONLY — do not apply to production or staging yet.
-- Requires review against the exact migration source and two distinct staging
-- finance-admin test accounts before activation.
--
-- Purpose: require one finance admin to approve and a different finance admin
-- to confirm payment. The immutable decision history in payout_reviews is the
-- source of truth for the first reviewer; payouts.reviewed_by remains mutable.

create or replace function public.admin_review_payout(
  p_payout_id uuid,
  p_decision text,
  p_reason text,
  p_proof_uri text default null
)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v public.payouts%rowtype;
  v_approver uuid;
begin
  if auth.uid() is null or not public.is_finance_admin() then
    raise exception 'finance administrator required';
  end if;

  if p_decision not in ('approved','rejected','paid')
     or length(trim(coalesce(p_reason,''))) < 5 then
    raise exception 'invalid payout decision';
  end if;

  select *
    into v
    from public.payouts
   where id = p_payout_id
   for update;

  if not found then
    raise exception 'payout not found';
  end if;

  if v.seller_id = auth.uid() then
    raise exception 'seller cannot review own payout';
  end if;

  if p_decision = 'approved' then
    if v.status not in ('requested','under_review') then
      raise exception 'payout is not awaiting approval';
    end if;

    if exists (
      select 1
        from public.payout_reviews pr
       where pr.payout_id = p_payout_id
         and pr.decision in ('approved','rejected','paid')
    ) then
      raise exception 'payout already has a final review decision';
    end if;

  elsif p_decision = 'rejected' then
    if v.status not in ('requested','under_review') then
      raise exception 'only an unapproved payout can be rejected';
    end if;

    if exists (
      select 1
        from public.payout_reviews pr
       where pr.payout_id = p_payout_id
         and pr.decision in ('approved','rejected','paid')
    ) then
      raise exception 'payout already has a final review decision';
    end if;

  elsif p_decision = 'paid' then
    if v.status not in ('approved','processing')
       or length(trim(coalesce(p_proof_uri,''))) < 8 then
      raise exception 'approved payout and payment proof required';
    end if;

    select pr.reviewer_id
      into v_approver
      from public.payout_reviews pr
     where pr.payout_id = p_payout_id
       and pr.decision = 'approved'
     for share;

    if not found then
      raise exception 'a recorded approval is required before settlement';
    end if;

    if v_approver = auth.uid() then
      raise exception 'settlement must be confirmed by a different finance administrator';
    end if;

    if exists (
      select 1
        from public.payout_reviews pr
       where pr.payout_id = p_payout_id
         and pr.decision = 'paid'
    ) then
      raise exception 'payout already has a paid confirmation';
    end if;
  end if;

  update public.payouts
     set status = p_decision,
         reviewed_by = auth.uid(),
         reviewed_at = now(),
         proof_uri = case
           when p_decision = 'paid' then trim(p_proof_uri)
           else proof_uri
         end,
         paid_at = case
           when p_decision = 'paid' then now()
           else paid_at
         end
   where id = p_payout_id;

  insert into public.payout_reviews(
    payout_id, decision, reviewer_id, reason, proof_uri
  )
  values (
    p_payout_id, p_decision, auth.uid(), trim(p_reason),
    case when p_decision = 'paid' then trim(p_proof_uri) else null end
  );
end;
$function$;

-- Preserve the existing role-gated RPC surface. Verify the exact ACLs and
-- anon/PUBLIC grants separately before applying:
-- REVOKE EXECUTE ON FUNCTION public.admin_review_payout(uuid,text,text,text)
--   FROM PUBLIC, anon;
-- GRANT EXECUTE ON FUNCTION public.admin_review_payout(uuid,text,text,text)
--   TO authenticated;
--
-- Required tests before activation:
-- 1. Seller/customer/anon cannot approve, reject, or mark paid.
-- 2. Finance admin A approves; A attempting paid must fail.
-- 3. Finance admin B marks paid with proof; this succeeds exactly once.
-- 4. Replayed paid request and concurrent duplicate paid requests fail.
-- 5. Rejected payouts cannot later be approved or marked paid.
-- 6. Verify RLS, table grants, audit history, and ledger settlement invariants.
