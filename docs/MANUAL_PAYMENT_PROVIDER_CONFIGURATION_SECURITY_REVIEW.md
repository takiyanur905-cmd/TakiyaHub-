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

### P1 — Maker-checker records review only; provider activation remains blocked

The approval RPC previously enabled the provider immediately after a second Admin attestation. That was inconsistent with the independent-verification release requirement. The draft has been hardened so the RPC records the second Admin review and approved configuration metadata while explicitly keeping `enabled=false`. The Edge Function response and Admin UI now state that activation remains blocked. The customer methods path and payment-claim RPC still require `enabled=true`, so no customer can use the method.

The draft now stages an encrypted configuration request and requires a distinct active Admin to approve the exact provider, account type, recipient, encrypted-account fingerprint, and evidence reference. The requester cannot approve their own request. The approval RPC locks the provider row before the request row, rechecks the exact fingerprint, and records append-only audit events. Replacement requests invalidate pending requests and disable the provider.

**Remaining release blocker:** the second Admin's review remains an internal attestation. The system does not independently verify the document with bKash/Nagad or cryptographically validate an issuer-signed approval. There is deliberately no activation path in this draft. A future activation mechanism must be designed and separately reviewed only after provider-issued written permission is independently verified through a controlled owner process.

### P2 — Disable and clear have deliberately different retention behavior

The disable action flips only `enabled=false`; it retains the active encrypted number and approval metadata. Disable is not data erasure.

The separate audited Clear Receiving Account operation now removes the encrypted number from provider settings and all historical configuration-request rows, including superseded and approved rows. It preserves request fingerprints, reviewer/requester metadata, append-only audit events, and payment history. Replacing a configuration also clears prior request ciphertext and resets the current provider settings while the replacement waits for independent approval. The UI explains that backups may retain prior encrypted database snapshots under the backup retention policy.

**Operational boundary:** clearing live rows does not prove that all backups, exports, or external evidence stores have been purged. Backup expiry and restore access must follow a separately approved retention policy.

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

**NOT READY.** Keep both providers disabled. Before any activation, retain maker-checker review without activation, complete the versioned encryption key lifecycle, obtain and independently verify provider-issued permission, design a separate activation gate, then pass disposable full-schema, Edge Function, browser, concurrency, restore, and independent security gates. Merge, live migration, deployment, account configuration, and activation each require separate explicit owner approval.
