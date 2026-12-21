// Supabase Edge Function: admin-api (L-D73). See handler.ts for the
// contract and supabase/README.md for deployment, secrets and how to add an
// admin.
//
// Secrets / env (supabase secrets set ...; never in the browser or repo):
//   ADMIN_ORIGIN          the /admin origin allowed by CORS
//                         (default https://repcoach-ai.duckdns.org)
//   ADMIN_INVITE_REDIRECT where invite / password-reset links land
//                         (default the app's login callback)
//   R2_* (optional)       for beta video links (staging)
import { createClient } from "jsr:@supabase/supabase-js@2";
import {
  type AdminAuth,
  type AdminDb,
  type AuthUser,
  DEFAULT_ADMIN_ORIGIN,
  EmailTaken,
  handleAdmin,
} from "./handler.ts";
import { createR2, r2ConfigFromEnv } from "../_shared/r2.ts";
import { supabaseDeletionSteps } from "../_shared/account_deletion_supabase.ts";

const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false, autoRefreshToken: false } },
);
const r2Config = r2ConfigFromEnv(Deno.env);
const r2 = r2Config ? createR2(r2Config) : null;
const redirectTo = Deno.env.get("ADMIN_INVITE_REDIRECT") ??
  "com.ronganminh.repcoach://login-callback";
// Effectively permanent until unban.
const BAN_DURATION = "876000h";

class DbFailure extends Error {
  constructor(readonly code: string) {
    super(`db error ${code}`);
  }
}
function check(error: { code?: string } | null) {
  if (error) throw new DbFailure(error.code ?? "unknown");
}

// deno-lint-ignore no-explicit-any
function toAuthUser(u: any): AuthUser {
  return {
    id: u.id,
    email: u.email ?? null,
    created_at: u.created_at ?? null,
    last_sign_in_at: u.last_sign_in_at ?? null,
    banned_until: u.banned_until ?? null,
    app_metadata: u.app_metadata ?? {},
    providers: Array.isArray(u.app_metadata?.providers)
      ? u.app_metadata.providers
      : [],
  };
}

function taken(error: { code?: string; status?: number; message?: string }) {
  return error.code === "email_exists" ||
    error.code === "user_already_exists" ||
    /already (been )?registered/i.test(error.message ?? "");
}

const auth: AdminAuth = {
  async verify(jwt) {
    const { data, error } = await admin.auth.getUser(jwt);
    return error || !data.user ? null : toAuthUser(data.user);
  },
  async getUser(userId) {
    const { data, error } = await admin.auth.admin.getUserById(userId);
    if (error) {
      if (error.status === 404) return null;
      throw new Error("getUserById failed");
    }
    return data.user ? toAuthUser(data.user) : null;
  },
  async setBanned(userId, banned) {
    const { error } = await admin.auth.admin.updateUserById(userId, {
      ban_duration: banned ? BAN_DURATION : "none",
    });
    if (error) throw new Error("ban failed");
  },
  async sendPasswordReset(email) {
    const { error } = await admin.auth.resetPasswordForEmail(email, {
      redirectTo,
    });
    if (error) throw new Error("reset failed");
  },
  async createWithPassword(a, password) {
    const { data, error } = await admin.auth.admin.createUser({
      email: a.email,
      password,
      email_confirm: true,
      app_metadata: a.appMetadata,
      user_metadata: a.userMetadata,
    });
    if (error) {
      throw taken(error) ? new EmailTaken() : new Error("create failed");
    }
    return { id: data.user.id };
  },
  async invite(a) {
    const { data, error } = await admin.auth.admin.inviteUserByEmail(a.email, {
      data: a.userMetadata,
      redirectTo,
    });
    if (error) {
      throw taken(error) ? new EmailTaken() : new Error("invite failed");
    }
    const id = data.user.id;
    const up = await admin.auth.admin.updateUserById(id, {
      app_metadata: a.appMetadata,
    });
    if (up.error) throw new Error("invite metadata failed");
    return { id };
  },
};

const db: AdminDb = {
  async isAdmin(userId) {
    const { data, error } = await admin.from("admin_users").select("user_id")
      .eq("user_id", userId).maybeSingle();
    check(error);
    return data !== null;
  },
  async rateHit(adminId, write) {
    const { data, error } = await admin.rpc("admin_rate_hit", {
      p_admin: adminId,
      p_write: write,
      p_max_total: 60,
      p_max_write: 10,
    });
    check(error);
    return data === true;
  },
  async createdLastHour(adminId) {
    const { data, error } = await admin.rpc("admin_created_last_hour", {
      p_admin: adminId,
    });
    check(error);
    return Number(data);
  },
  async audit(row) {
    const { error } = await admin.from("admin_audit_log").insert(row);
    check(error);
  },
  async overview() {
    const { data, error } = await admin.rpc("admin_overview");
    check(error);
    return data;
  },
  async listUsers(p) {
    const { data, error } = await admin.rpc("admin_list_users", {
      p_search: p.search,
      p_filter: p.filter,
      p_limit: p.limit,
      p_offset: p.offset,
    });
    check(error);
    return data;
  },
  async userDetail(userId) {
    const { data, error } = await admin.rpc("admin_user_detail", {
      p_user: userId,
    });
    check(error);
    return data as Record<string, unknown>;
  },
  async aiContent(userId, requestId) {
    const { data, error } = await admin.from("ai_daily_pick").select("answer")
      .eq("user_id", userId).eq("request_id", requestId).maybeSingle();
    check(error);
    return data?.answer ?? null;
  },
  async betaSession(userId, sessionId) {
    const { data, error } = await admin.from("beta_sessions")
      .select("object_key, status").eq("id", sessionId).eq("user_id", userId)
      .maybeSingle();
    check(error);
    return data;
  },
  async creditAdjust(userId, amount, set) {
    const { data, error } = await admin.rpc("admin_credit_adjust", {
      p_user: userId,
      p_amount: amount,
      p_set: set,
    });
    check(error);
    return Number(data);
  },
  async testerNumbers() {
    const { data, error } = await admin.rpc("admin_tester_numbers");
    check(error);
    return (data ?? []) as number[];
  },
  async seedHistory(userId, rows) {
    const { error } = await admin.rpc("admin_seed_history", {
      p_user: userId,
      p_workouts: rows.workouts,
      p_plans: rows.plans,
    });
    check(error);
  },
};

Deno.serve((req) =>
  handleAdmin(req, {
    auth,
    db,
    deletion: supabaseDeletionSteps(admin, r2),
    r2,
    allowedOrigin: Deno.env.get("ADMIN_ORIGIN") ?? DEFAULT_ADMIN_ORIGIN,
    // Action, status and error name only: never bodies or responses.
    log: (event, fields) => console.log(JSON.stringify({ event, ...fields })),
  })
);
