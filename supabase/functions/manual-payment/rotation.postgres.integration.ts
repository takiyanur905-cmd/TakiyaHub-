import postgres from "npm:postgres@3.4.5";
import { assertEquals, assertRejects } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { decryptAccountNumber, encryptAccountNumber } from "./crypto.ts";
import { rotateCiphertextBatch, inspectKeyRetirement, type RotationPage, type RotationStore } from "./rotation.ts";

const databaseUrl = Deno.env.get("DATABASE_URL");
if (!databaseUrl) throw new Error("DATABASE_URL is required for the disposable PostgreSQL integration test");
const sql = postgres(databaseUrl, { max: 5, idle_timeout: 5 });
const schema = "manual_payment_rotation_it";
const dumpPath = "/tmp/manual-payment-rotation.dump";
const keyringPath = "/tmp/manual-payment-rotation-keyring.json";
const restoreDatabase = "manual_payment_rotation_restore";
const oldKey = btoa(String.fromCharCode(...new Uint8Array(32).fill(41)));
const newKey = btoa(String.fromCharCode(...new Uint8Array(32).fill(42)));
const oldKeyring = JSON.stringify({ activeKeyId: "old-test", keys: { "old-test": oldKey } });
const newKeyring = JSON.stringify({ activeKeyId: "new-test", keys: { "old-test": oldKey, "new-test": newKey } });
const wrongKeyring = JSON.stringify({ activeKeyId: "new-test", keys: { "new-test": btoa(String.fromCharCode(...new Uint8Array(32).fill(99))) } });

class PostgresRotationStore implements RotationStore {
  concurrentMutation: { id: string; ciphertext: string } | null = null;
  constructor(private readonly db: typeof sql) {}
  async listPage(afterId: string | null, limit: number): Promise<RotationPage> {
    const found = afterId === null
      ? await this.db`select id, ciphertext from ${this.db(schema)}.rotation_rows order by id limit ${limit + 1}`
      : await this.db`select id, ciphertext from ${this.db(schema)}.rotation_rows where id > ${afterId} order by id limit ${limit + 1}`;
    const hasMore = found.length > limit;
    const rows = found.slice(0, limit).map((row) => ({ id: String(row.id), ciphertext: String(row.ciphertext) }));
    // Inject a concurrent database write after SELECT has materialized the page
    // but before the coordinator performs its compare-and-swap update.
    if (this.concurrentMutation) {
      const mutation = this.concurrentMutation;
      this.concurrentMutation = null;
      await this.db`update ${this.db(schema)}.rotation_rows
        set ciphertext = ${mutation.ciphertext}, updated_at = now() where id = ${mutation.id}`;
    }
    return { rows, nextCursor: hasMore ? rows.at(-1)?.id ?? null : null };
  }
  async compareAndSwap(id: string, expectedCiphertext: string, replacementCiphertext: string): Promise<boolean> {
    const result = await this.db`update ${this.db(schema)}.rotation_rows
      set ciphertext = ${replacementCiphertext}, updated_at = now()
      where id = ${id} and ciphertext = ${expectedCiphertext}`;
    return result.count === 1;
  }
  async countKeyReferences(keyId: string): Promise<number> {
    const [row] = await this.db`select count(*)::int as total from ${this.db(schema)}.rotation_rows
      where split_part(ciphertext, ':', 1) = 'v2' and split_part(ciphertext, ':', 2) = ${keyId}`;
    return Number(row.total);
  }
}

async function run(command: string, args: string[]) {
  const result = await new Deno.Command(command, { args, stdout: "piped", stderr: "piped" }).output();
  if (!result.success) {
    const stderr = new TextDecoder().decode(result.stderr);
    throw new Error(`${command} failed (exit ${result.code}): ${stderr.slice(0, 2000)}`);
  }
}
function databaseUrlFor(name: string): string {
  const url = new URL(databaseUrl!);
  url.pathname = "/" + name;
  return url.toString();
}

