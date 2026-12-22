export type AccountDeletionFile = { bucket_id: string; object_path: string };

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
): Promise<void> {
  const byBucket = new Map<string, string[]>();
  for (const file of files) {
    const paths = byBucket.get(file.bucket_id) ?? [];
    paths.push(file.object_path);
    byBucket.set(file.bucket_id, paths);
  }

  for (const [bucket, paths] of byBucket) {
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
