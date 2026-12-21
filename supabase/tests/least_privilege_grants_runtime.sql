\set ON_ERROR_STOP on
-- Least-privilege browser grant/default-privilege regression checks.
-- Run only in the disposable full-schema PostgreSQL CI database, after
-- order_write_privilege_hardening.sql. Probe objects are rolled back.

begin;

do $defaults$
begin
  create table public.__least_privilege_probe_table(id bigint);
  create sequence public.__least_privilege_probe_sequence;
  execute $fn$create function public.__least_privilege_probe_function()
    returns integer language sql as 'select 1'$fn$;

  if has_table_privilege('anon','public.__least_privilege_probe_table','SELECT')
     or has_table_privilege('anon','public.__least_privilege_probe_table','INSERT')
     or has_table_privilege('authenticated','public.__least_privilege_probe_table','SELECT')
     or has_table_privilege('authenticated','public.__least_privilege_probe_table','INSERT') then
    raise exception 'New public table inherited browser grants';
  end if;
  if has_sequence_privilege('anon','public.__least_privilege_probe_sequence','USAGE')
     or has_sequence_privilege('anon','public.__least_privilege_probe_sequence','SELECT')
     or has_sequence_privilege('anon','public.__least_privilege_probe_sequence','UPDATE')
     or has_sequence_privilege('authenticated','public.__least_privilege_probe_sequence','USAGE')
     or has_sequence_privilege('authenticated','public.__least_privilege_probe_sequence','SELECT')
     or has_sequence_privilege('authenticated','public.__least_privilege_probe_sequence','UPDATE') then
    raise exception 'New public sequence inherited browser grants';
  end if;
  if has_function_privilege('anon','public.__least_privilege_probe_function()','EXECUTE')
     or has_function_privilege('authenticated','public.__least_privilege_probe_function()','EXECUTE') then
    raise exception 'New public function inherited browser/PUBLIC EXECUTE';
  end if;
end
$defaults$;

rollback;

select 'Least-privilege grants and default-privilege checks passed' as result;
