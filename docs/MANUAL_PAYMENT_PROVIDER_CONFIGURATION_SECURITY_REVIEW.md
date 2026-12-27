# Manual Payment — Provider Configuration Security Review

Status: Draft review only. No provider account, secret, live setting, or production resource was changed.

## Scope reviewed

Reviewed the draft Edge Function provider configuration and methods paths, the Admin configuration UI, the draft SQL constraints, and the current release-plan statements on branch `feature/manual-payment-draft-2026-12-27`.

## Controls present

- Only an authenticated, active Admin profile can call the configure action.
- Provider names are allow-listed to bKash and Nagad.
- bKash is restricted to PRA; Nagad is restricted to Merchant account type. Ordinary personal-wallet collection is rejected.
- Receiving number format is bounded and encrypted server-side before storage; missing/invalid encryption key fails closed.
- Browser users cannot directly read provider configuration tables; the Edge Function mediates access.
- Customer method listing requires enabled state, approval metadata, expected account type, and successful decryption.
- Provider methods are disabled by default; disabling does not expose the stored number.
- Customer claims do not mark orders paid; trusted Admin review and the existing payment-posting path are required.

## Findings and release blockers

### P1 — Provider approval is an Admin attestation, not independently proven

The configure endpoint accepts `provider_approved: true` and a free-text `approval_reference`, then sets `approved_at` to the current server time. The database stores the reference and timestamp, but does not verify the reference with the provider or retain a tamper-evident evidence artifact. A privileged Admin can therefore enable a method by asserting approval without the system independently proving that the provider authorized the exact account and business collection use.

**Required before release:** obtain provider-issued written approval for the exact account type and collection purpose; have a second authorized reviewer verify the document and account ownership; store a non-public evidence reference plus reviewer identity and verification timestamp in a controlled evidence process. Keep provider enablement blocked until this review is complete. The checkbox and free-text reference alone are not proof.

### P1 — Single-Admin activation has no maker-checker separation

The same active Admin can enter the receiving number, attest provider approval, and enable collection in one action. This is too much authority for a money-receiving configuration change.

**Required before release:** separate draft configuration from activation. Require a distinct second active Admin (or separately approved owner process) to approve the exact provider, account type, recipient name, account fingerprint, and evidence reference. The second reviewer must not be the configuring actor. Record both actors and immutable audit events. Changes to any approved field must invalidate the prior activation approval and disable the method until re-approved.

### P2 — Disable preserves encrypted account data and approval metadata

The disable action flips only `enabled=false`; it intentionally retains ciphertext and approval metadata. This can support re-enabling without re-entry, but it also means disable is not a data-erasure operation.

**Required before release:** explicitly document this retention behavior in Admin UI and operational policy. Add a separate audited “clear receiving account” operation that removes ciphertext and invalidates approval metadata; require confirmation and ensure it cannot delete payment/audit history. Never describe Disable as deleting the number.

### P2 — Rotation design must precede first real account entry

Current `v1:` ciphertext has no key ID and the function reads one environment secret. Replacing the secret would make existing encrypted account numbers unreadable.

**Required before release:** implement and test the versioned keyring lifecycle documented in `MANUAL_PAYMENT_ENCRYPTION_KEY_LIFECYCLE.md` before any real number is configured. No key generation or provisioning is part of this review.

## Safe behavior and non-goals

- Do not enable either provider based solely on an Admin checkbox or typed reference.
- Do not accept ordinary personal bKash/Nagad wallets for business collection without explicit provider permission.
- Do not add provider API credentials or payment gateway assumptions.
- Do not change Live settings, production database, secrets, deployment, or feature flags.
- Do not upload provider approval documents to public GitHub, source control, chat, or CI logs.
- No paid service is required for this review.

## Release decision

**NOT READY.** Keep both providers disabled. Before any activation, implement maker-checker approval and an audited clear-account operation, complete the versioned encryption key lifecycle, obtain and independently verify provider-issued permission, then pass disposable full-schema, Edge Function, browser, concurrency, restore, and independent security gates. Merge, live migration, deployment, account configuration, and activation each require separate explicit owner approval.
