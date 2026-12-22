export type AccountDeletionFile = { bucket_id: string; object_path: string };

export class AccountDeletionLeaseLostError extends Error {
  constructor() {
    super("Deletion worker lease was lost");
    this.name = "AccountDeletionLeaseLostError";
  }
}

export type StorageRemove = (
  bucket: string,
  paths: string[],
) => Promise<{ error: { message?: string } | null }>;

/**
 * Remove every captured object path, stopping at the first Storage failure.
 * The caller must retain the captured metadata until this function succeeds;
 * a retry intentionally replays the complete list because a prior request may
 * have removed some objects before returning an error.
 */
export async function removeAccountStorageFiles(
  files: AccountDeletionFile[],
  remove: StorageRemove,
  ownsLease: () => boolean = () => true,
): Promise<void> {
  const byBucket = new Map<string, string[]>();
  for (const file of files) {
    const paths = byBucket.get(file.bucket_id) ?? [];
    paths.push(file.object_path);
    byBucket.set(file.bucket_id, paths);
  }

  for (const [bucket, paths] of byBucket) {
    if (!ownsLease()) throw new AccountDeletionLeaseLostError();
    if (!paths.length) continue;
    const result = await remove(bucket, paths);
    if (result.error) {
      throw new Error(result.error.message || "Private file cleanup failed");
    }
  }
}

export function isAlreadyAbsentAuthUserError(
  error: { status?: number; message?: string } | null | undefined,
): boolean {
  if (!error) return false;
  const message = (error.message ?? "").toLowerCase();
  return error.status === 404 ||
    message.includes("user not found") ||
    message.includes("already deleted");
}

type AuthUserLookup = {
  data?: { user?: { deleted_at?: string | null } | null } | null;
  error?: { status?: number; message?: string } | null;
};
type AuthOperation = { error?: { status?: number; message?: string } | null };

/** Idempotently soft-delete an Auth user, failing closed on ambiguous API errors. */
export async function ensureAuthUserSoftDeleted(
  getUserById: () => Promise<AuthUserLookup>,
  deleteUser: () => Promise<AuthOperation>,
  ownsLease: () => boolean = () => true,
): Promise<void> {
  const existing = await getUserById();
  if (existing.error) {
    if (isAlreadyAbsentAuthUserError(existing.error)) return;
    throw new Error("Could not verify Auth deletion state");
  }

  const user = existing.data?.user;
  if (!user) {
    throw new Error("Auth lookup returned no user without an explicit not-found response");
  }
  if (user.deleted_at) return;

  // The Auth lookup can take long enough for another worker to reclaim the
  // expired lease. Re-check immediately before the destructive Auth request.
  if (!ownsLease()) throw new AccountDeletionLeaseLostError();

  const removed = await deleteUser();
  if (removed.error && !isAlreadyAbsentAuthUserError(removed.error)) {
    throw new Error("Auth soft deletion must be retried");
  }
}
