# TakiyaHub index audit and performance benchmark

Date: 2026-12-23
Scope: read-only Production catalog/plan inspection plus disposable PostgreSQL benchmark. No Production DDL, index drops, data changes, or deployment.

## Executive decision

**No index removal or index replacement is justified by the evidence collected so far.** The Supabase Performance Advisor reports 38 unused-index findings, but an unused counter is not proof that an index is unnecessary. Several indexes support foreign-key maintenance or important flows that have little/no Production traffic yet.

The Advisor response exposed 36 individual finding details while reporting a total count of 38. The two unreturned finding names are explicitly left unresolved rather than guessed. A fresh complete catalog snapshot and the Advisor's count are recorded separately; PostgreSQL's local `idx_scan=0` count is not equivalent to the Advisor's 38 because statistics snapshots and Advisor evaluation windows differ.

## Classification

| Class | Count / status | Decision |
|---|---:|---|
| Necessary query-support indexes | At least 7 confirmed by representative EXPLAIN plans | Keep |
| Constraint-protected indexes | 0 of the 38 Advisor findings; the listed findings are ordinary non-unique indexes | Keep all PK/UNIQUE indexes regardless of usage counters |
| Potentially redundant indexes | 0 proven | Do not consolidate without matching leading-column/order/predicate proof |
| Safe-to-remove indexes | 0 proven | No DROP INDEX migration |
| Advisor findings with detail available | 36 of 38 | Two names remain unreturned by the Advisor response and must not be guessed |

### Query-support indexes confirmed in plans

- `order_items_seller_idx`: seller order list plan used a Bitmap Index Scan.
- `ledger_entries_account_id_idx`: seller payable aggregation plan used a Bitmap Index Scan.
- `account_lifecycle_queue_idx`: lifecycle queue plan used a Bitmap Index Scan.
- `refund_requests_customer_created_idx`: customer refund history plan used an Index Scan.
- `seller_payout_requests_seller_created_idx`: seller payout history plan used an Index Scan.
- `refund_events_request_time_idx`: refund event timeline plan used a Bitmap Index Scan.
- `digital_access_grants_item_time_idx`: entitlement grant history plan used a Bitmap Index Scan.

These plans were obtained with representative predicates and synthetic UUID parameters against the small current Production dataset. They demonstrate planner eligibility/use, not representative production latency.

### Advisor findings returned by the API

`account_lifecycle_queue_idx`, `seller_payout_requests_paid_by_idx`, `seller_payout_requests_rejected_by_idx`, `ledger_entries_account_id_idx`, `seller_payout_requests_reviewed_by_idx`, `ledger_transactions_created_by_idx`, `order_items_order_id_idx`, `order_items_product_id_idx`, `order_status_events_actor_id_idx`, `product_files_uploaded_by_idx`, `products_seller_id_idx`, `service_delivery_events_item_time_idx`, `seller_application_documents_user_id_idx`, `digital_access_grants_item_time_idx`, `refund_requests_customer_created_idx`, `refund_requests_payment_status_idx`, `refund_events_request_time_idx`, `seller_applications_reviewer_id_idx`, `refund_seller_adjustments_seller_idx`, `seller_payout_events_actor_id_idx`, `refund_request_items_item_idx`, `refund_request_items_seller_idx`, `seller_payout_events_approved_by_idx`, `ledger_entries_tx_idx`, `seller_payout_events_paid_by_idx`, `digital_access_grants_customer_id_idx`, `digital_access_grants_product_id_idx`, `refund_events_actor_id_idx`, `refund_requests_approved_by_idx`, `refund_requests_completed_by_idx`, `refund_requests_order_id_idx`, `service_delivery_events_actor_id_idx`, `service_delivery_events_seller_id_idx`, `order_status_events_order_changed_idx`, `seller_payout_requests_seller_created_idx`, `seller_payout_requests_approved_by_idx`.

The 36 names above are all findings whose detail was returned. The two additional Advisor findings are not named in the connector response; this is a retrieval limitation, not a classification result.

## Query plan review

Representative Production `EXPLAIN (COSTS, VERBOSE)` checks:

| Query family | Observed plan |
|---|---|
| Seller order items joined to orders | `order_items_seller_idx` Bitmap Index Scan + orders primary-key lookup |
| Seller payable ledger sum | `ledger_entries_account_id_idx` Bitmap Index Scan |
| Digital file metadata lookup | `product_files_pkey` + `products_public_catalog_idx` |
| Customer order history | `orders_customer_created_idx` Bitmap Index Scan |
| Account lifecycle worker queue | `account_lifecycle_queue_idx` Bitmap Index Scan |
| Customer refund history | `refund_requests_customer_created_idx` Index Scan |
| Seller payout history | `seller_payout_requests_seller_created_idx` Index Scan |
| Refund event timeline | `refund_events_request_time_idx` Bitmap Index Scan |
| Digital entitlement grant history | `digital_access_grants_item_time_idx` Bitmap Index Scan |

The Production tables are very small and many row estimates are unavailable (`reltuples=-1`). These plans are useful structural evidence only; they are not a workload benchmark.

## Disposable benchmark

`supabase/tests/index_performance_benchmark.sql` builds 250,000 synthetic rows per representative table in a separate disposable PostgreSQL 16 service. It runs three representative queries with matching indexes, drops only those fixture indexes, reruns ANALYZE, and executes the same queries without indexes. `scripts/test-index-performance-benchmark.sh` checks that the indexed and no-index plan phases were emitted and that the representative seller query transitions from an index plan to a sequential scan. The output includes EXPLAIN ANALYZE timings and buffer counts for review; CI does not enforce a fragile wall-clock threshold.

## Safe optimization outcome

No migration is created because no index drop or replacement has been proven safe. The existing eight FK indexes remain. No new index is proposed from the current low-volume Production plans. Any future candidate must pass:
1. FK/PK/UNIQUE and partial-predicate dependency review.
2. Representative query-plan and synthetic workload comparison.
3. Full regression tests and CI.
4. Separate explicit approval before any Production DDL.

## Remaining work

- Retrieve the two missing Advisor finding names from a complete report/export.
- Expand the disposable benchmark to every candidate query/index pair after complete SQL/query inventory review.
- Collect workload stats after real traffic exists and reassess write amplification/storage tradeoffs.
- Do not interpret this report as approval to drop indexes or change Production.
