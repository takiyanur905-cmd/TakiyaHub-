# Seller Digital Product History and Update Guard
Date: 2026-12-20

## Seller UI
- Seller workspace now loads up to 100 own digital products, newest first, scoped by authenticated seller UUID.
- Shows title, BDT price, status and creation date.
- Any saved draft can be submitted for review, including after the seller returns in a later session.
- Successful submission updates the local status to pending_review; failed or empty updates are reported without claiming success.

## Staging database security
- Added `0020_guard_digital_product_seller_updates.sql`.
- Applied the same migration to isolated Staging project `gfayftyjrbpxnajxtcve`.
- A non-moderator authenticated seller can only transition their own unchanged draft to pending_review. They cannot change the seller, price, title, description, file path, version, or directly set published/rejected status.
- Authorized listing moderators can continue to make decisions through `admin_moderate_listing`.
- Trigger is SECURITY INVOKER with empty search_path; direct EXECUTE is revoked from PUBLIC, anon and authenticated. PostgreSQL invokes trigger functions through the trigger.
- Read-back confirms trigger exists, SECURITY INVOKER, empty search_path, no anon/authenticated direct EXECUTE.

## CI and limits
- Seller draft-history UI commit `375dc7080ca4544ca734462cbd8b5466f5f55e2b`: schema static check and frontend/API build/smoke-test passed.
- Update guard migration commit `4f9d43b80b725ec080fb14f49c23a5f9d81de838`: schema static check and frontend/API build/smoke-test passed.
- No Auth users exist in Staging, so signed-JWT seller and moderator runtime tests remain unperformed.
- No Production migration or deployment.
