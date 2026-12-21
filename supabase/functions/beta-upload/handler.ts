// beta-upload (PM 2026-12-20, L-D72). Staging only.
//
// Hands out presigned multipart upload URLs for a whole beta workout video
// to Cloudflare R2 (bucket repcoach-beta-sessions), keyed
// beta/<user_id>/<session_id>.mp4, plus a sidecar JSON next to it. Contract:
// supabase/contracts/beta_sessions.json. Pure request handling with injected
// dependencies (handler_test.ts); index.ts wires Supabase and R2.
//
// Gate: only on a project in ALLOWED_PROJECT_REFS, and start / resume /
// complete only while BETA_UPLOAD_ENABLED is "true". Production is never in
// the list, so it refuses every request even if someone sets the flag there.
// abort and delete_all keep working on staging with the flag off, so a
// tester can always remove their videos.
//
// Free-tier guard: beta_session_reserve (SQL) refuses a session when the
// bucket total would pass 7 GiB (507 storage_full) or the user already has 3
// sessions in 24 hours (429 daily_limit). There is no per-session size limit.
//
// Logs: one JSON line per request (action, status, error name); never the
// token, keys, upload ids, URLs or the R2 secrets.
import {
  betaSidecarKey,
  betaVideoKey,
  deleteUserBetaObjects,
  UUID_RE,
} from "../_shared/beta_sessions.ts";
import { type R2Client, R2Error } from "../_shared/r2.ts";

// The only Supabase projects where this function does anything: staging.
// Production must never accept beta uploads; do not add its ref here.
// Kept equal to allowed_project_refs in the contract (handler_test.ts).
export const ALLOWED_PROJECT_REFS = ["rvysencgtomkzwgdjaqh"] as const;

export const PART_SIZE = 16 * 1024 * 1024;
export const MAX_PARTS = 10_000;
export const MAX_URLS_PER_CALL = 100;
// Part URLs wait in the OS upload queue (Wi-Fi + charging, possibly
// overnight), so they live as long as SigV4 allows: 7 days, the same as the
// bucket's rule that aborts unfinished multipart uploads.
export const URL_EXPIRES_IN = 604_800;
export const NEAR_FULL_BYTES = 6 * 1024 * 1024 * 1024;
export const GLOBAL_CAP_BYTES = 7 * 1024 * 1024 * 1024;
export const MAX_SIDECAR_BYTES = 8_192;
const MAX_BODY_BYTES = 256 * 1024;
const EXERCISE_RE = /^[a-z0-9_]{1,40}$/;

export interface BetaSessionRow {
  id: string;
  user_id: string;
  object_key: string;
  exercise_id: string;
  bytes: number;
  part_size: number;
  status: "uploading" | "complete";
  upload_id: string | null;
  sidecar: Record<string, unknown>;
  created_at: string;
  completed_at: string | null;
}

export type ReserveResult = Omit<BetaSessionRow, "user_id"> & {
  existing: boolean;
  total_bytes: number;
};

/** A database error with its SQLSTATE (see the migration's error list). */
export class DbError extends Error {
  constructor(readonly code: string) {
    super(`db error ${code}`);
  }
}

export interface BetaUploadDeps {
  getUserId(jwt: string): Promise<string | null>;
  /** BETA_UPLOAD_ENABLED === "true". */
  enabled: boolean;
  /** SUPABASE_URL; its first host label is the project ref. */
  supabaseUrl: string;
  /** null when the R2 secrets are not set. */
  r2: R2Client | null;
  db: {
    reserve(p: {
      userId: string;
      id: string;
      exerciseId: string;
      bytes: number;
      partSize: number;
      sidecar: Record<string, unknown>;
    }): Promise<ReserveResult>;
    /** Bytes counted against the cap (beta_sessions_usage). */
    usage(): Promise<number>;
    get(id: string): Promise<BetaSessionRow | null>;
    update(
      id: string,
      fields: Partial<
        Pick<BetaSessionRow, "upload_id" | "status" | "completed_at">
      >,
    ): Promise<void>;
    remove(id: string): Promise<void>;
    listForUser(userId: string): Promise<BetaSessionRow[]>;
    removeAllForUser(userId: string): Promise<void>;
  };
  now?(): Date;
  /**
   * Whether this user may start a new beta session (L-D73: an admin can
   * turn it off per account; app_metadata.repcoach_beta_upload = false).
   * Absent = everyone may. Only start is gated: resume, complete, abort and
   * delete_all keep working so nothing is left half uploaded.
   */
  betaAllowed?(userId: string): Promise<boolean>;
  log?(event: string, fields?: Record<string, unknown>): void;
}

