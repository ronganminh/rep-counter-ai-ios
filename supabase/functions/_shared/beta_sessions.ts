// Beta sessions in R2 (L-D72): object keys and removing everything a user
// has there. Shared by beta-upload (action delete_all) and delete-account.
import type { R2Client } from "./r2.ts";

export const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

export const betaPrefix = (userId: string) => `beta/${userId}/`;
export const betaVideoKey = (userId: string, sessionId: string) =>
  `beta/${userId}/${sessionId}.mp4`;
export const betaSidecarKey = (userId: string, sessionId: string) =>
  `beta/${userId}/${sessionId}.json`;

export interface BetaUploadRow {
  id: string;
  object_key: string;
  upload_id: string | null;
  status: string;
}

/**
 * Aborts the user's unfinished multipart uploads ([rows] with status
 * uploading), then deletes every object under beta/<user>/. Returns the
 * session ids that had an object or a row. Throws (R2Error) on any failure,
 * so the caller can stop before deleting rows or the account.
 */
export async function deleteUserBetaObjects(
  r2: R2Client,
  userId: string,
  rows: BetaUploadRow[],
): Promise<Set<string>> {
  if (!UUID_RE.test(userId)) throw new Error("bad user id");
  const sessions = new Set<string>();
  for (const row of rows) {
    sessions.add(row.id);
    if (row.status === "uploading" && row.upload_id) {
      await r2.abortMultipartUpload(row.object_key, row.upload_id);
    }
  }
  const prefix = betaPrefix(userId);
  for (const obj of await r2.listObjects(prefix)) {
    // Only this user's folder, whatever the listing says.
    if (!obj.key.startsWith(prefix)) continue;
    await r2.deleteObject(obj.key);
    const id = obj.key.slice(prefix.length).replace(/\.[a-z0-9]+$/, "");
    sessions.add(id);
  }
  return sessions;
}
