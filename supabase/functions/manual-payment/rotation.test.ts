import { assertEquals, assertRejects } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { encryptAccountNumber } from "./crypto.ts";
import {
  inspectKeyRetirement,
  rotateCiphertextBatch,
  type RotationCipherRow,
  type RotationPage,
  type RotationStore,
} from "./rotation.ts";

function key(value: number): string {
  return btoa(String.fromCharCode(...new Uint8Array(32).fill(value)));
}
const oldKeyring = JSON.stringify({ activeKeyId: "old-1", keys: { "old-1": key(7) } });
const rotatedKeyring = JSON.stringify({
  activeKeyId: "new-1",
  keys: { "old-1": key(7), "new-1": key(8) },
});

class MemoryRotationStore implements RotationStore {
  rows: RotationCipherRow[];
  conflictReplacements = new Map<string, string>();
  constructor(rows: RotationCipherRow[]) { this.rows = rows.map((row) => ({ ...row })); }
  async listPage(_afterId: string | null, limit: number): Promise<RotationPage> {
    const rows = this.rows.slice(0, limit).map((row) => ({ ...row }));
    return { rows, nextCursor: this.rows.length > limit ? rows.at(-1)?.id ?? null : null };
  }
  async compareAndSwap(id: string, expected: string, replacement: string): Promise<boolean> {
    const row = this.rows.find((item) => item.id === id);
    const concurrentReplacement = this.conflictReplacements.get(id);
    if (concurrentReplacement !== undefined) {
      if (row) row.ciphertext = concurrentReplacement;
      return false;
    }
    if (!row || row.ciphertext !== expected) return false;
    row.ciphertext = replacement;
    return true;
  }
  async countKeyReferences(keyId: string): Promise<number> {
    return this.rows.filter((row) => row.ciphertext.split(":")[1] === keyId).length;
  }
}

Deno.test("rotation batch re-encrypts old-key rows with the active key", async () => {
  const ciphertext = await encryptAccountNumber("01712345678", oldKeyring);
  const store = new MemoryRotationStore([{ id: "row-1", ciphertext }]);
  const result = await rotateCiphertextBatch(store, rotatedKeyring);
  assertEquals(result.scanned, 1);
  assertEquals(result.rotated, 1);
  assertEquals(result.failures, 0);
  assertEquals(store.rows[0].ciphertext.startsWith("v2:new-1:"), true);
  assertEquals(await store.countKeyReferences("old-1"), 0);
  assertEquals(await store.countKeyReferences("new-1"), 1);
});

Deno.test("retrying a completed page is idempotent and does not rewrite active-key rows", async () => {
  const ciphertext = await encryptAccountNumber("01812345678", oldKeyring);
  const store = new MemoryRotationStore([{ id: "row-1", ciphertext }]);
  const first = await rotateCiphertextBatch(store, rotatedKeyring);
  const afterFirst = store.rows[0].ciphertext;
  const retry = await rotateCiphertextBatch(store, rotatedKeyring);
  assertEquals(first.rotated, 1);
  assertEquals(retry.rotated, 0);
  assertEquals(retry.alreadyCurrent, 1);
  assertEquals(store.rows[0].ciphertext, afterFirst);
});

Deno.test("compare-and-swap conflict is reported and concurrent value is not overwritten", async () => {
  const ciphertext = await encryptAccountNumber("01912345678", oldKeyring);
  const concurrentValue = await encryptAccountNumber("01999999999", rotatedKeyring);
  const store = new MemoryRotationStore([{ id: "row-1", ciphertext }]);
  store.conflictReplacements.set("row-1", concurrentValue);
  const result = await rotateCiphertextBatch(store, rotatedKeyring);
  assertEquals(result.conflicts, 1);
  assertEquals(result.rotated, 0);
  assertEquals(store.rows[0].ciphertext, concurrentValue);
});

Deno.test("unknown old key and malformed envelopes fail closed without mutation", async () => {
  const ciphertext = await encryptAccountNumber("01512345678", oldKeyring);
  const store = new MemoryRotationStore([
    { id: "row-1", ciphertext },
    { id: "row-2", ciphertext: "v2:bad.key:not-base64" },
  ]);
  const result = await rotateCiphertextBatch(
    store,
    JSON.stringify({ activeKeyId: "new-1", keys: { "new-1": key(8) } }),
  );
  assertEquals(result.failures, 2);
  assertEquals(store.rows[0].ciphertext, ciphertext);
  assertEquals(store.rows[1].ciphertext, "v2:bad.key:not-base64");
});

Deno.test("rotation batch enforces bounded page sizes", async () => {
  const store = new MemoryRotationStore([]);
  await assertRejects(() => rotateCiphertextBatch(store, rotatedKeyring, null, 0));
  await assertRejects(() => rotateCiphertextBatch(store, rotatedKeyring, null, 101));
});

Deno.test("key retirement inspection reports remaining references without retiring keys", async () => {
  const ciphertext = await encryptAccountNumber("01412345678", oldKeyring);
  const store = new MemoryRotationStore([{ id: "row-1", ciphertext }]);
  assertEquals(await inspectKeyRetirement(store, "old-1"), {
    keyId: "old-1", remainingReferences: 1, zeroReferences: false,
  });
  assertEquals(await inspectKeyRetirement(store, "new-1"), {
    keyId: "new-1", remainingReferences: 0, zeroReferences: true,
  });
  assertEquals(store.rows[0].ciphertext, ciphertext);
});