const ERROR_STATUS = {
  unauthorized: 401,
  beta_disabled: 403,
  not_found: 404,
  method_not_allowed: 405,
  exists: 409,
  size_mismatch: 422,
  daily_limit: 429,
  storage_full: 507,
  invalid_request: 400,
  r2_error: 502,
  server_error: 500,
} as const;
type ErrorName = keyof typeof ERROR_STATUS;

// SQLSTATEs raised by beta_session_reserve.
const SQL_ERRORS: Record<string, ErrorName> = {
  BS409: "exists",
  BS429: "daily_limit",
  BS507: "storage_full",
  "22023": "invalid_request",
};

class Fail extends Error {
  constructor(readonly error: ErrorName, readonly status?: number) {
    super(error);
  }
}

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });

/** The project ref of a hosted project URL (<ref>.supabase.co), else null. */
export function projectRef(supabaseUrl: string): string | null {
  try {
    const m = /^([a-z0-9]{20})\.supabase\.co$/.exec(
      new URL(supabaseUrl).hostname,
    );
    return m ? m[1] : null;
  } catch {
    return null;
  }
}

/** 16 MiB, raised in 16 MiB steps until bytes fit in 10000 parts. */
export function partSizeFor(bytes: number): number {
  return Math.max(1, Math.ceil(bytes / (PART_SIZE * MAX_PARTS))) * PART_SIZE;
}

const isObject = (v: unknown): v is Record<string, unknown> =>
  typeof v === "object" && v !== null && !Array.isArray(v);

function sessionId(body: Record<string, unknown>): string {
  const raw = body.session_id;
  if (typeof raw !== "string") throw new Fail("invalid_request");
  const id = raw.toLowerCase();
  if (!UUID_RE.test(id)) throw new Fail("invalid_request");
  return id;
}

export async function handleBetaUpload(
  req: Request,
  deps: BetaUploadDeps,
): Promise<Response> {
  const log = deps.log ?? (() => {});
  let action = "?";
  const done = (status: number, body: unknown, error?: string) => {
    log("beta_upload", { action, status, ...(error ? { error } : {}) });
    return json(status, body);
  };
  const failWith = (name: ErrorName, status?: number) =>
    done(status ?? ERROR_STATUS[name], { error: name }, name);

  if (req.method !== "POST") return failWith("method_not_allowed");

  const ref = projectRef(deps.supabaseUrl);
  if (!ref || !(ALLOWED_PROJECT_REFS as readonly string[]).includes(ref)) {
    return failWith("beta_disabled");
  }

  const match = /^Bearer\s+(.+)$/i.exec(req.headers.get("authorization") ?? "");
  if (!match) return failWith("unauthorized");

  let body: Record<string, unknown>;
  try {
    const text = await req.text();
    if (text.length > MAX_BODY_BYTES) throw new Error("too big");
    const parsed = JSON.parse(text);
    if (!isObject(parsed)) throw new Error("not an object");
    body = parsed;
  } catch {
    return failWith("invalid_request");
  }
  const known = ["start", "resume", "complete", "abort", "delete_all"];
  if (typeof body.action !== "string" || !known.includes(body.action)) {
    return failWith("invalid_request");
  }
  action = body.action;

  let userId: string | null;
  try {
    userId = await deps.getUserId(match[1].trim());
  } catch {
    userId = null;
  }
  if (!userId) return failWith("unauthorized");

  const uploading = ["start", "resume", "complete"].includes(action);
  if (uploading && !deps.enabled) return failWith("beta_disabled");
  // Staging without the R2 secrets: same error name, 503 (contract).
  if (!deps.r2) return failWith("beta_disabled", 503);
  if (action === "start" && deps.betaAllowed) {
    let allowed = false;
    try {
      allowed = await deps.betaAllowed(userId);
    } catch {
      return failWith("server_error");
    }
    if (!allowed) return failWith("beta_disabled");
  }

  const ctx: Ctx = {
    deps,
    r2: deps.r2,
    userId: userId.toLowerCase(),
    now: deps.now ?? (() => new Date()),
    log,
  };
  try {
    switch (action) {
      case "start":
        return done(200, await start(ctx, body));
      case "resume":
        return done(200, await resume(ctx, sessionId(body), afterPart(body)));
      case "complete":
        return done(200, await complete(ctx, body));
      case "abort":
        return done(200, await abort(ctx, sessionId(body)));
      default:
        return done(200, await deleteAll(ctx));
    }
  } catch (e) {
    if (e instanceof Fail) return failWith(e.error, e.status);
    if (e instanceof R2Error) {
      log("beta_upload_r2_error", { op: e.op, status: e.status, code: e.code });
      return failWith("r2_error");
    }
    if (e instanceof DbError && SQL_ERRORS[e.code]) {
      return failWith(SQL_ERRORS[e.code]);
    }
    log("beta_upload_server_error", {
      code: e instanceof DbError ? e.code : null,
    });
    return failWith("server_error");
  }
}

