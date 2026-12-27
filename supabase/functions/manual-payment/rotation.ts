import { decryptAccountNumber, encryptAccountNumber } from "./crypto.ts";

export interface RotationCipherRow {
  id: string;
  ciphertext: string;
}

export interface RotationPage {
  rows: RotationCipherRow[];
  nextCursor: string | null;
}

/**
 * Storage adapter contract for an isolated or future hosted implementation.
 * compareAndSwap must update only when the stored ciphertext still equals
 * expectedCiphertext. This module deliberately contains no Supabase client,
 * credentials, network calls, or database-specific assumptions.
 */
export interface RotationStore {
  listPage(afterId: string | null, limit: number): Promise<RotationPage>;
  compareAndSwap(id: string, expectedCiphertext: string, replacementCiphertext: string): Promise<boolean>;
  countKeyReferences(keyId: string): Promise<number>;
}

export interface RotationBatchResult {
  scanned: number;
  rotated: number;
  alreadyCurrent: number;
  conflicts: number;
  failures: number;
  nextCursor: string | null;
  complete: boolean;
}

function activeKeyIdFromKeyring(keyringJson: string): string {
  let parsed: unknown;
  try {
    parsed = JSON.parse(keyringJson);
  } catch {
    throw new Error("Rotation keyring is invalid");
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    throw new Error("Rotation keyring is invalid");
  }
  const activeKeyId = (parsed as Record<string, unknown>).activeKeyId;
  if (typeof activeKeyId !== "string" || !/^[A-Za-z0-9_-]{1,64}$/.test(activeKeyId)) {
    throw new Error("Rotation active key ID is invalid");
  }
  return activeKeyId;
}

/**
 * Processes one bounded page. Re-running a page is safe: rows already written
 * with the active key are skipped, and compareAndSwap prevents overwriting a
 * concurrent change. The caller owns cursor persistence and must stop on any
 * failure/conflict before considering key retirement.
 */
export async function rotateCiphertextBatch(
  store: RotationStore,
  keyringJson: string,
  afterId: string | null = null,
  limit = 25,
): Promise<RotationBatchResult> {
  if (!Number.isInteger(limit) || limit < 1 || limit > 100) {
    throw new Error("Rotation batch limit must be between 1 and 100");
  }
  const activeKeyId = activeKeyIdFromKeyring(keyringJson);
  const page = await store.listPage(afterId, limit);
  if (page.rows.length > limit) throw new Error("Rotation store exceeded requested page limit");

  const result: RotationBatchResult = {
    scanned: page.rows.length,
    rotated: 0,
    alreadyCurrent: 0,
    conflicts: 0,
    failures: 0,
    nextCursor: page.nextCursor,
    complete: page.nextCursor === null,
  };

  for (const row of page.rows) {
    if (!row.id || typeof row.ciphertext !== "string") {
      result.failures++;
      continue;
    }
    const parts = row.ciphertext.split(":");
    if (parts.length !== 3 || parts[0] !== "v2" || !/^[A-Za-z0-9_-]{1,64}$/.test(parts[1])) {
      result.failures++;
      continue;
    }
    if (parts[1] === activeKeyId) {
      result.alreadyCurrent++;
      continue;
    }
    try {
      const plaintext = await decryptAccountNumber(row.ciphertext, keyringJson);
      const replacement = await encryptAccountNumber(plaintext, keyringJson);
      const updated = await store.compareAndSwap(row.id, row.ciphertext, replacement);
      if (updated) result.rotated++;
      else result.conflicts++;
    } catch {
      // Never return or log plaintext, key material, or ciphertext.
      result.failures++;
    }
  }
  return result;
}

/**
 * A zero-reference observation is necessary but not sufficient for retirement:
 * callers must also prevent concurrent writes using the old key and complete
 * restore/recovery checks before destroying key material.
 */
export async function inspectKeyRetirement(
  store: RotationStore,
  keyId: string,
): Promise<{ keyId: string; remainingReferences: number; zeroReferences: boolean }> {
  if (!/^[A-Za-z0-9_-]{1,64}$/.test(keyId)) throw new Error("Invalid key ID");
  const remainingReferences = await store.countKeyReferences(keyId);
  if (!Number.isSafeInteger(remainingReferences) || remainingReferences < 0) {
    throw new Error("Rotation store returned an invalid reference count");
  }
  return { keyId, remainingReferences, zeroReferences: remainingReferences === 0 };
}
