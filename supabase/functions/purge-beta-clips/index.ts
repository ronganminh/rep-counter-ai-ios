// purge-beta-clips (L-D72): see handler.ts. Deploy with --no-verify-jwt; the
// handler checks BETA_CLIPS_PURGE_TOKEN itself.
import { createClient } from "jsr:@supabase/supabase-js@2";
import { type ExpiredClip, handlePurge } from "./handler.ts";

const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false, autoRefreshToken: false } },
);

Deno.serve((req) =>
  handlePurge(req, {
    token: Deno.env.get("BETA_CLIPS_PURGE_TOKEN"),
    async listExpired(limit) {
      const { data, error } = await admin.rpc("beta_clips_expired", {
        p_limit: limit,
      });
      if (error || !Array.isArray(data)) throw new Error("list failed");
      return data as ExpiredClip[];
    },
    async removeFiles(paths) {
      const { error } = await admin.storage.from("beta-clips").remove(paths);
      if (error) throw new Error("remove failed");
    },
    async deleteRows(ids) {
      const { error } = await admin.from("beta_clips").delete().in("id", ids);
      if (error) throw new Error("delete failed");
    },
    log: (event, fields) => console.log(JSON.stringify({ event, ...fields })),
  })
);
