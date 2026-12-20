// purge-beta-clips (L-D72): deletes beta clips older than 30 days.
//
// Called once a day by the owner's pg_cron job with a dedicated token
// (BETA_CLIPS_PURGE_TOKEN), not a user JWT. Files go through the Storage
// API (deleting storage.objects rows in SQL would leave the files behind),
// then the beta_clips rows. Pure handler with injected dependencies, tested
// in handler_test.ts; index.ts wires Supabase.

export interface ExpiredClip {
  id: string | null;
  storage_path: string;
}

export interface PurgeDeps {
  /** The expected token; empty or missing disables the function. */
  token: string | undefined;
  /** public.beta_clips_expired(limit), oldest first. */
  listExpired(limit: number): Promise<ExpiredClip[]>;
  /** Removes files from the beta-clips bucket. */
  removeFiles(paths: string[]): Promise<void>;
  /** Deletes beta_clips rows by id. */
  deleteRows(ids: string[]): Promise<void>;
  log?(event: string, fields?: Record<string, unknown>): void;
}

export const BATCH = 500;
export const MAX_ROUNDS = 20;

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });

function sameToken(a: string, b: string): boolean {
  const x = new TextEncoder().encode(a), y = new TextEncoder().encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) {
    diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  }
  return diff === 0;
}

export async function handlePurge(
  req: Request,
  deps: PurgeDeps,
): Promise<Response> {
  const log = deps.log ?? (() => {});
  if (req.method !== "POST") return json(405, { error: "method_not_allowed" });
  const expected = deps.token ?? "";
  const match = /^Bearer\s+(.+)$/i.exec(req.headers.get("authorization") ?? "");
  if (!expected || !match || !sameToken(match[1], expected)) {
    return json(401, { error: "unauthorized" });
  }
  let files = 0, rows = 0;
  try {
    for (let round = 0; round < MAX_ROUNDS; round++) {
      const batch = await deps.listExpired(BATCH);
      if (batch.length === 0) break;
      await deps.removeFiles(batch.map((c) => c.storage_path));
      files += batch.length;
      const ids = batch.flatMap((c) => c.id === null ? [] : [c.id]);
      if (ids.length > 0) await deps.deleteRows(ids);
      rows += ids.length;
      if (batch.length < BATCH) break;
    }
  } catch (_) {
    log("purge_failed", { files, rows });
    return json(500, { error: "purge_failed", files, rows });
  }
  log("purged", { files, rows });
  return json(200, { files, rows });
}
