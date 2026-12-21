# TakiyaHub — Refund Regression, Concurrency & Digital Security Test Suite

**Status:** Test specification only — NOT EXECUTED  
**Target:** isolated disposable PostgreSQL/Supabase test project only  
**Draft branch:** `draft/fix-seller-application-contract-20261221`  
**Production/staging:** no changes made; do not apply these tests to either environment.

This suite is aligned to the current draft files:

- `supabase/drafts/20261221_refund_schema.sql`
- `supabase/drafts/20261221_refund_request_admin_rpcs.sql`
- `supabase/drafts/20261221_refund_processing_completion_rpcs.sql`
- `supabase/drafts/20261221_line_aware_digital_entitlement_refunds.sql`

It is a test plan, not evidence that any test has passed.

---

## 1. Release-blocking prerequisites

Do not enable customer-facing partial refunds until all of these are resolved and verified:

1. **Compile the complete migration chain in a disposable database.** Confirm enum types, table columns, constraints, grants, helper functions, ledger reference uniqueness, and function signatures match the live schema contract.
2. **Digital file object isolation.** The current Storage authorization helper is product-folder based. If deliverables, previews, drafts, or internal files share a product UUID folder, a valid buyer entitlement may expose all objects in that folder. Separate private deliverables from non-deliverables or add object-level classification and enforce it in Storage policies before launch.
3. **Quantity greater than one.** Current line-aware entitlement treats an order item as all-or-none. A partial-quantity refund cannot safely revoke only the refunded units until refunded quantity is modelled and entitlement rules are updated.
4. **Provider reference uniqueness.** Verify and enforce the intended uniqueness scope for external refund references. The current completion RPC does not itself show a cross-request uniqueness guard; duplicate provider references must not be silently accepted for separate refunds.
5. **Concurrent refund/payout lock protocol.** Prove that customer requests, refund completion, and payout reservation serialize without over-refund, deadlock, or paying funds already reversed by a refund.
6. **Maker-checker policy.** Refund review currently allows an administrator to approve/reject; a distinct approver/completer rule is not implemented in these drafts. Decide and implement the required separation before launch if the marketplace requires it.
7. **Negative Seller Payable recovery.** Verify refunds after payout create the correct negative seller payable and future Seller NET is applied against that debt before another payout can be requested or paid.

---

## 2. Customer request validation

| ID | Scenario | Expected result |
|---|---|---|
| RQ-01 | Unauthenticated caller submits request | Rejected |
| RQ-02 | Customer A requests refund for customer B's order | Rejected; no rows written |
| RQ-03 | Inactive customer submits request | Rejected |
| RQ-04 | Seller/admin account submits customer refund | Rejected unless explicitly permitted by approved role policy |
| RQ-05 | Order is unpaid/cancelled or outside allowed statuses | Rejected |
| RQ-06 | Payment is pending/failed/unverified | Rejected |
| RQ-07 | Payment is verified and reconciles to order total | Request may proceed |
| RQ-08 | Payment/order currency is not BDT | Rejected |
| RQ-09 | Empty, non-array, or more than 100 refund lines | Rejected |
| RQ-10 | Missing/invalid order item UUID or amount | Rejected; no partial writes |
| RQ-11 | Duplicate order item appears twice in one request | Rejected |
| RQ-12 | Order item belongs to another order | Rejected |
| RQ-13 | Zero or negative line amount | Rejected |
| RQ-14 | Requested line amount exceeds remaining refundable line value | Rejected |
| RQ-15 | Cumulative requested + approved + processing + completed exceeds line total | Rejected |
| RQ-16 | Same idempotency key and identical payload | Same refund request ID returned; no duplicate lines/event |
| RQ-17 | Same key reused with changed order/reason/lines/amount | Rejected |
| RQ-18 | Rejected, failed, or cancelled request is retried with a new key | Reservation is released; new request may proceed within remaining refundable amount |
| RQ-19 | Retry the exact same key/payload after the original refund completed and payment status became refunded | Original request ID is returned; no new request/lines/event are written |
| RQ-20 | Reuse an existing key but duplicate one item and omit another while preserving the same total | Rejected as a different payload |

**Additional edge checks:** malformed JSON types, numeric overflow, invalid UUID text, whitespace-only reason/key, and duplicate JSON keys. Assert every failure rolls back the entire transaction.

---

## 3. Admin lifecycle and audit history

