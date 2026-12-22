import {
  AccountDeletionLeaseLostError,
  ensureAuthUserSoftDeleted,
  isAlreadyAbsentAuthUserError,
  removeAccountStorageFiles,
} from "./cleanup.ts";

Deno.test("Storage partial failure stops cleanup and retry replays all captured paths", async () => {
  const files = [
    { bucket_id: "private-a", object_path: "seller-a/one.pdf" },
    { bucket_id: "private-b", object_path: "seller-a/two.pdf" },
  ];
  const calls: string[] = [];
  let firstAttempt = true;

  const remove = async (bucket: string, paths: string[]) => {
    calls.push(`${bucket}:${paths.join(",")}`);
    if (bucket === "private-b" && firstAttempt) {
      firstAttempt = false;
      return { error: { message: "simulated Storage outage" } };
    }
    return { error: null };
  };

  let failed = false;
  try {
    await removeAccountStorageFiles(files, remove);
  } catch {
    failed = true;
  }
  if (!failed) throw new Error("Expected first attempt to fail");
  if (calls.join("|") !== "private-a:seller-a/one.pdf|private-b:seller-a/two.pdf") {
    throw new Error(`Unexpected first-attempt calls: ${calls.join("|")}`);
  }

  await removeAccountStorageFiles(files, remove);
  if (calls.join("|") !== [
    "private-a:seller-a/one.pdf",
    "private-b:seller-a/two.pdf",
    "private-a:seller-a/one.pdf",
    "private-b:seller-a/two.pdf",
  ].join("|")) {
    throw new Error("Retry did not replay the complete captured object list");
  }
});

Deno.test("Auth deletion treats only explicit missing-user responses as idempotent", () => {
  const cases = [
    [{ status: 404, message: "not found" }, true],
    [{ status: 400, message: "User not found" }, true],
    [{ status: 400, message: "Already deleted" }, true],
    [{ status: 500, message: "Internal server error" }, false],
    [{ status: 401, message: "Invalid service role" }, false],
    [null, false],
  ] as const;

  for (const [error, expected] of cases) {
    if (isAlreadyAbsentAuthUserError(error) !== expected) {
      throw new Error(`Unexpected classification for ${JSON.stringify(error)}`);
    }
  }
});

Deno.test("Storage cleanup stops before the next bucket when the worker lease is lost", async () => {
  const files = [
    { bucket_id: "private-a", object_path: "seller-a/one.pdf" },
    { bucket_id: "private-b", object_path: "seller-a/two.pdf" },
  ];
  const calls: string[] = [];
  let leaseOwned = true;

  let leaseError: unknown;
  try {
    await removeAccountStorageFiles(files, async (bucket, paths) => {
      calls.push(`${bucket}:${paths.join(",")}`);
      leaseOwned = false;
      return { error: null };
    }, () => leaseOwned);
  } catch (error) {
    leaseError = error;
  }

  if (!(leaseError instanceof AccountDeletionLeaseLostError)) {
    throw new Error("Expected explicit lost-lease result");
  }
  if (calls.join("|") !== "private-a:seller-a/one.pdf") {
    throw new Error(`Cleanup continued after lease loss: ${calls.join("|")}`);
  }
});

Deno.test("Auth lookup failure fails closed and never attempts deletion", async () => {
  let deleteCalls = 0;
  let failed = false;
  try {
    await ensureAuthUserSoftDeleted(
      async () => ({ data: null, error: { status: 500, message: "Auth unavailable" } }),
      async () => { deleteCalls++; return { error: null }; },
    );
  } catch { failed = true; }
  if (!failed || deleteCalls !== 0) throw new Error("Auth lookup failure did not fail closed");
});

Deno.test("Auth deletion failure remains retryable; already absent user is idempotent", async () => {
  let deleteCalls = 0;
  let failed = false;
  try {
    await ensureAuthUserSoftDeleted(
      async () => ({ data: { user: { deleted_at: null } }, error: null }),
      async () => { deleteCalls++; return { error: { status: 503, message: "Auth outage" } }; },
    );
  } catch { failed = true; }
  if (!failed || deleteCalls !== 1) throw new Error("Auth deletion failure was not surfaced");

  await ensureAuthUserSoftDeleted(
    async () => ({ data: null, error: { status: 404, message: "User not found" } }),
    async () => { throw new Error("Delete must not run for an absent user"); },
  );
});

Deno.test("Previously soft-deleted Auth user does not receive a second delete call", async () => {
  let deleteCalls = 0;
  await ensureAuthUserSoftDeleted(
    async () => ({ data: { user: { deleted_at: "2026-12-22T00:00:00Z" } }, error: null }),
    async () => { deleteCalls++; return { error: null }; },
  );
  if (deleteCalls !== 0) throw new Error("Already soft-deleted Auth user was deleted again");
});


Deno.test("Auth lookup that outlives the lease cannot trigger destructive deletion", async () => {
  let leaseOwned = true;
  let deleteCalls = 0;
  let leaseError: unknown;

  try {
    await ensureAuthUserSoftDeleted(
      async () => {
        // Simulate the heartbeat detecting lease loss while Auth lookup is pending.
        leaseOwned = false;
        return { data: { user: { deleted_at: null } }, error: null };
      },
      async () => {
        deleteCalls++;
        return { error: null };
      },
      () => leaseOwned,
    );
  } catch (error) {
    leaseError = error;
  }

  if (!(leaseError instanceof AccountDeletionLeaseLostError)) {
    throw new Error("Expected Auth cleanup to stop after lease loss during lookup");
  }
  if (deleteCalls !== 0) {
    throw new Error("Auth deletion ran after the worker lost its lease");
  }
});


Deno.test("Empty successful Auth lookup is ambiguous and cannot finalize deletion", async () => {
  let deleteCalls = 0;
  let failed = false;
  try {
    await ensureAuthUserSoftDeleted(
      async () => ({ data: null, error: null }),
      async () => { deleteCalls++; return { error: null }; },
    );
  } catch { failed = true; }
  if (!failed || deleteCalls !== 0) {
    throw new Error("Empty Auth lookup was treated as an absent user");
  }
});
