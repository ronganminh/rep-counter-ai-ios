// Account deletion steps, shared by delete-account (the user deletes their
// own account) and admin-api (an admin deletes or resets an account), so
// both remove exactly the same data in the same order (L-D73).
//
// Order: the user's beta session videos in R2 (staging only, when
// configured) -> the user's rows in USER_TABLES -> the auth user (foreign
// keys with ON DELETE CASCADE remove anything left). Pure: the Supabase and
// R2 wiring is in account_deletion_supabase.ts.

// Public tables keyed by user_id. Each also has a foreign key to auth.users
// with ON DELETE CASCADE (supabase/migrations), so this explicit pass is a
// second line of defence. Add every new user-owned table here
// (supabase/tests/user_tables.test.sql checks it).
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
  "admin_users",
] as const;

export interface AccountDeletionSteps {
  /**
   * Deletes the user's beta session objects in R2 and aborts their
   * unfinished uploads (L-D72). Absent when R2 is not configured
   * (production). Throws on failure, which stops the deletion.
   */
  deleteBetaObjects?(userId: string): Promise<void>;
  /** Deletes rows owned by the user in USER_TABLES. */
  deleteUserData(userId: string): Promise<void>;
  /** Deletes the auth user (auth.admin.deleteUser). */
  deleteUser(userId: string): Promise<void>;
}

export type AccountDeletionResult =
  | { ok: true }
  | { ok: false; step: "beta_objects" | "data" };

/**
 * Runs the steps in order and stops at the first failure. R2 goes before the
 * rows: the rows say which uploads to abort, and a failure there leaves
 * everything in place so the deletion can be tried again.
 */
export async function runAccountDeletion(
  steps: AccountDeletionSteps,
  userId: string,
): Promise<AccountDeletionResult> {
  if (steps.deleteBetaObjects) {
    try {
      await steps.deleteBetaObjects(userId);
    } catch {
      return { ok: false, step: "beta_objects" };
    }
  }
  try {
    await steps.deleteUserData(userId);
    await steps.deleteUser(userId);
  } catch {
    return { ok: false, step: "data" };
  }
  return { ok: true };
}