| ID | Scenario | Expected result |
|---|---|---|
| AD-01 | Non-admin approves/rejects | Rejected |
| AD-02 | Admin approves a requested refund | Status becomes approved; reviewer/time and event recorded |
| AD-03 | Admin rejects without a valid reason | Rejected |
| AD-04 | Admin rejects with a valid reason | Status becomes rejected; reviewer/time and event recorded |
| AD-05 | Approve/reject an already reviewed request | Rejected |
| AD-06 | Move requested directly to processing | Rejected |
| AD-07 | Move approved to processing | Status/event recorded once |
| AD-08 | Complete without external reference or proof | Rejected |
| AD-09 | Complete while not processing | Rejected |
| AD-10 | Complete with same provider reference and proof after success | Idempotent no-op; no second journal/event |
| AD-11 | Replay completed request with different provider details | Rejected |
| AD-12 | Update/delete a refund event directly | Rejected by append-only trigger |
| AD-13 | Customer attempts direct INSERT/UPDATE/DELETE on refund tables | Denied |
| AD-14 | Customer reads another customer's refund lines/events | No rows visible |

Verify that each successful transition has exactly one corresponding append-only event, with correct actor, from/to status, and amount metadata.

---

## 4. Accounting and allocation correctness

All amounts are integer minor units. Do not introduce or assume a commission percentage; use the recorded `orders.commission_minor`.

| ID | Scenario | Expected result |
|---|---|---|
| AC-01 | One seller, one order item, partial refund | Seller NET and commission reversal sum exactly to gross refund |
| AC-02 | One seller, multiple items | Line splits sum to seller-level refund and commission reversal |
| AC-03 | Multiple sellers in one order | Seller allocations reconcile exactly to the order totals |
| AC-04 | Largest Remainder tie | Stable deterministic tie-break by seller UUID |
| AC-05 | Line-level Largest Remainder tie | Stable deterministic tie-break by order_item UUID |
| AC-06 | Zero recorded commission | Commission reversal is zero; full gross refund reduces seller payable |
| AC-07 | Full refund of a seller's gross | Reversal equals that seller's original allocated commission |
| AC-08 | Several partial refunds over time | Cumulative commission reversal equals the cumulative target; no repeated reversal |
| AC-09 | Refund split includes multiple sellers | Each seller liability is debited by its own Seller NET refund |
| AC-10 | Ledger journal after completion | Total debits equal total credits exactly |
| AC-11 | Missing clearing/commission/seller liability account | Entire completion transaction rolls back |
| AC-12 | Completed refund replay | No second ledger transaction or ledger entries |
| AC-13 | Cumulative completed refund exceeds payment | Rejected |
| AC-14 | Payment status after partial completion | `partially_refunded` |
| AC-15 | Payment status after full cumulative completion | `refunded` |
| AC-16 | Reuse same external provider refund reference on a different request | Rejected by normalized unique index, including case/outer-space variants |
| AC-17 | Order item sum differs from subtotal/total, or commission is outside 0..subtotal | Completion rejected before allocation or ledger writes |

For every successful completion, independently recompute:
- original seller gross from `order_items`;
- original seller commission allocation using Largest Remainder;
- prior completed seller refund and commission reversal;
- current Seller NET refund and commission reversal;
- journal debit/credit totals.

The independently computed values must match the stored refund lines and ledger entries.

---

## 5. Seller payout interaction and negative balance recovery

| ID | Scenario | Expected result |
|---|---|---|
| PY-01 | Refund before seller payout | Seller payable decreases by Seller NET refund |
| PY-02 | Seller already withdrew; later refund makes payable negative | Negative Seller Payable/debt is recorded correctly |
| PY-03 | Seller earns new NET while debt exists | New NET first offsets outstanding debt |
| PY-04 | Debt remains after partial offset | Payout request is blocked for unavailable balance |
| PY-05 | Debt fully recovered | Only remaining positive payable becomes payout-eligible |
| PY-06 | Refund and payout request run concurrently for same seller | Serialized; no overpayment or double reservation |
| PY-07 | Multiple sellers affected by one refund | Seller account locks are acquired in deterministic seller UUID order |
| PY-08 | Payout is requested while funds are reserved or reversed | Available balance excludes reservations and completed refund debits |

Use two independent database sessions for concurrency tests. Record transaction start/end, lock waits, resulting balances, payout reservation totals, and final ledger state.

---

## 6. Digital product entitlement and Storage security

