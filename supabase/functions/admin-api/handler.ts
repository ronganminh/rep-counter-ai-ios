// admin-api (PM 2026-12-21, L-D73): the only server behind /admin.
//
// Every request: POST JSON {action, ...} with the admin's own Supabase
// access token. The token must be valid (GoTrue), carry aal = "aal2" (MFA
// TOTP verified in this session) and belong to a row in admin_users. Only
// then does the function act with the service role. Contract:
// supabase/contracts/admin_api.json. Pure request handling with injected
// dependencies (handler_test.ts); index.ts wires Supabase, GoTrue and R2.
//
// Audit (admin_audit_log, append-only): every write and every view of AI
// content or of a beta video, before the action runs; if the audit row
// cannot be written nothing happens (500 audit_failed). Account creation is
// audited right after the account exists (its id is the target); if that
// audit row fails the new account is deleted again.
//
// Never logged or audited: tokens, passwords (generated ones are returned
// once in the response and nowhere else), AI content, video URLs, request
// bodies. Logs: one JSON line per request (action, status, error name).
//
// Limits per admin: 60 requests and 10 writes per minute, 20 new accounts
// per hour, 10 testers per batch.
import { decodeJwsPayloadUnverified } from "../_shared/jwt.ts";
import {
  type AccountDeletionSteps,
  runAccountDeletion,
} from "../_shared/account_deletion.ts";
import { UUID_RE } from "../_shared/beta_sessions.ts";
import {
  buildDemoDocs,
  type DemoDocs,
  demoSyncRows,
  localToday,
} from "../_shared/demo_seed.ts";
import type { R2Client } from "../_shared/r2.ts";

export const LIMITS = {
  requestsPerMinute: 60,
  writesPerMinute: 10,
  accountsPerHour: 20,
  testersPerBatch: 10,
} as const;
export const VIDEO_URL_EXPIRES_IN = 900;
export const DEFAULT_ADMIN_ORIGIN = "https://repcoach-ai.duckdns.org";
export const TESTER_DOMAIN = "repcoach-ai.duckdns.org";
export const TESTER_RE = /^tester([0-9]{1,6})@repcoach-ai\.duckdns\.org$/;
export const ACCOUNT_TYPES = ["user", "tester", "reviewer"] as const;
export type AccountType = typeof ACCOUNT_TYPES[number];
const MAX_BODY_BYTES = 16 * 1024;
const EMAIL_RE = /^[^\s@]{1,64}@[^\s@]{1,190}\.[^\s@]{2,63}$/;
const REQUEST_ID_RE = /^[A-Za-z0-9_.:-]{1,80}$/;
const FILTERS = ["", "tester", "reviewer", "beta", "banned", "admin"];

export const READ_ACTIONS = ["overview", "list_users", "user_detail"] as const;
export const WRITE_ACTIONS = [
  "view_ai_content",
  "video_url",
  "credits_add",
  "credits_set",
  "ban",
  "unban",
  "send_password_reset",
  "reset_tester",
  "delete_user",
  "create_user",
  "create_testers",
] as const;
type Action = typeof READ_ACTIONS[number] | typeof WRITE_ACTIONS[number];

export interface AuthUser {
  id: string;
  email: string | null;
  created_at?: string | null;
  last_sign_in_at?: string | null;
  banned_until?: string | null;
  app_metadata?: Record<string, unknown>;
  providers?: string[];
}

export interface NewAccount {
  email: string;
  appMetadata: Record<string, unknown>;
  userMetadata: Record<string, unknown>;
}

export interface AdminAuth {
  /** The user of an access token (GoTrue /user), or null when invalid. */
  verify(jwt: string): Promise<AuthUser | null>;
  getUser(userId: string): Promise<AuthUser | null>;
  setBanned(userId: string, banned: boolean): Promise<void>;
  sendPasswordReset(email: string): Promise<void>;
  /** Confirmed account with this password. Throws EmailTaken. */
  createWithPassword(a: NewAccount, password: string): Promise<{ id: string }>;
  /** GoTrue inviteUserByEmail. Throws EmailTaken. */
  invite(a: NewAccount): Promise<{ id: string }>;
}

