// Supabase Edge Function: delete-account. See handler.ts for the contract
// and supabase/README.md for deployment and secrets.
import { createClient } from "jsr:@supabase/supabase-js@2";
import { handleDeleteAccount } from "./handler.ts";
import { type AppleConfig, revokeAppleAuthorizationCode } from "./apple.ts";
import { createR2, r2ConfigFromEnv } from "../_shared/r2.ts";
import { supabaseDeletionSteps } from "../_shared/account_deletion_supabase.ts";

// The tables and the order of deletion are shared with admin-api:
// _shared/account_deletion.ts (USER_TABLES).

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
    ...supabaseDeletionSteps(admin, r2),
    log: (event, fields) => console.log(JSON.stringify({ event, ...fields })),
  })
);