interface Ctx {
  deps: BetaUploadDeps;
  r2: R2Client;
  userId: string;
  now(): Date;
  log(event: string, fields?: Record<string, unknown>): void;
}

async function start(ctx: Ctx, body: Record<string, unknown>) {
  const id = sessionId(body);
  const bytes = body.bytes;
  if (typeof bytes !== "number" || !Number.isSafeInteger(bytes) || bytes < 1) {
    throw new Fail("invalid_request");
  }
  if (
    typeof body.exercise_id !== "string" || !EXERCISE_RE.test(body.exercise_id)
  ) {
    throw new Fail("invalid_request");
  }
  const sidecar = body.sidecar ?? {};
  if (
    !isObject(sidecar) ||
    new TextEncoder().encode(JSON.stringify(sidecar)).length >
      MAX_SIDECAR_BYTES
  ) {
    throw new Fail("invalid_request");
  }

  const res = await ctx.deps.db.reserve({
    userId: ctx.userId,
    id,
    exerciseId: body.exercise_id,
    bytes,
    partSize: partSizeFor(bytes),
    sidecar,
  });
  if (res.existing) {
    // A retried start: same session, same size → carry on as resume.
    if (Number(res.bytes) !== bytes) throw new Fail("exists");
    return resume(ctx, id);
  }

  const row: BetaSessionRow = { ...res, user_id: ctx.userId };
  try {
    row.upload_id = await ctx.r2.createMultipartUpload(
      row.object_key,
      "video/mp4",
    );
  } catch (e) {
    // Do not keep a reservation R2 never started: it would count against
    // the daily limit and the cap.
    await ctx.deps.db.remove(id);
    throw e;
  }
  await ctx.deps.db.update(id, { upload_id: row.upload_id });
  return partsResponse(ctx, row, [], Number(res.total_bytes));
}

async function ownRow(ctx: Ctx, id: string): Promise<BetaSessionRow> {
  const row = await ctx.deps.db.get(id);
  if (!row || row.user_id.toLowerCase() !== ctx.userId) {
    throw new Fail("not_found");
  }
  return row;
}

/** Optional `after_part`: list missing parts after this number (the next
 * batch while earlier parts are still queued on the phone). */
function afterPart(body: Record<string, unknown>): number {
  const v = body.after_part;
  if (v === undefined || v === null) return 0;
  if (typeof v !== "number" || !Number.isInteger(v) || v < 0) {
    throw new Fail("invalid_request");
  }
  return v;
}

async function resume(ctx: Ctx, id: string, after = 0) {
  const row = await ownRow(ctx, id);
  if (row.status === "complete") throw new Fail("exists");
  let done: { n: number; etag: string; size: number }[] = [];
  if (!row.upload_id) {
    row.upload_id = await ctx.r2.createMultipartUpload(
      row.object_key,
      "video/mp4",
    );
    await ctx.deps.db.update(id, { upload_id: row.upload_id });
  } else {
    const parts = await ctx.r2.listParts(row.object_key, row.upload_id);
    if (parts === null) {
      // The upload expired or was aborted in R2: the session is gone.
      await ctx.deps.db.remove(id);
      throw new Fail("not_found");
    }
    done = parts;
  }
  return partsResponse(ctx, row, done, await ctx.deps.db.usage(), after);
}

const partCount = (row: BetaSessionRow) =>
  Math.ceil(Number(row.bytes) / row.part_size);

const partBytes = (row: BetaSessionRow, n: number) =>
  n < partCount(row)
    ? row.part_size
    : Number(row.bytes) - (partCount(row) - 1) * row.part_size;

