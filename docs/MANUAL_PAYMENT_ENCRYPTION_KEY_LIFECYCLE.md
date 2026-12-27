# Manual Payment — Encryption Key Lifecycle (Draft)

Status: DRAFT IMPLEMENTATION + OPERATIONS DESIGN. The v2 keyring code and isolated tests are in the draft branch. No key has been generated, no secret has been provisioned, and no real receiving account ciphertext is known to exist. This document authorizes no live secret, database, or deployment change.

## Current draft implementation boundary

- `crypto.ts` now writes and reads only the `v2:<key-id>:<base64(iv || ciphertext || tag)>` envelope.
- The Edge Function reads `MANUAL_PAYMENT_KEYRING_JSON`, a JSON object with `activeKeyId` and a `keys` map of key IDs to base64-encoded 32-byte AES keys.
- Expected secret shape (illustrative only; never paste a real key into GitHub, chat, or CI):
  ```json
  {"activeKeyId":"2026-12","keys":{"2026-12":"<base64-encoded-32-byte-key>"}}
  ```
- New writes always use the active key ID. Decryption selects the exact key ID embedded in the ciphertext and fails closed for unknown IDs, malformed JSON, invalid base64, invalid key lengths, authentication failures, and unsupported versions.
- AES-GCM additional authenticated data binds the ciphertext to the v2 version and key ID, so changing the header cannot redirect decryption to another key.
- The parser bounds keyring size and key count, validates key IDs, and requires canonical base64. Tests cover fresh IVs, tampering, wrong/unknown keys, rotation with old decrypt keys retained, and retirement after zero references.
- No keyring secret has been generated or configured. No real receiving account is known to have been entered. No v1 compatibility reader is retained; before rollout, the owner must verify that no v1 ciphertext exists in any environment or backup that must remain readable.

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
- Current isolated unit tests prove old ciphertext remains decryptable while its key is retained, new writes use the active key ID, and decryption fails after the old key is removed. They do **not** implement or prove a database re-encryption batch, retry idempotency, compare-and-swap behavior, zero-reference scans, or key retirement orchestration.
- A future rotation implementation must add isolated integration tests for bounded/resumable batches, idempotent retries, compare-and-swap protection against concurrent updates, complete row-reference scans, and retirement blocking while any row still references the old key.
- A separate recovery test must restore a disposable database snapshot and its matching keyring, then decrypt representative synthetic rows. This restore/recovery exercise has not yet been performed.
- No test prints keys, plaintext receiving numbers, or full ciphertext.

## Release gate

Key lifecycle design and isolated tests must pass independent security review before any real receiving number is configured. Actual secret provisioning, key rotation, deployment, database migration, provider configuration, and payment activation each require separate explicit owner approval. No paid service is required by this design.