export class EmailTaken extends Error {
  constructor() {
    super("email_taken");
  }
}

export interface AuditRow {
  admin_id: string;
  action: string;
  target_user_id: string | null;
  detail: Record<string, unknown>;
}

export interface AdminDb {
  isAdmin(userId: string): Promise<boolean>;
  rateHit(adminId: string, write: boolean): Promise<boolean>;
  createdLastHour(adminId: string): Promise<number>;
  audit(row: AuditRow): Promise<void>;
  overview(): Promise<unknown>;
  listUsers(p: {
    search: string;
    filter: string;
    limit: number;
    offset: number;
  }): Promise<unknown>;
  userDetail(userId: string): Promise<Record<string, unknown>>;
  /** The stored daily pick answer of that request, or null. */
  aiContent(userId: string, requestId: string): Promise<unknown | null>;
  betaSession(
    userId: string,
    sessionId: string,
  ): Promise<{ object_key: string; status: string } | null>;
  creditAdjust(userId: string, amount: number, set: boolean): Promise<number>;
  testerNumbers(): Promise<number[]>;
  seedHistory(
    userId: string,
    rows: ReturnType<typeof demoSyncRows>,
  ): Promise<void>;
}

export interface AdminDeps {
  auth: AdminAuth;
  db: AdminDb;
  deletion: AccountDeletionSteps;
  /** null when the R2 secrets are not set (no video links). */
  r2: R2Client | null;
  /** ADMIN_ORIGIN: the only origin allowed by CORS. */
  allowedOrigin: string;
  now?: () => Date;
  password?: () => string;
  log?(event: string, fields?: Record<string, unknown>): void;
}

export const ERROR_STATUS = {
  invalid_request: 400,
  invalid_type: 400,
  confirm_mismatch: 400,
  not_a_tester: 400,
  self_action: 400,
  unauthorized: 401,
  forbidden: 403,
  mfa_required: 403,
  origin_not_allowed: 403,
  not_found: 404,
  method_not_allowed: 405,
  email_taken: 409,
  not_ready: 409,
  rate_limited: 429,
  server_error: 500,
  audit_failed: 500,
  delete_failed: 500,
  video_unavailable: 503,
} as const;
type ErrorName = keyof typeof ERROR_STATUS;

class Fail extends Error {
  constructor(readonly error: ErrorName) {
    super(error);
  }
}

const isObject = (v: unknown): v is Record<string, unknown> =>
  typeof v === "object" && v !== null && !Array.isArray(v);

/** 20 characters, upper + lower + digit + symbol, crypto RNG (like
 * new_password in tool/seed_demo_accounts.py). */
export function strongPassword(): string {
  const pools = [
    "ABCDEFGHIJKLMNOPQRSTUVWXYZ",
    "abcdefghijklmnopqrstuvwxyz",
    "0123456789",
    "-_.!",
  ];
  const all = pools.join("");
  // Uniform integer in [0, n) without modulo bias.
  const randomInt = (n: number) => {
    const limit = 0x1_0000_0000 - (0x1_0000_0000 % n);
    const b = new Uint32Array(1);
    while (true) {
      crypto.getRandomValues(b);
      if (b[0] < limit) return b[0] % n;
    }
  };
  const pick = (s: string) => s[randomInt(s.length)];
  const chars = pools.map(pick);
  while (chars.length < 20) chars.push(pick(all));
  for (let i = chars.length - 1; i > 0; i--) {
    const j = randomInt(i + 1);
    [chars[i], chars[j]] = [chars[j], chars[i]];
  }
  return chars.join("");
}

function userId(body: Record<string, unknown>): string {
  const v = body.user_id;
  if (typeof v !== "string" || !UUID_RE.test(v)) {
    throw new Fail("invalid_request");
  }
  return v;
}

function intIn(v: unknown, min: number, max: number): number {
  if (typeof v !== "number" || !Number.isInteger(v) || v < min || v > max) {
    throw new Fail("invalid_request");
  }
  return v;
}

function optBool(v: unknown, fallback: boolean): boolean {
  if (v === undefined || v === null) return fallback;
  if (typeof v !== "boolean") throw new Fail("invalid_request");
  return v;
}

