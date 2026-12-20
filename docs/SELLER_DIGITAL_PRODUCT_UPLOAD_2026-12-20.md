# Seller Digital Product Upload — 2026-12-20

## Code change
- Added a seller-only digital product upload form to the authenticated seller workspace in `src/main.tsx`.
- The form accepts a title, optional description, BDT price and one file.
- Client rejects empty files and files larger than 100 MiB, matching the Staging private bucket's configured 104857600-byte limit.
- Uploads to the private `digital-deliveries` bucket using a path beginning with the authenticated user's UUID and a random UUID filename.
- Creates a `digital_products` row only after Storage upload succeeds, with `status='draft'`, version 1 and price stored in paisa.
- If product-row creation fails, the just-uploaded object is removed as compensating cleanup.
- The existing Staging Storage INSERT policy checks the UUID folder prefix and approved seller profile; the digital_products INSERT policy checks seller ownership and approved seller status.
- New products remain drafts; admin moderation is still required before publication.

## Staging configuration verified
- Bucket `digital-deliveries` is private.
- File size limit is 104857600 bytes (100 MiB).
- Allowed MIME types are unrestricted at bucket level; this UI does not claim content scanning or malware inspection.

## Validation status
- The source change is committed on `foundation/core-platform`.
- GitHub CI must run against the resulting commit before this change is considered build-verified.
- No Auth users currently exist in Staging, so no real seller upload has been executed. The Storage/RLS policies and product insert flow require an approved seller session and remain runtime-unverified.
- No Production database or frontend change was made.
