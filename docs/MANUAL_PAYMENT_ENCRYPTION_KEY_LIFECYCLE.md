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

## Draft rotation engine (isolated adapter only)

- `supabase/functions/manual-payment/rotation.ts` adds a database-agnostic, bounded batch coordinator. It accepts a `RotationStore` adapter; it does not create a Supabase client, call a database, read environment secrets, or perform network I/O.
- Each batch is limited to 1–100 rows (default 25). The adapter supplies a page and cursor. Old-key ciphertext is decrypted in memory and immediately re-encrypted with the active key; plaintext is never returned in the batch result or logged.
- Updates use an adapter-provided compare-and-swap contract: replace only when the stored ciphertext still equals the value read. Conflicts and failures are counted separately and must block key retirement.
- Re-running a page skips rows already using the active key. Malformed envelopes and unavailable old keys fail closed without mutating the row.
- `inspectKeyRetirement` reports a reference count only. It does not delete or retire keys. A zero-reference result is not sufficient by itself: callers must prevent concurrent old-key writes and complete restore/recovery checks before any owner-approved retirement.
- `rotation.test.ts` contains six in-memory adapter tests for bounded batch limits, successful re-encryption, idempotent retry, concurrent-write compare-and-swap protection, malformed/unknown-key fail-closed behavior, and zero-reference inspection. These tests use synthetic keys and values only.
- The Manual Payment workflow now type-checks the rotation module and runs both crypto and rotation unit tests. On code commit `aa6eb77`, the Edge job passed all 14 tests (8 crypto + 6 rotation) and the disposable PostgreSQL Manual Payment job passed. This validates the coordinator against an in-memory adapter, **not** a real Supabase/database adapter.
- Still not implemented or tested: a production database adapter, durable cursor/checkpoint storage, an end-to-end bounded migration over database rows, full-table reference scan, coordinated write freeze, database snapshot/keyring restore, and actual old-key retirement. No real key, account ciphertext, or database row was touched.

## Disposable PostgreSQL adapter and paired restore integration (new draft test)

- `rotation.postgres.integration.ts` implements the `RotationStore` contract using a real PostgreSQL connection via the pinned `postgres` npm driver. It uses a dedicated test schema and synthetic ciphertext rows only.
- The integration exercises keyset pagination with a strict page bound, conditional SQL compare-and-swap, an actual concurrent row change between page read and update, conflict reporting, retry via a complete rescan, and a complete key-ID reference count.
- It creates a custom-format `pg_dump` of the isolated schema, restores it into a separate disposable database, then verifies the restored encrypted rows decrypt with the matching synthetic keyring and fail with a wrong or missing keyring. The synthetic keyring is written only to the CI runner's temporary directory and is not committed or used as a real secret.
- The Manual Payment workflow runs this integration only in its PostgreSQL 16 service container after installing the PostgreSQL client. No hosted Supabase project, production database, account ciphertext, real key, or paid service is involved.
- First integration attempt on `8ad8bc318969c0609c57ca8a3e5872866679cf31` exposed that the simulated concurrent write happened before page read. The fixture was corrected in `fa614c9f7e8b9ea1561529d26b87d8ad97a0b9df` to inject the write after PostgreSQL returns the page and before CAS; that run then exposed an incorrect test expectation for the bounded-page continuation cursor (the third look-ahead row correctly means the second page is not complete). The expected cursor was corrected in `6429010a9241b98cfaee3b468e64365b7daa4751`; the next run confirmed the CAS conflict and cursor behavior but showed that the full-rescan count should be one (the concurrently written row already used the active key), not two. That expected count was corrected in `859ffec511208b372b53d7ad77f63c4a4f858188`. On the latest commit, the Edge type-check and existing 14 crypto/rotation unit tests passed; the PostgreSQL adapter and backup/restore rerun is queued/in progress and not yet confirmed.
- This test proves the adapter against a disposable PostgreSQL table, not against the hosted Supabase REST client or a live production schema. Durable operational checkpoint persistence, coordinated write freeze, backup retention policy, restore drills for real infrastructure, and key retirement remain separate release blockers.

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
