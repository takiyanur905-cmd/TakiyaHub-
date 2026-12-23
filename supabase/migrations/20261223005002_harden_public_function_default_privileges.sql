-- Future postgres-owned public functions must start with owner-only EXECUTE.
-- Application RPCs must explicitly grant only their intended roles.
begin;
alter default privileges for role postgres
  revoke execute on functions from public;
alter default privileges for role postgres in schema public
  revoke execute on functions from anon, authenticated, service_role;
commit;