export async function handleAdmin(
  req: Request,
  deps: AdminDeps,
): Promise<Response> {
  const log = deps.log ?? (() => {});
  const origin = req.headers.get("origin");
  const cors: Record<string, string> = {
    "vary": "Origin",
    "cache-control": "no-store",
    "x-content-type-options": "nosniff",
  };
  if (origin === deps.allowedOrigin) {
    cors["access-control-allow-origin"] = origin;
    cors["access-control-allow-methods"] = "POST, OPTIONS";
    cors["access-control-allow-headers"] =
      "authorization, content-type, apikey, x-client-info";
    cors["access-control-max-age"] = "600";
  }
  let action = "?";
  const done = (status: number, body: unknown, error?: string) => {
    log("admin_api", { action, status, ...(error ? { error } : {}) });
    return new Response(JSON.stringify(body), {
      status,
      headers: { ...cors, "content-type": "application/json" },
    });
  };
  const failWith = (name: ErrorName) =>
    done(ERROR_STATUS[name], { error: name }, name);

  // A browser on another origin gets nothing (no CORS headers either).
  if (origin !== null && origin !== deps.allowedOrigin) {
    return failWith("origin_not_allowed");
  }
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: cors });
  }
  if (req.method !== "POST") return failWith("method_not_allowed");

  const match = /^Bearer\s+(\S+)$/i.exec(
    req.headers.get("authorization") ?? "",
  );
  if (!match) return failWith("unauthorized");
  const jwt = match[1];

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

  let caller: AuthUser | null;
  try {
    caller = await deps.auth.verify(jwt);
  } catch {
    caller = null;
  }
  if (!caller) return failWith("unauthorized");
  // GoTrue has just verified this token, so its claims can be read.
  const claims = decodeJwsPayloadUnverified(jwt);
  if (!claims || claims.sub !== caller.id) return failWith("unauthorized");
  if (claims.aal !== "aal2") return failWith("mfa_required");
  try {
    if (!(await deps.db.isAdmin(caller.id))) return failWith("forbidden");
  } catch {
    return failWith("server_error");
  }

  const known = [...READ_ACTIONS, ...WRITE_ACTIONS] as readonly string[];
  if (typeof body.action !== "string" || !known.includes(body.action)) {
    return failWith("invalid_request");
  }
  action = body.action;
  const isWrite = (WRITE_ACTIONS as readonly string[]).includes(action);
  try {
    if (!(await deps.db.rateHit(caller.id, isWrite))) {
      return failWith("rate_limited");
    }
  } catch {
    return failWith("server_error");
  }

  const ctx = new Ctx(deps, caller);
  try {
    return done(200, await ctx.run(action as Action, body));
  } catch (e) {
    if (e instanceof Fail) return failWith(e.error);
    log("admin_api_server_error", {
      action,
      name: e instanceof Error ? e.name : "unknown",
    });
    return failWith("server_error");
  }
}

class Ctx {
  constructor(readonly deps: AdminDeps, readonly caller: AuthUser) {}

  get now() {
    return (this.deps.now ?? (() => new Date()))();
  }

  /** Audit first; no row, no action. */
  async audit(
    action: string,
    target: string | null,
    detail: Record<string, unknown> = {},
  ) {
    try {
      await this.deps.db.audit({
        admin_id: this.caller.id,
        action,
        target_user_id: target,
        detail,
      });
    } catch {
      throw new Fail("audit_failed");
    }
  }

  async target(body: Record<string, unknown>): Promise<AuthUser> {
    const id = userId(body);
    const user = await this.deps.auth.getUser(id);
    if (!user) throw new Fail("not_found");
    return user;
  }

  notSelf(user: AuthUser) {
    if (user.id === this.caller.id) throw new Fail("self_action");
  }

