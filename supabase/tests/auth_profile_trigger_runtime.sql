\set ON_ERROR_STOP on
-- Disposable PostgreSQL CI only. Exercises the real Auth-user trigger from migration 001.
begin;
do $$
declare
  customer_id uuid := 'a1000000-0000-0000-0000-000000000001';
  attacker_id uuid := 'a1000000-0000-0000-0000-000000000002';
  customer_role text;
  customer_name text;
  attacker_role text;
begin
  insert into auth.users(id, raw_user_meta_data)
  values
    (customer_id, '{"display_name":"Auth Runtime Customer"}'::jsonb),
    (attacker_id, '{"display_name":"Role Escalation Attempt","role":"admin","is_admin":true}'::jsonb);

  select role::text, display_name into customer_role, customer_name
  from public.profiles where id = customer_id;
  select role::text into attacker_role
  from public.profiles where id = attacker_id;

  if customer_role <> 'customer' then
    raise exception 'new Auth account must receive customer role, got %', customer_role;
  end if;
  if customer_name <> 'Auth Runtime Customer' then
    raise exception 'signup display_name metadata was not copied to profile';
  end if;
  if attacker_role <> 'customer' then
    raise exception 'untrusted signup metadata escalated role to %', attacker_role;
  end if;
  if (select count(*) from public.profiles where id in (customer_id, attacker_id)) <> 2 then
    raise exception 'Auth signup trigger did not create exactly two profiles';
  end if;
end $$;
rollback;