| ID | Scenario | Expected result |
|---|---|---|
| DG-01 | Buyer has verified payment and no refund | Entitled order item can access its published deliverable |
| DG-02 | One item is partially refunded but not fully refunded | That item retains access under current all-or-none line policy |
| DG-03 | One item is fully refunded | Only that item loses access |
| DG-04 | Another item in same order is not refunded | Its access remains |
| DG-05 | Every item in order is fully refunded | No item remains entitled |
| DG-06 | Refund is only requested/approved/processing | Access is not revoked before completed refund |
| DG-07 | Different customer requests product file | Denied |
| DG-08 | Unverified payment, inactive seller, or unpublished product | Denied |
| DG-09 | Invalid folder UUID or unrelated folder | Denied |
| DG-10 | Product has deliverable plus preview/draft/internal object in same folder | Must be denied or isolated; current folder-level policy is a release blocker |
| DG-11 | Order item quantity is greater than one and only some units are refunded | Not safely supported by current all-or-none model; block partial-quantity refund until model is extended |

Test both RPC entitlement and direct Storage object URLs. A passing RPC test alone does not prove that direct object access is secure.

---

## 7. Concurrency and idempotency test recipes

Run these only in an isolated disposable database with fixture data and two or more independent sessions.

### C-01 — competing requests against one order item
- Session A and Session B submit different idempotency keys for the same remaining line value at the same time.
- Combined accepted reservations must never exceed the line's refundable amount.
- One request may be rejected after the other commits; no partial data may remain.

### C-02 — duplicate request retry
- Two sessions submit the same customer/key/payload concurrently.
- Exactly one request ID, one set of lines, and one requested event must exist.
- Repeat the request after completion/payment status becomes refunded; the original ID must still be returned.
- Replace one item with a duplicate of another while keeping the same total; the changed payload must be rejected.

### C-03 — duplicate completion
- Two admins/sessions attempt to complete the same processing refund.
- Exactly one journal transaction and one completion event must exist.
- A retry with identical provider details is a no-op.
- Two different refunds race using the same external provider reference; the normalized unique index permits only one.

### C-04 — refund completion versus payout reservation
- Run refund completion and seller payout request concurrently for the same seller.
- Final payable and reservation values must reflect one serializable ordering.
- It must be impossible to pay the seller funds already reversed by the completed refund.

### C-05 — multi-seller lock ordering
- Run two refunds affecting overlapping seller sets in opposite line order.
- Both RPCs must lock seller accounts in the same deterministic order; no deadlock should occur.

### C-06 — refund request versus completion
- Race a new customer request with completion of an earlier request for the same order.
- Cumulative accepted + completed amounts must never exceed the original item/payment cap.

Capture PostgreSQL deadlock/serialization errors. A transaction that aborts safely is preferable to an incorrect balance, but repeated unexplained deadlocks must be resolved before release.

---

## 8. Required fixture matrix

Create synthetic users and records only in a disposable test project:

- Customer A and Customer B.
- Two sellers, each with an active BDT seller-liability ledger account.
- One admin; optionally two admins to test maker-checker.
- One paid order with at least three items split across both sellers.
- One order with quantity greater than one.
- Verified payment record exactly matching order total.
- Published digital products with separate deliverable and preview/internal objects.
- A seller with positive payable, a seller with zero payable, and a seller with a negative payable after a simulated prior payout/refund.
- Ledger accounts 1000 and 4000 and the exact helper functions required by the RPCs.

Never use real customer data, live payment credentials, or actual provider refund calls.

---

## 9. Execution evidence required before release

For each test, record:
- test ID and timestamp;
- database version and migration commit;
- fixture identifiers (synthetic only);
- SQL/session commands or automated test name;
- expected and actual result;
- final relevant row counts and ledger sums;
- pass/fail and reviewer.

Release gate:
- All RQ, AD, AC, PY, DG and C tests pass in isolated PostgreSQL/Supabase.
- No unresolved release-blocking prerequisite remains.
- Security checks include direct Storage object access, not only RPC calls.
- A second reviewer independently checks the financial allocation and journal outputs.
- Only after that may a separate deployment approval be requested.

**Current execution status: NOT RUN.** No migration was applied, no live data was modified, no provider refund was initiated, and no deployment/merge was performed.


### Digital file storage boundary — required before enabling transfers
- Customer with a valid entitlement requests an object at `<product_uuid>/deliverables/<file>`: allowed.
- Same customer requests `<product_uuid>/preview/<file>`, `<product_uuid>/drafts/<file>`, or an object directly under `<product_uuid>/`: denied.
- Unrelated customer requests the deliverables object: denied.
- Seller and admin access remain consistent with their existing roles.
- Metadata insert/update outside `<product_uuid>/deliverables/`: rejected by RLS/CHECK.
- Entitlement RPC returns only metadata inside the deliverables folder.
- Verify the frontend uploader writes to the deliverables path.

