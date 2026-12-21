# Main live migration-source reconciliation — 2026-12-21

**Scope:** Read-only inspection of the TakiyaHub Main Supabase project `botosranvfrifjfudbtc`.
**Branch:** `finance-settlement-main-schema`.
**Safety:** No SQL/DDL was applied. No Staging or Takiya Win resources were changed.

## Verified Main project identity

- Project: `TakiyaHub`
- Ref: `botosranvfrifjfudbtc`
- Region: `eu-west-1`
- Status at inspection: `ACTIVE_HEALTHY`
- PostgreSQL engine: 17

## Migration history evidence

The Main project's migration history contains the canonical marketplace migrations 001–010, followed by two additional Main-only migrations:

| Version | Name |
|---|---|
| `20261221080816` | `seller_net_payable_accounting` |
| `20261221080926` | `product_storage_mime_allowlist` |

These two exact SQL source files are not present in the current repository migration allowlist. Their contents must not be guessed or replaced with a newly invented migration. The live migration history is authoritative evidence that they ran, but it is not a substitute for their SQL source.

## Read-only live schema evidence

### Seller payable

- `public.get_seller_payable_summary()` exists.
- It is `SECURITY DEFINER`, marked `STABLE`, and has an empty `search_path`.
- Its current body matches the seller-facing summary function in repository migration `20261220000800_seller_payable_summary.sql`: it requires an authenticated active seller and returns that seller's active ledger-account balances.
- This match does **not** prove that the full `seller_net_payable_accounting` migration is represented in the repository. The migration may have changed other objects, grants, constraints, triggers, or data.

### Product storage MIME allowlist

The two current Storage buckets are private:

| Bucket | Max size | Current allowed MIME types |
|---|---:|---|
| `seller-application-documents` | 10 MiB | PDF, JPEG, PNG |
| `takiya-product-files` | 50 MiB | PDF, ZIP, EPUB, DOCX, XLSX, PPTX, TXT, CSV, JPEG, PNG, WebP, MPEG audio, MP4 audio, MP4 video |

These are live bucket settings observed at inspection time. They are evidence of the resulting configuration, not proof of the exact SQL or whether the migration also changed other Storage settings/policies.

### Existing finance RPC security metadata

The following inspected finance functions are SECURITY DEFINER with an empty search_path:

- `record_verified_order_payment`
- `get_seller_payable_summary`
- `request_seller_payout`
- `admin_review_seller_payout`

This is metadata verification only, not a full authorization or penetration test.

### Transaction table row counts

The following Main tables each returned zero rows at inspection time:

- `orders`
- `order_items`
- `payment_records`
- `ledger_transactions`
- `ledger_entries`
- `seller_payout_requests`
- `seller_payout_events`
- `seller_applications`
- `seller_application_documents`

This reduces the amount of existing business data to reconcile, but does not prove that no other dependent rows or manually-created database objects exist.

## Release-gate decision

**Blocked — do not apply migration 011 to Main yet.**

The missing SQL source for both Main-only migrations is still a hard reconciliation gap. Before any production migration:

1. Recover the exact original SQL for both migrations from a trusted source (Supabase migration artifact, original operator copy, or repository history).
2. Add the recovered SQL to the feature branch with provenance and original version/name preserved; do not reconstruct it from observed final state.
3. Build a disposable PostgreSQL fixture that applies the complete Main migration history in order, including these two migrations, then applies migration 011.
4. Run the complete refund, payout-reservation, Storage entitlement, RLS, and concurrency tests against that fixture.
5. Re-check live Main migration history and object definitions immediately before any separately approved rollout.

No live database mutation, PR merge, or deployment is authorized by this report.
