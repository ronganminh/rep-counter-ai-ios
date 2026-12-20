// deno test supabase/functions/purge-beta-clips/
import {
  BATCH,
  type ExpiredClip,
  handlePurge,
  type PurgeDeps,
} from "./handler.ts";

function assertEquals(actual: unknown, expected: unknown, msg = "") {
  const a = JSON.stringify(actual), e = JSON.stringify(expected);
  if (a !== e) throw new Error(`${msg} expected ${e}, got ${a}`);
}

function deps(expired: ExpiredClip[], over: Partial<PurgeDeps> = {}) {
  const left = [...expired];
  const calls: string[] = [];
  const d: PurgeDeps = {
    token: "purge-token",
    listExpired: (limit) => Promise.resolve(left.slice(0, limit)),
    removeFiles: (paths) => {
      calls.push(`files:${paths.length}`);
      return Promise.resolve();
    },
    deleteRows: (ids) => {
      calls.push(`rows:${ids.length}`);
      for (const id of ids) {
        const i = left.findIndex((c) => c.id === id);
        if (i >= 0) left.splice(i, 1);
      }
      // Orphan files are gone once removed.
      for (let i = left.length - 1; i >= 0; i--) {
        if (left[i].id === null) left.splice(i, 1);
      }
      return Promise.resolve();
    },
    ...over,
  };
  return { d, calls, left };
}

const post = (token?: string) =>
  new Request("http://x/purge-beta-clips", {
    method: "POST",
    headers: token ? { authorization: `Bearer ${token}` } : {},
  });

Deno.test("refuses without the purge token", async () => {
  const { d, calls } = deps([{ id: "a", storage_path: "u/a.mp4" }]);
  assertEquals((await handlePurge(post(), d)).status, 401);
  assertEquals((await handlePurge(post("user-jwt"), d)).status, 401);
  assertEquals(
    (await handlePurge(post("purge-token"), { ...d, token: "" })).status,
    401,
    "no token configured",
  );
  assertEquals(calls, []);
});

Deno.test("only POST", async () => {
  const { d } = deps([]);
  const r = await handlePurge(new Request("http://x", { method: "GET" }), d);
  assertEquals(r.status, 405);
});

Deno.test("removes files first, then rows; orphan files have no row", async () => {
  const { d, calls, left } = deps([
    { id: "a", storage_path: "u1/a.mp4" },
    { id: null, storage_path: "u1/orphan.mp4" },
    { id: "b", storage_path: "u2/b.mp4" },
  ]);
  const r = await handlePurge(post("purge-token"), d);
  assertEquals(r.status, 200);
  assertEquals(await r.json(), { files: 3, rows: 2 });
  assertEquals(calls, ["files:3", "rows:2"]);
  assertEquals(left, []);
});

Deno.test("works through more than one batch", async () => {
  const many = Array.from(
    { length: BATCH + 3 },
    (_, i) => ({ id: `c${i}`, storage_path: `u/c${i}.mp4` }),
  );
  const { d, calls } = deps(many);
  const r = await handlePurge(post("purge-token"), d);
  assertEquals(await r.json(), { files: BATCH + 3, rows: BATCH + 3 });
  assertEquals(calls, [`files:${BATCH}`, `rows:${BATCH}`, "files:3", "rows:3"]);
});

Deno.test("a Storage failure keeps the rows (retried next day)", async () => {
  const { d, calls } = deps([{ id: "a", storage_path: "u/a.mp4" }], {
    removeFiles: () => Promise.reject(new Error("storage down")),
  });
  const r = await handlePurge(post("purge-token"), d);
  assertEquals(r.status, 500);
  assertEquals(calls, []);
});