### Digital product lifecycle guard — additional required cases
- Seller uploads only to `<product_uuid>/deliverables/<file>`; uploads to the product root, preview, drafts, or another folder are denied by Storage INSERT policy.
- Upload is denied for another seller's product, inactive seller, published listing, or non-digital product.
- Admin approval of a digital listing without a product_files metadata row is rejected.
- Admin approval with metadata but no matching real Storage object is rejected.
- Admin approval with metadata uploaded by someone other than the product's seller is rejected.
- Admin approval succeeds only when the matching private object is in the dedicated deliverables folder and the seller remains active.
- Non-digital product review behavior remains unchanged.
- Verify the replacement review RPC retains the exact existing signature, SECURITY DEFINER, empty search_path, owner, and authenticated EXECUTE grant.
- Verify the new Storage INSERT policy does not grant UPDATE/DELETE/SELECT access.

### Digital upload byte-validation and malware gate — release-blocking
- Declared MIME, extension, and actual detected signature must agree; spoofed and double-extension files are rejected.
- Format parser rejects truncated, malformed, encrypted/unsupported, polyglot, and resource-exhausting files.
- Archive bombs, nested executables, macros, and unsupported archives remain blocked unless isolated inspection is proven.
- Scanner clean verdict is required before promotion from quarantine to deliverables.
- Malware, scanner outage, timeout, unknown verdict, or malformed scanner response fails closed; object remains unavailable to customers.
- Client cannot set validation/scan status, canonical metadata, or final deliverables path.
- Validation failure deletes quarantine objects and creates no downloadable metadata.
- Upload intent checks active seller, product ownership, editable status, allowed size and allow-list on the server.
- Signed URL issuance rechecks current customer entitlement and clean validation status; direct Storage access is tested separately.
- Verify per-seller quotas, concurrent upload isolation, rate limits, parser limits, audit metadata, and orphan cleanup.
- No paid malware-scanning provider may be connected until setup/monthly/per-file costs and privacy terms are disclosed and explicitly approved.

### 2026-12-21 source-level lock-order review — additional concurrency gates

A read-only inspection of the current primary-project function definitions was compared with the refund drafts. This is source-level evidence only; it is not a concurrency test.

| Operation | Relevant lock order observed | Interaction |
|---|---|---|
| `request_order_refund` | order row → existing refund row (idempotency retry) → payment row | Same order-first prefix as completion; order lock serializes competing requests for one order. |
| `admin_complete_refund_request` | order row → refund row → payment row → seller liability rows in seller UUID order | Serializes completion against requests for the same order and against payout balance changes on each seller account. |
| `record_verified_order_payment` | order row → seller liability account upsert(s), seller UUID order | Same order-first pattern; a refund cannot complete against an order while its payment-posting transaction still owns the order lock. |
| `request_seller_payout` | seller liability account row → read balance/reservations → insert payout request | Shares the seller-account serialization point with refund completion. |
| `admin_review_seller_payout` mark-paid | payout request row → seller liability account row → journal | Refund completion does not lock payout-request rows, so this observed pair has no reverse lock edge in the current function bodies; both serialize at the seller account. |

**Additional execution gates (not run):**
- **C-07 — refund completion vs payout mark-paid:** run two sessions against one seller, with an already-approved payout. Assert one serial order, exact final Seller Payable, no payout beyond the post-refund balance, and no double debit.
- **C-08 — refund completion vs payment posting:** use a controlled fixture and two sessions; verify order-row serialization prevents a refund from completing against an order while payment posting is still in flight. A paid order must retain its exact payment/ledger reconciliation.
- **C-09 — multi-seller account acquisition:** verify the database actually acquires seller liability row locks in seller UUID order under the deployed query plan; do not treat the SQL `ORDER BY` text alone as runtime proof.
- Record lock waits and transaction outcomes. Safe transaction aborts are acceptable; incorrect payable, duplicate journal, or payment mismatch is not.

**Source-level conclusion:** the inspected functions share compatible order/account serialization points; no direct payout-request-row/account-row lock cycle was identified in these bodies. This does not prove absence of deadlocks involving triggers, constraints, other RPCs, or runtime query plans. All C-07–C-09 tests remain NOT RUN.

### Refund provider failure recovery — new lifecycle gate