  async run(action: Action, body: Record<string, unknown>): Promise<unknown> {
    const { db, auth } = this.deps;
    switch (action) {
      case "overview":
        return await db.overview();
      case "list_users": {
        const search = body.search ?? "";
        const filter = body.filter ?? "";
        if (
          typeof search !== "string" || search.length > 120 ||
          typeof filter !== "string" || !FILTERS.includes(filter)
        ) {
          throw new Fail("invalid_request");
        }
        return await db.listUsers({
          search,
          filter,
          limit: intIn(body.limit ?? 50, 1, 200),
          offset: intIn(body.offset ?? 0, 0, 1_000_000),
        });
      }
      case "user_detail": {
        const user = await this.target(body);
        return {
          user: publicUser(user),
          ...(await db.userDetail(user.id)),
        };
      }
      case "view_ai_content": {
        const user = await this.target(body);
        const requestId = body.request_id;
        if (typeof requestId !== "string" || !REQUEST_ID_RE.test(requestId)) {
          throw new Fail("invalid_request");
        }
        await this.audit("ai.view", user.id, { request_id: requestId });
        const content = await db.aiContent(user.id, requestId);
        if (content === null) throw new Fail("not_found");
        return { request_id: requestId, content };
      }
      case "video_url": {
        const user = await this.target(body);
        const sessionId = body.session_id;
        if (typeof sessionId !== "string" || !UUID_RE.test(sessionId)) {
          throw new Fail("invalid_request");
        }
        if (!this.deps.r2) throw new Fail("video_unavailable");
        const row = await db.betaSession(user.id, sessionId);
        if (!row) throw new Fail("not_found");
        if (row.status !== "complete") throw new Fail("not_ready");
        await this.audit("video.view", user.id, { session_id: sessionId });
        const url = await this.deps.r2.presignUrl({
          method: "GET",
          key: row.object_key,
          expires: VIDEO_URL_EXPIRES_IN,
        });
        return { url, expires_in: VIDEO_URL_EXPIRES_IN };
      }
      case "credits_add":
      case "credits_set": {
        const user = await this.target(body);
        const set = action === "credits_set";
        const amount = intIn(body.amount, set ? 0 : -1000, 1000);
        await this.audit(`credits.${set ? "set" : "add"}`, user.id, {
          amount,
        });
        try {
          return { balance: await db.creditAdjust(user.id, amount, set) };
        } catch (e) {
          if ((e as { code?: string }).code === "22023") {
            throw new Fail("invalid_request");
          }
          throw e;
        }
      }
      case "ban":
      case "unban": {
        const user = await this.target(body);
        this.notSelf(user);
        await this.audit(`user.${action}`, user.id);
        await auth.setBanned(user.id, action === "ban");
        return { user_id: user.id, banned: action === "ban" };
      }
      case "send_password_reset": {
        const user = await this.target(body);
        if (!user.email) throw new Fail("not_found");
        await this.audit("user.password_reset", user.id);
        await auth.sendPasswordReset(user.email);
        return { sent: true };
      }
      case "delete_user": {
        const user = await this.target(body);
        this.notSelf(user);
        const confirm = body.confirm_email;
        if (
          typeof confirm !== "string" || !user.email ||
          confirm.trim().toLowerCase() !== user.email.toLowerCase()
        ) {
          throw new Fail("confirm_mismatch");
        }
        await this.audit("user.delete", user.id);
        const r = await runAccountDeletion(this.deps.deletion, user.id);
        if (!r.ok) throw new Fail("delete_failed");
        return { deleted: true };
      }
      case "reset_tester": {
        const user = await this.target(body);
        this.notSelf(user);
        const email = user.email?.toLowerCase() ?? "";
        if (!TESTER_RE.test(email)) throw new Fail("not_a_tester");
        await this.quota(1);
        await this.audit("user.reset_tester", user.id);
        const r = await runAccountDeletion(this.deps.deletion, user.id);
        if (!r.ok) throw new Fail("delete_failed");
        const created = await this.create({
          email,
          type: "tester",
          betaUpload: user.app_metadata?.repcoach_beta_upload !== false,
          credits: null,
          sampleHistory: false,
          mode: "generated",
          replaces: user.id,
        });
        return created;
      }
      case "create_user": {
        const email = body.email;
        if (
          typeof email !== "string" || email.length > 254 ||
          !EMAIL_RE.test(email.trim())
        ) {
          throw new Fail("invalid_request");
        }
        const type = body.type ?? "user";
        if (
          typeof type !== "string" ||
          !(ACCOUNT_TYPES as readonly string[]).includes(type)
        ) {
          // "admin" included: admins are added only with SQL.
          throw new Fail("invalid_type");
        }
        const mode = body.password_mode ?? "generated";
        if (mode !== "invite" && mode !== "generated") {
          throw new Fail("invalid_request");
        }
        const credits = body.credits === undefined || body.credits === null
          ? null
          : intIn(body.credits, 0, 1000);
        await this.quota(1);
        return await this.create({
          email: email.trim().toLowerCase(),
          type: type as AccountType,
          betaUpload: optBool(body.beta_upload, true),
          credits,
          sampleHistory: optBool(body.sample_history, false),
          mode,
          replaces: null,
        });
      }
      case "create_testers": {
        const count = intIn(body.count, 1, LIMITS.testersPerBatch);
        const credits = body.credits === undefined || body.credits === null
          ? null
          : intIn(body.credits, 0, 1000);
        const betaUpload = optBool(body.beta_upload, true);
        const sampleHistory = optBool(body.sample_history, false);
        await this.quota(count);
        const taken = await db.testerNumbers();
        let next = taken.reduce((m, n) => Math.max(m, n), 0);
        const accounts = [];
        for (let i = 0; i < count; i++) {
          next += 1;
          accounts.push(
            await this.create({
              email: `tester${next}@${TESTER_DOMAIN}`,
              type: "tester",
              betaUpload,
              credits,
              sampleHistory,
              mode: "generated",
              replaces: null,
            }),
          );
        }
        return { accounts };
      }
    }
  }

