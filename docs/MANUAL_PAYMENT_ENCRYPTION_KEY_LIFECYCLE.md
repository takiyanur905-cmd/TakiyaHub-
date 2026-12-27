# Manual Payment — Encryption Key Lifecycle (Draft)

Status: DESIGN ONLY. No key has been generated, no secret has been provisioned, and no receiving account ciphertext is known to exist. This document authorizes no live secret, database, or deployment change.

## Current implementation boundary

- `crypto.ts` currently writes and reads the `v1:` envelope: 12-byte random AES-GCM IV followed by authenticated ciphertext/tag, encoded as base64.
- The current Edge Function reads one secret, `MANUAL_PAYMENT_ENCRYPTION_KEY`, containing base64-encoded 32 random bytes.
- There is no key identifier in v1 ciphertext. Replacing the single secret while any v1 ciphertext exists would make that data undecryptable.
- Therefore the current single-key format is acceptable only for the draft state with no configured receiving number. It is not an acceptable rotation design once ciphertext exists.

## Required envelope before first live configuration

Introduce a versioned envelope before any real receiving number is configured:

- New writes use `v2:<key-id>:<base64(iv || ciphertext || tag)>`.
- Key IDs are opaque, non-secret identifiers (for example, `2026-01`); never derive them from key material.
- AES-256-GCM uses a fresh cryptographically random 96-bit IV for every encryption. Never reuse an IV with the same key.
- The keyring is held only in Edge Function secrets. It maps key IDs to base64-encoded 32-byte keys and declares one active write key ID. No key bytes, keyring JSON, or account number may enter Git, SQL, logs, browser bundles, chat, or CI artifacts.
- Decryption selects the exact key ID embedded in the envelope. Unknown IDs, malformed envelopes, invalid lengths, authentication failures, and missing keys fail closed with a generic response.
- Do not silently fall back to a different key or treat failed decryption as plaintext.
- Keep strict parsing and size bounds for key IDs, base64 input, and decoded ciphertext.

The v1 reader may be retained only as a temporary compatibility path mapped to one explicitly named legacy key. Do not change that legacy key while any v1 rows remain. If the project chooses not to support legacy ciphertext, require a verified zero-row check before removing v1 support.

## Rotation runbook (future, gated)

1. Generate a new independent 32-byte key using a cryptographically secure generator in an owner-controlled secure environment. Never generate it in a browser, source file, SQL migration, GitHub Actions log, or chat.
2. Back up the current keyring securely outside GitHub and the database. Restrict access to the minimum operators; record the backup location and recovery owner without recording key material in this repository.
3. Add the new key to the Edge Function secret keyring while retaining every key ID still needed to decrypt existing rows. Keep the old key active for writes until the new key has been provisioned and read-tested.
4. Deploy only after separate explicit approval. Verify a canary encrypt/decrypt round trip with a synthetic non-account value in an isolated environment.
5. Switch the active write key ID to the new key. New ciphertext must carry the new key ID; existing ciphertext remains readable through its old key.
6. Re-encrypt old rows in bounded, resumable batches. For each row: read ciphertext and key ID, decrypt using its recorded key, encrypt with the active key and a fresh IV, then update only if the stored ciphertext still equals the value read (compare-and-swap). Never log plaintext or ciphertext.
7. Record only non-sensitive batch metadata: key IDs, row counts, success/failure counts, timestamps, and a run identifier. Failed rows remain untouched and block retirement.
8. Verify independently that no rows reference the old key ID, all expected rows decrypt with the new key, and a restore test can recover using the backed-up keyring.
9. Retain the old key, disabled for new writes, through the agreed recovery window. Destroy it only after the owner approves retirement and zero-reference + restore evidence is recorded.

## Recovery and incident handling

- Keep an encrypted, access-controlled backup of every key version required to decrypt retained ciphertext. Database backups without matching key backups are not sufficient.
- Test restoration in an isolated environment before relying on backups. Confirm both database snapshot and corresponding keyring versions.
- If a key is suspected compromised: stop new writes with it, preserve forensic metadata, provision a replacement key, rotate/re-encrypt using the runbook, review access logs, and follow the provider's incident process. Do not delete the suspected key until the recovery and evidence requirements are met.
- Never expose key material to support staff, reviewers, CI, client-side code, or this chat. Do not ask the user to paste secrets here.

## Required tests before release

- v2 round-trip for valid UTF-8 values; different encryptions of the same plaintext produce different IV/ciphertext.
- Wrong key, unknown key ID, tampered IV/ciphertext/tag, truncated envelope, invalid base64, invalid UTF-8, unsupported version, and missing key all fail closed.
- v1 compatibility tests, if retained, prove it uses only the designated legacy key.
- Rotation tests prove old ciphertext decrypts before re-encryption, new writes use only the active key ID, batch retry is idempotent, compare-and-swap prevents overwriting concurrent changes, and old-key retirement is blocked while any row still references it.
- Recovery test restores a disposable database snapshot and the matching keyring, then decrypts representative synthetic rows.
- No test prints keys, plaintext receiving numbers, or full ciphertext.

## Release gate

Key lifecycle design and isolated tests must pass independent security review before any real receiving number is configured. Actual secret provisioning, key rotation, deployment, database migration, provider configuration, and payment activation each require separate explicit owner approval. No paid service is required by this design.
