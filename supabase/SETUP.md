# TakiyaHub — Supabase setup and release notes

## Current repository state
- `index.html` and `admin.html` are static UI prototypes.
- `supabase/migrations/202612200001_initial_marketplace.sql` creates the initial marketplace schema and row-level security policies.
- `supabase/migrations/202612200002_admin_workflows.sql` adds server-side admin RPCs for seller review, product review, and user suspension/status changes.
- `supabase/migrations/202612200003_security_hardening.sql` tightens table permissions: profile role/status, moderation decisions, ledger writes and audit logs cannot be changed directly through the client API.
- `supabase/migrations/202612200004_order_refund_workflows.sql` adds validated unpaid order creation/cancellation and refund request/review workflows. It does not confirm payments or transfer/refund money.
- `supabase/migrations/202612200005_commission_admin_control.sql` adds an audited admin-only function to configure the commission rate; it deliberately does not set a rate.\n- `supabase/migrations/202612200006_refund_cumulative_limit.sql` prevents processed partial refunds from cumulatively exceeding the order total and defaults new requests to the remaining refundable balance.
- These migrations are committed to GitHub but are **not automatically applied** to the Supabase project by GitHub.

## Apply migrations
1. Open the correct TakiyaHub Supabase project.
2. Open **SQL Editor**.
3. Open the first migration file in this repository and copy its full SQL.
4. Paste it into a new SQL query and run it.
5. Only if it succeeds, repeat for the second migration.
6. Only if both succeed, run the third migration: `202612200003_security_hardening.sql`.
7. Only if the third succeeds, run the fourth migration: `202612200004_order_refund_workflows.sql`.
8. Only if the fourth succeeds, run the fifth migration: `202612200005_commission_admin_control.sql`.
9. Confirm the tables and functions exist in the Supabase Table Editor / Database Functions page.

Do not paste any service-role key, database password, or other secret into GitHub or a public page.

## Bootstrap the first administrator
After the first migration succeeds and the intended admin has signed up through Supabase Auth, run this in the Supabase SQL Editor after replacing the email with the exact verified admin email:

```sql
select id, email from auth.users where lower(email) = lower('YOUR_ADMIN_EMAIL');
```

Copy the matching user UUID. Then run (replace the UUID):

```sql
insert into public.profiles (id, display_name, role, account_status)
select id, coalesce(raw_user_meta_data->>'display_name','TakiyaHub Admin'), 'admin', 'active'
from auth.users
where id = '00000000-0000-0000-0000-000000000000'::uuid
on conflict (id) do update
set role = 'admin', account_status = 'active', updated_at = now();
```

Only bootstrap a trusted account. Do not expose this SQL as a public endpoint. Thereafter, admin-only actions are guarded by database-side role checks and audited.

## What is not live yet
- The Supabase migrations have not been executed against the live project.
- No real login page or deployed Supabase client configuration has been connected to the public site.
- No payment gateway has been selected or connected; there are no merchant credentials or verified webhook secrets in this repository.
- Order creation, unpaid cancellation and refund request/review RPCs are defined in migration 004, but they are not live until the migration is applied and tested. Refund approval is only an administrative decision; it does not send money.
- Payment confirmation, digital file delivery, balanced ledger posting and seller payout are still not live. The third migration intentionally blocks direct ledger writes until a balanced, audited server-side posting workflow is implemented.

## Commission configuration
Migrations 004 and 005 intentionally leave the platform commission rate unconfigured. Order creation will fail safely until the owner chooses a commission rate. Do not choose a rate without explicit owner approval. After approval, a signed-in admin can call `admin_set_commission_bps(p_rate)` with basis points (100 = 1%, 1000 = 10%); the change is recorded in the audit log. Never expose a public settings-write endpoint.
- Do not accept real customer payments until a provider is contracted/configured and webhook signature verification, reconciliation, refunds and release tests are complete.
