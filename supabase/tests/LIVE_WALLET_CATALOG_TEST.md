# Live wallet catalog gate

## Purpose
`live_wallet_catalog_assertions.sql` is a read-only catalog assertion for the currently deployed TakiyaHub game/demo-wallet schema. It checks RLS enablement, direct browser table grants, expected own-wallet and participant-only policies, authenticated-only user RPC grants, fixed empty search paths on SECURITY DEFINER RPCs, and the service-role-only game-result RPC.

## Safety
- The script performs catalog reads only. It does not create users, insert wallet funds, transfer balances, change policies, or alter schema.
- It is safe to run as a read-only verification query against the existing project.
- A passing result proves only the catalog conditions checked. It does not prove runtime authorization under real JWT sessions or concurrent transfer behavior.

## Run
1. Open the intended TakiyaHub Supabase SQL Editor.
2. Open `supabase/tests/live_wallet_catalog_assertions.sql` from the repository.
3. Review that the project ref is `botosranvfrifjfudbtc` before running.
4. Run the complete script.
5. Record the returned result and timestamp.

Expected success row: `TakiyaHub live wallet catalog assertions passed`.

## Still required in isolated staging
Use two real test Auth users and actual authenticated sessions to verify:
- each user can see only their own wallet;
- transaction history is visible only to sender/recipient;
- anonymous callers cannot execute user RPCs;
- duplicate transfer request keys are idempotent;
- key reuse with a different payload is rejected;
- concurrent outgoing transfers cannot overdraw;
- opposite-direction transfers do not deadlock;
- game-result RPC remains unavailable to browser roles.

Do not create synthetic users or seed balances in the production project. The marketplace staging database and the game/demo-wallet project are separate environments and must not be mixed.