**Gap found:** the schema permits `failed` refunds and the customer-request accounting excludes failed requests from the reserved refundable amount, but the reviewed admin RPC drafts had no controlled transition from `processing` to `failed`. An external provider failure could therefore leave a request stuck in `processing`, continuing to reserve that order-item amount and blocking a legitimate retry request.

**Draft remediation:** added `supabase/drafts/20261221_refund_failure_recovery_rpc.sql` with `admin_mark_refund_failed(uuid,text)`. It is admin-only, requires a meaningful failure reason, accepts only `processing`, refuses any request carrying completion/provider settlement evidence, writes an append-only event, and deliberately creates no ledger entry or payment status change. Once failed, the existing request calculation no longer reserves its line amounts; a new customer request can be submitted with a fresh idempotency key.

**New test gates (not run):**
- **RF-01:** only active admins can mark a processing refund failed.
- **RF-02:** requested/approved/completed/failed/cancelled states cannot be changed through this RPC.
- **RF-03:** failure reason length and required-field validation.
- **RF-04:** failed request no longer consumes per-item refundable reservation; a new request can use the released amount.
- **RF-05:** no journal or payment status change on provider failure.
- **RF-06:** failure vs completion race locks the same refund row; exactly one transition succeeds and no failed refund receives a completion journal.
- **RF-07:** completed provider reference/proof remains immutable and cannot be marked failed.

The new SQL remains a GitHub Draft only. It has not been applied or runtime-tested. Provider retry policy, external reconciliation, and any real refund transfer remain manual and separately controlled.

### Controlled refund cancellation — lifecycle gap and remediation

**Gap found:** the refund schema allowed `cancelled`, and the request RPC released reservations for cancelled rows, but no reviewed RPC performed a legal transition into that state. The reservation-release rule therefore had no supported user/admin workflow.

**Draft remediation:** added `supabase/drafts/20261221_refund_cancellation_rpcs.sql`:
- Customer may cancel only their own `requested` refund.
- Admin may cancel only an `approved` refund, before provider processing starts.
- Both paths require a reason, lock the refund row, and append an audit event.
- `processing` cannot be cancelled through these RPCs; it must be reconciled with the provider and marked completed or failed.
- Cancellation creates no ledger entry and does not alter payment status.

**New test gates (not run):**
- **RC-01:** customer ownership, active profile and role enforcement.
- **RC-02:** customer cancellation allowed only from `requested`.
- **RC-03:** admin cancellation allowed only from `approved`.
- **RC-04:** cancellation vs approval/processing race has exactly one legal outcome under the refund row lock.
- **RC-05:** cancelled rows release their line-level refund reservation; fresh idempotency key can submit a valid replacement request.
- **RC-06:** no payment/ledger mutation on cancellation; immutable event includes actor and reason.
- **RC-07:** no provider settlement is initiated after cancellation commits.

**Operational boundary:** an admin must not cancel an approved refund after the provider has actually initiated settlement. The RPC cannot independently query an external provider; operators must confirm the refund has not been sent before using admin cancellation. Once status is `processing`, provider reconciliation is mandatory.

The SQL remains a Draft only; no migration or runtime test was run.

### Refund after seller withdrawal — future-earning debt recovery integration

**Gap addressed:** earlier tests described the expected negative Seller Payable behavior but did not execute the complete sequence across verified payment posting, completed refund, future earnings, and a later payout.

**New disposable PostgreSQL test:** `supabase/tests/refund_seller_debt_recovery_runtime.sql`.

The test depends on the full-schema earning fixture and the refund/payout drafts being installed in a disposable database. It does not run against primary or production.

Scenario:
1. Seller A earns 9,500 minor units from a verified sale and withdraws 5,000, leaving 4,500 payable.
2. A full-line refund is externally completed for the withdrawn sale. The seller-net refund is 9,500, so Seller Payable becomes -5,000.
3. A payout request while the balance is negative must fail.
4. A later verified sale credits 4,750 net; the balance remains -250 and payout remains unavailable.
5. A second future sale credits 4,750 net; the balance becomes 4,500.
6. A payout request for 4,501 must fail; exactly 4,500 may be requested and settled only by the two-person payout workflow.
7. The final Seller Payable balance must be zero and the payout journal balanced.

**Assertions:** exact Seller NET reversal, negative balance, payout denial while negative, future credits offset debt before withdrawal, amount cap after recovery, maker-checker attribution, and balanced payout journal.

**Execution status:** test file authored and saved to the Draft branch. It has not been run; it requires an isolated PostgreSQL database with the listed prerequisites. No Supabase schema was changed.
