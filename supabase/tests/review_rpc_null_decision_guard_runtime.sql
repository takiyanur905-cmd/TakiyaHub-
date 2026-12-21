\set ON_ERROR_STOP on
-- Regression test for the draft null-decision guards.
-- Run only on a disposable full-schema PostgreSQL database after applying
-- supabase/ops/drafts/review_rpc_null_decision_guards_2026-12-21.sql.
-- Fixture admin UUID is seeded by the existing full-schema CI bootstrap.

begin;
set role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','22000000-0000-0000-0000-000000000001',true);

do $test$
begin
  begin
    perform public.review_product_listing(
      'ffffffff-ffff-ffff-ffff-fffffffffff1'::uuid,
      null,
      null
    );
    raise exception 'NULL listing decision was accepted';
  exception when others then
    if sqlerrm='NULL listing decision was accepted' then
      raise;
    end if;
    if sqlerrm <> 'A listing approval decision is required' then
      raise exception 'Unexpected listing NULL-decision response: %',sqlerrm;
    end if;
  end;

  begin
    perform public.review_seller_application(
      'ffffffff-ffff-ffff-ffff-fffffffffff2'::uuid,
      null,
      null
    );
    raise exception 'NULL seller-application decision was accepted';
  exception when others then
    if sqlerrm='NULL seller-application decision was accepted' then
      raise;
    end if;
    if sqlerrm <> 'A seller application approval decision is required' then
      raise exception 'Unexpected seller-application NULL-decision response: %',sqlerrm;
    end if;
  end;
end
$test$;

reset role;
rollback;
select 'NULL moderation-decision regression checks passed' as result;