  async quota(count: number) {
    const used = await this.deps.db.createdLastHour(this.caller.id);
    if (used + count > LIMITS.accountsPerHour) throw new Fail("rate_limited");
  }

  async create(o: {
    email: string;
    type: AccountType;
    betaUpload: boolean;
    credits: number | null;
    sampleHistory: boolean;
    mode: "invite" | "generated";
    replaces: string | null;
  }) {
    const { auth, db } = this.deps;
    const account: NewAccount = {
      email: o.email,
      appMetadata: {
        repcoach_account_type: o.type,
        repcoach_beta_upload: o.betaUpload,
      },
      userMetadata: o.type === "user" ? {} : {
        name: o.type === "tester" ? o.email.split("@")[0] : "App Review",
        repcoach_demo: true,
      },
    };
    let password: string | null = null;
    let created: { id: string };
    try {
      if (o.mode === "generated") {
        password = (this.deps.password ?? strongPassword)();
        created = await auth.createWithPassword(account, password);
      } else {
        created = await auth.invite(account);
      }
    } catch (e) {
      if (e instanceof EmailTaken) throw new Fail("email_taken");
      throw e;
    }
    // The audit row names the new account; without it the account goes.
    try {
      await db.audit({
        admin_id: this.caller.id,
        action: "user.create",
        target_user_id: created.id,
        detail: {
          type: o.type,
          mode: o.mode,
          beta_upload: o.betaUpload,
          sample_history: o.sampleHistory,
          credits: o.credits,
          ...(o.replaces ? { replaces: o.replaces } : {}),
        },
      });
    } catch {
      await runAccountDeletion(this.deps.deletion, created.id);
      throw new Fail("audit_failed");
    }
    if (o.credits !== null) {
      await db.creditAdjust(created.id, o.credits, true);
    }
    if (o.sampleHistory) {
      const now = this.now;
      const docs: DemoDocs = buildDemoDocs(localToday(now), now);
      await db.seedHistory(created.id, demoSyncRows(docs, now));
    }
    return {
      user_id: created.id,
      email: o.email,
      type: o.type,
      mode: o.mode,
      ...(password ? { password } : {}),
    };
  }
}

function publicUser(u: AuthUser) {
  const banned = u.banned_until
    ? Date.parse(u.banned_until) > Date.now()
    : false;
  return {
    id: u.id,
    email: u.email,
    created_at: u.created_at ?? null,
    last_sign_in_at: u.last_sign_in_at ?? null,
    banned,
    providers: u.providers ?? [],
    account_type: u.app_metadata?.repcoach_account_type ?? "user",
    beta_upload: u.app_metadata?.repcoach_beta_upload !== false,
  };
}
