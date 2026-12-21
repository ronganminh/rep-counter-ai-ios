// Supabase Edge Function: beta-upload (staging only, L-D72). See handler.ts
// for the contract and supabase/README.md for deployment and secrets.
//
// Secrets (supabase secrets set ...; never in the app or the repository):
//   BETA_UPLOAD_ENABLED   "true" to hand out upload URLs (staging only)
//   R2_ACCOUNT_ID, R2_BUCKET, R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY
import { createClient } from "jsr:@supabase/supabase-js@2";
import {
  type BetaSessionRow,
  DbError,
  handleBetaUpload,
  type ReserveResult,
} from "./handler.ts";
import { createR2, r2ConfigFromEnv } from "../_shared/r2.ts";

const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
const admin = createClient(
  supabaseUrl,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false, autoRefreshToken: false } },
);

const r2Config = r2ConfigFromEnv(Deno.env);
const r2 = r2Config ? createR2(r2Config) : null;

const COLUMNS =
  "id, user_id, object_key, exercise_id, bytes, part_size, status, upload_id, sidecar, created_at, completed_at";

function check(error: { code?: string } | null) {
  if (error) throw new DbError(error.code ?? "unknown");
}

Deno.serve((req) =>
  handleBetaUpload(req, {
    async getUserId(jwt) {
      const { data, error } = await admin.auth.getUser(jwt);
      return error || !data.user ? null : data.user.id;
    },
    enabled: Deno.env.get("BETA_UPLOAD_ENABLED") === "true",
    async betaAllowed(userId) {
      const { data, error } = await admin.auth.admin.getUserById(userId);
      if (error || !data.user) throw new Error("getUserById failed");
      return data.user.app_metadata?.repcoach_beta_upload !== false;
    },
    supabaseUrl,
    r2,
    db: {
      async reserve(p) {
        const { data, error } = await admin.rpc("beta_session_reserve", {
          p_user: p.userId,
          p_id: p.id,
          p_exercise_id: p.exerciseId,
          p_bytes: p.bytes,
          p_part_size: p.partSize,
          p_sidecar: p.sidecar,
        });
        check(error);
        return data as ReserveResult;
      },
      async usage() {
        const { data, error } = await admin.rpc("beta_sessions_usage");
        check(error);
        return Number((data as { total_bytes: number }).total_bytes);
      },
      async get(id) {
        const { data, error } = await admin.from("beta_sessions")
          .select(COLUMNS).eq("id", id).maybeSingle();
        check(error);
        return data as BetaSessionRow | null;
      },
      async update(id, fields) {
        const { error } = await admin.from("beta_sessions").update(fields)
          .eq("id", id);
        check(error);
      },
      async remove(id) {
        const { error } = await admin.from("beta_sessions").delete().eq(
          "id",
          id,
        );
        check(error);
      },
      async listForUser(userId) {
        const { data, error } = await admin.from("beta_sessions")
          .select(COLUMNS).eq("user_id", userId);
        check(error);
        return (data ?? []) as BetaSessionRow[];
      },
      async removeAllForUser(userId) {
        const { error } = await admin.from("beta_sessions").delete().eq(
          "user_id",
          userId,
        );
        check(error);
      },
    },
    log: (event, fields) => console.log(JSON.stringify({ event, ...fields })),
  })
);
