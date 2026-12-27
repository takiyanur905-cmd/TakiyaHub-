# Manual Payment — Operations Runbook (Draft / Not Approved)

Status: **DRAFT TEMPLATE ONLY.** This document does not authorize payment collection, provider activation, deployment, migration, or use of a receiving account. All bracketed fields require owner completion and review before any release.

## 1. Operating boundary

- Supported provider account types, if separately approved: bKash Personal Retail Account (PRA) and Nagad Merchant.
- Ordinary personal-wallet Send Money collection is not an approved substitute.
- A customer transaction ID, screenshot, SMS, browser callback, or submitted claim is not proof of payment.
- An order remains unpaid until an authorized reviewer independently verifies the receiving account's official provider statement and the trusted server-side finalizer confirms the accounting transaction.
- Never request or record a wallet PIN, OTP, password, full sender number, or customer banking credentials.
- Keep both provider methods disabled until all release gates and separate owner approvals are complete.

## 2. Required owner-controlled contacts and limits

Complete and verify before release; do not publish private contact or account data in this repository.

| Item | Required value |
|---|---|
| Operations owner / role | [OWNER TO COMPLETE] |
| Primary support contact and hours | [OWNER TO COMPLETE] |
| Escalation contact / backup reviewer | [OWNER TO COMPLETE] |
| bKash provider account reference and approved collection purpose | [VERIFY PRIVATELY; DO NOT COMMIT ACCOUNT NUMBER] |
| Nagad provider account reference and approved collection purpose | [VERIFY PRIVATELY; DO NOT COMMIT ACCOUNT NUMBER] |
| Per-transaction limit | [PROVIDER-CONFIRMED LIMIT] |
| Daily aggregate limit | [PROVIDER-CONFIRMED LIMIT] |
| Order payment expiry window | [OWNER + PROVIDER POLICY] |
| Statement retrieval cadence and timezone | [OWNER TO COMPLETE] |
| Record retention and backup expiry policy | [LEGAL / PROVIDER / OWNER REVIEW] |

No limit, support address, provider permission, or business-hour commitment is assumed by this template.

## 3. Daily reconciliation procedure

For each submitted claim:

1. Sign in using an individual active Admin account; never share accounts.
2. Open the provider's official merchant/PRA transaction history or statement through the provider's trusted channel.
3. Match the receiving account identity, provider, exact transaction ID, exact BDT amount, transaction timestamp, and available sender reference. Confirm the funds are actually credited/settled according to that provider's rules.
4. Check that the same provider transaction has not already been applied to another order or recorded in another channel.
5. Approve only when every required field matches the order and the provider statement. The server-side finalizer must re-check order state and amount atomically.
6. If any field is missing, duplicated, delayed, reversed, ambiguous, or inconsistent, choose `needs_review` or reject; do not mark the order paid.
7. Record only a non-sensitive statement reference or internal case reference in the review reason. Never upload a provider statement, account number, or customer banking data to GitHub or CI.
8. At end of each reconciliation window, compare provider statement totals against the system's confirmed manual-payment records and investigate every difference.

Reconciliation owner: [OWNER TO COMPLETE]. Reviewer separation and approval authority: [OWNER TO COMPLETE].

## 4. Duplicate, delayed, and uncertain outcomes

- A duplicate transaction ID must never be applied to a second order.
- If the browser times out after submission or review, reload the server-side status before retrying; do not create a second claim or assume the action failed.
- If the provider statement is delayed, leave the claim pending or move it to `needs_review`; do not infer success from customer evidence.
- If a payment is reversed, disputed, or later found to be misapplied, preserve the original audit trail and escalate to the operations owner. Do not edit audit history or manually change an order/payment row.
- Escalation case reference: [OWNER TO DEFINE].

## 5. Refund and customer-support handling

- Manual Payment approval does not itself authorize a refund or seller payout.
- Refunds must use the marketplace's separately approved refund workflow and its own release gate. Do not issue a manual wallet transfer and then mark a database refund complete.
- Before any refund, verify the original settled payment, refund eligibility, amount, destination permitted by provider policy, maker-checker approval, and the platform's refund state.
- Customer-facing response template, refund SLA, dispute path, and escalation contact remain [OWNER / LEGAL / PROVIDER REVIEW REQUIRED].
- Never promise a refund date or provider settlement time until verified against the applicable provider terms and operating policy.

## 6. Disable, rollback, and incident response

1. If a provider account is compromised, provider permission is withdrawn, reconciliation is unavailable, or unexplained discrepancies occur, stop accepting new claims by disabling the method through the approved server-side control. In this draft, provider activation is deliberately unavailable.
2. Preserve relevant non-sensitive audit metadata and provider case references. Do not delete evidence or alter append-only audit events.
3. Notify the designated operations owner and provider using verified contact channels: [OWNER TO COMPLETE].
4. Determine whether any submitted claims remain unresolved; keep affected orders unpaid until independently reconciled.
5. If account data must be erased, use the audited clear operation only under an approved incident procedure. Understand that clearing live rows does not purge retained backups or external provider records.
6. Restore only in an isolated environment first, using the matching encrypted database backup and keyring backup. A disposable PostgreSQL test is not proof of hosted recovery.
7. Resume only after incident closure, provider confirmation where applicable, a fresh review, and separate explicit owner approval.

Incident commander: [OWNER TO COMPLETE]. Recovery decision authority: [OWNER TO COMPLETE].

## 7. Evidence and release checklist

Before this runbook can be approved, attach or privately retain evidence for each item without committing secrets or private statements:

- [ ] Written provider permission for the exact business collection purpose and account type, independently verified through provider channels.
- [ ] Named primary and backup operations owners; individual Admin accounts and separation-of-duties policy.
- [ ] Provider-confirmed transaction and daily limits, settlement/reversal rules, and statement access cadence.
- [ ] Completed reconciliation, duplicate, delayed-payment, dispute, and exception procedures.
- [ ] Approved refund process, customer support channel, response hours, and escalation policy.
- [ ] Approved retention, privacy, evidence-access, backup expiry, and incident response policies.
- [ ] Hosted isolated Auth/API/Storage tests on an explicitly approved disposable environment.
- [ ] Independent security review of RLS, RPC grants, SECURITY DEFINER ownership/search_path, lock order, idempotency, and audit immutability.
- [ ] Recovery drill with coordinated write freeze, durable checkpoint evidence, full key-reference scan, matching keyring restore, and rollback approval.
- [ ] Separate owner approvals for merge, migration, deployment, provider account configuration, and activation.

**Release decision: NOT APPROVED until every applicable item is evidenced and each separate owner approval is recorded.**
