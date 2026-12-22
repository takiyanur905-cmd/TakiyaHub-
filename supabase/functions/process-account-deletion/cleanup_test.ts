import {
  AccountDeletionLeaseLostError,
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