try {
  await sql`drop schema if exists ${sql(schema)} cascade`;
  await sql`create schema ${sql(schema)}`;
  await sql`create table ${sql(schema)}.rotation_rows (
    id text primary key,
    ciphertext text not null,
    updated_at timestamptz not null default now()
  )`;

  const sample = [
    ["row-001", "01700000001"],
    ["row-002", "01700000002"],
    ["row-003", "01700000003"],
    ["row-004", "01700000004"],
    ["row-005", "01700000005"],
  ] as const;
  for (const [id, value] of sample) {
    const ciphertext = await encryptAccountNumber(value, oldKeyring);
    await sql`insert into ${sql(schema)}.rotation_rows (id, ciphertext) values (${id}, ${ciphertext})`;
  }
  const store = new PostgresRotationStore(sql);

  // First page proves stable keyset pagination and a hard row bound.
  const first = await rotateCiphertextBatch(store, newKeyring, null, 2);
  assertEquals(first.scanned, 2);
  assertEquals(first.rotated, 2);
  assertEquals(first.nextCursor, "row-002");
  assertEquals(first.complete, false);

  // Simulate a real concurrent writer between page read and compare-and-swap.
  const concurrentCiphertext = await encryptAccountNumber("01799999999", newKeyring);
  store.concurrentMutation = { id: "row-003", ciphertext: concurrentCiphertext };
  const second = await rotateCiphertextBatch(store, newKeyring, first.nextCursor, 2);
  assertEquals(second.scanned, 2);
  assertEquals(second.conflicts, 1);
  assertEquals(second.rotated, 1);
  assertEquals(second.nextCursor, "row-004");
  assertEquals(second.complete, false);

  // A conflict is not silently treated as completion: a full rescan retries it.
  let cursor: string | null = null;
  let totalRotated = 0;
  for (let page = 0; page < 10; page++) {
    const result = await rotateCiphertextBatch(store, newKeyring, cursor, 2);
    totalRotated += result.rotated;
    if (result.complete) break;
    cursor = result.nextCursor;
    if (page === 9) throw new Error("Rotation pagination did not terminate");
  }
  assertEquals(totalRotated, 1);
  assertEquals(await inspectKeyRetirement(store, "old-test"), {
    keyId: "old-test", remainingReferences: 0, zeroReferences: true,
  });

  const rows = await sql`select id, ciphertext from ${sql(schema)}.rotation_rows order by id`;
  assertEquals(rows.length, 5);
  for (const row of rows) {
    assertEquals(String(row.ciphertext).startsWith("v2:new-test:"), true);
    const plaintext = await decryptAccountNumber(String(row.ciphertext), newKeyring);
    assertEquals(typeof plaintext, "string");
  }
  await assertRejects(() => decryptAccountNumber(String(rows[0].ciphertext), wrongKeyring));
  await assertRejects(() => decryptAccountNumber(String(rows[0].ciphertext), undefined));

  // Back up the isolated schema and its matching synthetic keyring separately.
  await Deno.writeTextFile(keyringPath, newKeyring, { mode: 0o600 });
  await run("pg_dump", ["--format=custom", "--no-owner", "--no-acl", "--schema=" + schema, "--file=" + dumpPath, databaseUrl]);
  const admin = postgres(databaseUrl, { max: 1 });
  try {
    await admin`select pg_terminate_backend(pid) from pg_stat_activity where datname = ${restoreDatabase} and pid <> pg_backend_pid()`;
    await admin`drop database if exists ${admin(restoreDatabase)}`;
    await admin`create database ${admin(restoreDatabase)}`;
  } finally {
    await admin.end();
  }
  const restoreUrl = databaseUrlFor(restoreDatabase);
  await run("pg_restore", ["--no-owner", "--no-acl", "--dbname=" + restoreUrl, dumpPath]);

  const restored = postgres(restoreUrl, { max: 2 });
  try {
    const restoredRows = await restored`select id, ciphertext from ${restored(schema)}.rotation_rows order by id`;
    assertEquals(restoredRows.length, 5);
    const restoredKeyring = await Deno.readTextFile(keyringPath);
    for (const row of restoredRows) {
      const plaintext = await decryptAccountNumber(String(row.ciphertext), restoredKeyring);
      assertEquals(typeof plaintext, "string");
    }
    await assertRejects(() => decryptAccountNumber(String(restoredRows[0].ciphertext), wrongKeyring));
    await assertRejects(() => decryptAccountNumber(String(restoredRows[0].ciphertext), undefined));
  } finally {
    await restored.end();
  }
  console.log("PostgreSQL rotation adapter + keyset pagination + concurrent CAS + full key scan + database/keyring backup-restore passed");
} finally {
  await sql`drop schema if exists ${sql(schema)} cascade`;
  await sql.end();
}
