// The real account deletion steps (Supabase service role + R2), for the
// delete-account and admin-api entry points. Not imported by tests.
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { type AccountDeletionSteps, USER_TABLES } from "./account_deletion.ts";
import { type BetaUploadRow, deleteUserBetaObjects } from "./beta_sessions.ts";
import type { R2Client } from "./r2.ts";

export function supabaseDeletionSteps(
  admin: SupabaseClient,
  r2: R2Client | null,
): AccountDeletionSteps {
  return {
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
  };
}
