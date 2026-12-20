// Supabase Edge Function: delete-account. See handler.ts for the contract
// and supabase/README.md for deployment and secrets.
import { createClient } from "jsr:@supabase/supabase-js@2";
import { handleDeleteAccount } from "./handler.ts";
import { type AppleConfig, revokeAppleAuthorizationCode } from "./apple.ts";
import { createR2, r2ConfigFromEnv } from "../_shared/r2.ts";
import {
  type BetaUploadRow,
  deleteUserBetaObjects,
} from "../_shared/beta_sessions.ts";

// Public tables keyed by user_id. Each also has a foreign key to auth.users
// with ON DELETE CASCADE (supabase/migrations), so this explicit pass is a
// second line of defence. Add every new user-owned table here.
export const USER_TABLES = [
  "profiles",
  "workouts",
  "plans",
  "ai_credit_ledger",
  "xp_events",
  "user_progress",
  "achievements_unlocked",
  "entitlements",
  "push_tokens",
  "inbox_items",
  "ai_daily_pick",
  "beta_feedback",
  "beta_sessions",
] as const;

const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false, autoRefreshToken: false } },
);

// Beta session videos in R2 (L-D72, staging only). Production has no R2
// secrets, so this step is skipped there.
const r2Config = r2ConfigFromEnv(Deno.env);
const r2 = r2Config ? createR2(r2Config) : null;

const apple: AppleConfig | null = (() => {
  const teamId = Deno.env.get("APPLE_TEAM_ID");
  const keyId = Deno.env.get("APPLE_KEY_ID");
  const privateKeyPem = Deno.env.get("APPLE_PRIVATE_KEY");
  const clientId = Deno.env.get("APPLE_CLIENT_ID") ??
    "com.ronganminh.repCounterApp";
  return teamId && keyId && privateKeyPem
    ? { teamId, keyId, privateKeyPem, clientId }
    : null;
})();

Deno.serve((req) =>
  handleDeleteAccount(req, {
    async getUserId(jwt) {
      const { data, error } = await admin.auth.getUser(jwt);
      return error || !data.user ? null : data.user.id;
    },
    appleConfigured: apple !== null,
    revokeApple: (code) => revokeAppleAuthorizationCode(code, apple!),
    deleteBetaObjects: r2
      ? async (userId) => {
        const { data, error } = await admin.from("beta_sessions")
          .select("id, object_key, upload_id, status").eq("user_id", userId);
        if (error) throw new Error("list beta_sessions failed");
        await deleteUserBetaObjects(
          r2,
          userId,
          (data ?? []) as BetaUploadRow[],
        );
      }
      : undefined,
    async deleteUserData(userId) {
      for (const table of USER_TABLES) {
        const { error } = await admin.from(table).delete().eq(
          "user_id",
          userId,
        );
        if (error) throw new Error(`delete ${table} failed`);
      }
    },
    async deleteUser(userId) {
      const { error } = await admin.auth.admin.deleteUser(userId);
      if (error) throw new Error("deleteUser failed");
    },
    log: (event, fields) => console.log(JSON.stringify({ event, ...fields })),
  })
);