async function partsResponse(
  ctx: Ctx,
  row: BetaSessionRow,
  uploaded: { n: number; etag: string; size: number }[],
  totalBytes: number,
  after = 0,
) {
  const count = partCount(row);
  // A part with the wrong size is uploaded again (the new PUT replaces it).
  const done = uploaded
    .filter((p) => p.n >= 1 && p.n <= count && p.size === partBytes(row, p.n))
    .map((p) => ({ n: p.n, etag: p.etag }));
  const have = new Set(done.map((p) => p.n));
  const missing: number[] = [];
  for (let n = 1; n <= count; n++) if (!have.has(n)) missing.push(n);
  const later = missing.filter((n) => n > after);
  const batch = later.slice(0, MAX_URLS_PER_CALL);
  const parts = [];
  for (const n of batch) {
    const size = partBytes(row, n);
    parts.push({
      n,
      size,
      url: await ctx.r2.presignUrl({
        method: "PUT",
        key: row.object_key,
        query: { partNumber: String(n), uploadId: row.upload_id! },
        expires: URL_EXPIRES_IN,
        signedHeaders: { "content-length": String(size) },
      }),
    });
  }
  const nearlyFull = totalBytes > NEAR_FULL_BYTES;
  if (nearlyFull) {
    // Owner alert: the beta bucket is close to the 7 GiB free-tier guard.
    ctx.log("beta_storage_nearly_full", {
      level: "warning",
      total_bytes: totalBytes,
      near_full_bytes: NEAR_FULL_BYTES,
      cap_bytes: GLOBAL_CAP_BYTES,
    });
  }
  return {
    upload_id: row.upload_id!,
    part_size: row.part_size,
    bytes: Number(row.bytes),
    parts,
    done,
    more: later.length > batch.length,
    storage_nearly_full: nearlyFull,
    expires_in: URL_EXPIRES_IN,
  };
}

async function complete(ctx: Ctx, body: Record<string, unknown>) {
  const id = sessionId(body);
  const raw = body.parts;
  if (!Array.isArray(raw) || raw.length === 0 || raw.length > MAX_PARTS) {
    throw new Fail("invalid_request");
  }
  const parts: { n: number; etag: string }[] = [];
  for (const p of raw) {
    if (
      !isObject(p) || !Number.isInteger(p.n) || (p.n as number) < 1 ||
      typeof p.etag !== "string" || p.etag.length < 1 || p.etag.length > 256
    ) {
      throw new Fail("invalid_request");
    }
    parts.push({ n: p.n as number, etag: p.etag });
  }

  const row = await ownRow(ctx, id);
  if (row.status === "complete") return { ok: true, bytes: Number(row.bytes) };
  const count = partCount(row);
  const ns = new Set(parts.map((p) => p.n));
  if (
    ns.size !== parts.length || parts.length !== count ||
    parts.some((p) => p.n > count)
  ) {
    throw new Fail("invalid_request");
  }
  if (!row.upload_id) throw new Fail("not_found");

  let result: "ok" | "gone";
  try {
    result = await ctx.r2.completeMultipartUpload(
      row.object_key,
      row.upload_id,
      parts,
    );
  } catch (e) {
    // InvalidPart, InvalidPartOrder, EntityTooSmall: the client's parts.
    if (e instanceof R2Error && e.status === 400) {
      throw new Fail("invalid_request");
    }
    throw e;
  }
  const size = await ctx.r2.headObject(row.object_key);
  if (result === "gone" && size === null) {
    await ctx.deps.db.remove(id);
    throw new Fail("not_found");
  }
  if (size !== Number(row.bytes)) {
    await ctx.r2.deleteObject(row.object_key);
    await ctx.deps.db.remove(id);
    throw new Fail("size_mismatch");
  }

  const completedAt = ctx.now().toISOString();
  const sidecar = {
    ...row.sidecar,
    session_id: row.id,
    exercise_id: row.exercise_id,
    bytes: Number(row.bytes),
    created_at: row.created_at,
    completed_at: completedAt,
  };
  await ctx.r2.putObject(
    betaSidecarKey(ctx.userId, row.id),
    JSON.stringify(sidecar),
    "application/json",
  );
  await ctx.deps.db.update(id, {
    status: "complete",
    completed_at: completedAt,
  });
  return { ok: true, bytes: Number(row.bytes) };
}

async function abort(ctx: Ctx, id: string) {
  const row = await ctx.deps.db.get(id);
  if (row && row.user_id.toLowerCase() !== ctx.userId) {
    throw new Fail("not_found");
  }
  if (row?.status === "uploading" && row.upload_id) {
    await ctx.r2.abortMultipartUpload(row.object_key, row.upload_id);
  }
  // The caller's own keys only; idempotent when nothing is there.
  await ctx.r2.deleteObject(betaVideoKey(ctx.userId, id));
  await ctx.r2.deleteObject(betaSidecarKey(ctx.userId, id));
  if (row) await ctx.deps.db.remove(id);
  return { ok: true };
}

async function deleteAll(ctx: Ctx) {
  const rows = await ctx.deps.db.listForUser(ctx.userId);
  const sessions = await deleteUserBetaObjects(ctx.r2, ctx.userId, rows);
  await ctx.deps.db.removeAllForUser(ctx.userId);
  return { deleted: sessions.size };
}
