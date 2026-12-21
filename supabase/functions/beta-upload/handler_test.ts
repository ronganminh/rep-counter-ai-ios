// deno test supabase/functions/beta-upload/
import { assert, assertEquals } from "../_shared/assert.ts";
import { createR2 } from "../_shared/r2.ts";
import { FAKE_R2, FakeR2 } from "../_shared/r2_fake.ts";
import contract from "../../contracts/beta_sessions.json" with {
  type: "json",
};
import {
  ALLOWED_PROJECT_REFS,
  type BetaSessionRow,
  type BetaUploadDeps,
  DbError,
  GLOBAL_CAP_BYTES,
  handleBetaUpload,
  MAX_PARTS,
  MAX_SIDECAR_BYTES,
  MAX_URLS_PER_CALL,
  NEAR_FULL_BYTES,
  PART_SIZE,
  partSizeFor,
  projectRef,
  URL_EXPIRES_IN,
} from "./handler.ts";

const U1 = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const U2 = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";
const S1 = "11111111-1111-4111-8111-111111111111";
const S2 = "22222222-2222-4222-8222-222222222222";
const STAGING = "https://rvysencgtomkzwgdjaqh.supabase.co";
const MiB = 1024 * 1024;

/** In-memory beta_sessions with beta_session_reserve's rules. */
class FakeDb {
  rows = new Map<string, BetaSessionRow>();
  usage() {
    const day = Date.now() - 24 * 3600 * 1000;
    let total = 0;
    for (const r of this.rows.values()) {
      if (
        r.status === "complete" ||
        new Date(r.created_at).getTime() > day
      ) total += r.bytes;
    }
    return total;
  }
  api(): BetaUploadDeps["db"] {
    return {
      reserve: (p) => {
        const old = this.rows.get(p.id);
        if (old) {
          if (old.user_id === p.userId && old.status === "uploading") {
            const { user_id: _, ...rest } = old;
            return Promise.resolve({
              ...rest,
              existing: true,
              total_bytes: this.usage(),
            });
          }
          return Promise.reject(new DbError("BS409"));
        }
        const today =
          [...this.rows.values()].filter((r) => r.user_id === p.userId).length;
        if (today >= 3) return Promise.reject(new DbError("BS429"));
        const total = this.usage() + p.bytes;
        if (total > GLOBAL_CAP_BYTES) {
          return Promise.reject(new DbError("BS507"));
        }
        const row: BetaSessionRow = {
          id: p.id,
          user_id: p.userId,
          object_key: `beta/${p.userId}/${p.id}.mp4`,
          exercise_id: p.exerciseId,
          bytes: p.bytes,
          part_size: p.partSize,
          status: "uploading",
          upload_id: null,
          sidecar: p.sidecar,
          created_at: new Date().toISOString(),
          completed_at: null,
        };
        this.rows.set(p.id, row);
        const { user_id: _, ...rest } = row;
        return Promise.resolve({
          ...rest,
          existing: false,
          total_bytes: total,
        });
      },
      usage: () => Promise.resolve(this.usage()),
      get: (id) => Promise.resolve(this.rows.get(id) ?? null),
      update: (id, fields) => {
        Object.assign(this.rows.get(id)!, fields);
        return Promise.resolve();
      },
      remove: (id) => {
        this.rows.delete(id);
        return Promise.resolve();
      },
      listForUser: (u) =>
        Promise.resolve([...this.rows.values()].filter((r) => r.user_id === u)),
      removeAllForUser: (u) => {
        for (const [id, r] of this.rows) {
          if (r.user_id === u) this.rows.delete(id);
        }
        return Promise.resolve();
      },
    };
  }
}

function setup(over: Partial<BetaUploadDeps> = {}) {
  const r2fake = new FakeR2();
  const db = new FakeDb();
  const logs: string[] = [];
  const deps: BetaUploadDeps = {
    getUserId: (jwt) =>
      Promise.resolve(jwt === "jwt-1" ? U1 : jwt === "jwt-2" ? U2 : null),
    enabled: true,
    supabaseUrl: STAGING,
    r2: createR2(FAKE_R2, { fetch: r2fake.fetch }),
    db: db.api(),
    log: (event, fields) => logs.push(JSON.stringify({ event, ...fields })),
    ...over,
  };
  const call = async (body: unknown, jwt = "jwt-1", method = "POST") => {
    const res = await handleBetaUpload(
      new Request("https://x/functions/v1/beta-upload", {
        method,
        headers: jwt ? { authorization: `Bearer ${jwt}` } : {},
        body: method === "POST"
          ? typeof body === "string" ? body : JSON.stringify(body)
          : undefined,
      }),
      deps,
    );
    return { status: res.status, body: await res.json() };
  };
  return { r2fake, db, logs, deps, call };
}

const startBody = (over: Record<string, unknown> = {}) => ({
  action: "start",
  session_id: S1,
  bytes: 40 * MiB + 5,
  exercise_id: "squat",
  sidecar: { app_reps: 12, user_reps: 13, set_reps: [6, 6], fps_drop: 0.04 },
  ...over,
});

const keysOf = (o: Record<string, unknown>) => Object.keys(o).sort();

Deno.test("contract: limits and allowed refs match the handler", () => {
  assertEquals([...ALLOWED_PROJECT_REFS], contract.allowed_project_refs);
  assertEquals(PART_SIZE, contract.limits.part_size);
  assertEquals(MAX_PARTS, contract.limits.max_parts);
  assertEquals(MAX_URLS_PER_CALL, contract.limits.max_urls_per_call);
  assertEquals(GLOBAL_CAP_BYTES, contract.limits.global_cap_bytes);
  assertEquals(NEAR_FULL_BYTES, contract.limits.near_full_bytes);
  assertEquals(URL_EXPIRES_IN, contract.limits.url_expires_in);
  assertEquals(MAX_SIDECAR_BYTES, contract.limits.max_sidecar_bytes);
  assert(!("max_session_bytes" in contract.limits));
});

Deno.test("part size: 16 MiB, raised in 16 MiB steps past 10000 parts", () => {
  assertEquals(partSizeFor(1), PART_SIZE);
  assertEquals(partSizeFor(PART_SIZE * MAX_PARTS), PART_SIZE);
  assertEquals(partSizeFor(PART_SIZE * MAX_PARTS + 1), 2 * PART_SIZE);
  const big = 400 * 1024 * MiB;
  assert(Math.ceil(big / partSizeFor(big)) <= MAX_PARTS);
  assertEquals(partSizeFor(big) % PART_SIZE, 0);
});

Deno.test("gate: only staging, only with the flag; R2 missing is 503", async () => {
  assertEquals(projectRef(STAGING), "rvysencgtomkzwgdjaqh");
  for (
    const url of [
      "https://prodrefabcdefghijklm.supabase.co",
      "not a url",
      "https://rvysencgtomkzwgdjaqh.evil.example.com",
      "http://localhost:54321",
    ]
  ) {
    const { call } = setup({ supabaseUrl: url, enabled: true });
    const r = await call(startBody());
    assertEquals(r, { status: 403, body: { error: "beta_disabled" } }, url);
  }
  const off = setup({ enabled: false });
  for (const action of ["start", "resume", "complete"]) {
    assertEquals(
      (await off.call({ ...startBody(), action })).body,
      { error: "beta_disabled" },
    );
  }
  // abort / delete_all still work with the flag off (tester can delete).
  assertEquals((await off.call({ action: "delete_all" })).status, 200);
  const noR2 = setup({ r2: null });
  assertEquals(await noR2.call(startBody()), {
    status: 503,
    body: { error: "beta_disabled" },
  });
});

Deno.test("per-account opt-out (admin): only start is refused", async () => {
  const seen: string[] = [];
  const off = setup({
    betaAllowed: (u) => {
      seen.push(u);
      return Promise.resolve(u !== U1);
    },
  });
  assertEquals(await off.call(startBody()), {
    status: 403,
    body: { error: "beta_disabled" },
  });
  assertEquals(off.db.rows.size, 0);
  // Removing videos still works for that account.
  assertEquals((await off.call({ action: "delete_all" })).status, 200);
  // Another account may start.
  assertEquals((await off.call(startBody(), "jwt-2")).status, 200);
  assertEquals(seen, [U1, U2]);
  const broken = setup({ betaAllowed: () => Promise.reject(new Error("x")) });
  assertEquals((await broken.call(startBody())).status, 500);
});

Deno.test("auth, method and body validation", async () => {
  const { call, r2fake, db } = setup();
  assertEquals((await call(startBody(), "")).status, 401);
  assertEquals((await call(startBody(), "bad")).status, 401);
  assertEquals((await call(undefined, "jwt-1", "GET")).status, 405);
  const bad: unknown[] = [
    "{oops",
    [],
    { action: "nope" },
    startBody({ session_id: "x" }),
    startBody({ bytes: 0 }),
    startBody({ bytes: 1.5 }),
    startBody({ bytes: "10" }),
    startBody({ exercise_id: "Squat!" }),
    startBody({ sidecar: [] }),
    startBody({ sidecar: { blob: "x".repeat(MAX_SIDECAR_BYTES) } }),
    { action: "complete", session_id: S1, parts: [] },
    { action: "complete", session_id: S1, parts: [{ n: 0, etag: "e" }] },
  ];
  for (const b of bad) {
    assertEquals(
      await call(b),
      { status: 400, body: { error: "invalid_request" } },
      JSON.stringify(b).slice(0, 60),
    );
  }
  assertEquals(r2fake.calls, []);
  assertEquals(db.rows.size, 0);
});

Deno.test("start → upload parts → complete: object, sidecar, row", async () => {
  const { call, r2fake, db, logs } = setup();
  const bytes = 40 * MiB + 5;
  const start = await call(startBody());
  assertEquals(start.status, 200);
  assertEquals(keysOf(start.body), keysOf(contract.actions.start.response));
  assertEquals(start.body.part_size, PART_SIZE);
  assertEquals(start.body.bytes, bytes);
  assertEquals(start.body.done, []);
  assertEquals(start.body.more, false);
  assertEquals(start.body.storage_nearly_full, false);
  assertEquals(start.body.expires_in, 604800);
  assertEquals(
    start.body.parts.map((p: { n: number; size: number }) => [p.n, p.size]),
    [[1, PART_SIZE], [2, PART_SIZE], [3, 8 * MiB + 5]],
  );
  for (const p of start.body.parts) {
    const u = new URL(p.url);
    assertEquals(u.pathname, `/${FAKE_R2.bucket}/beta/${U1}/${S1}.mp4`);
    assertEquals(u.searchParams.get("partNumber"), String(p.n));
    assertEquals(u.searchParams.get("uploadId"), start.body.upload_id);
    assertEquals(
      u.searchParams.get("X-Amz-SignedHeaders"),
      "content-length;host",
    );
  }
  assertEquals(db.rows.get(S1)!.upload_id, start.body.upload_id);

  // The app PUTs the parts (fake R2 records them) and keeps the ETags.
  const etags = start.body.parts.map((p: { n: number; size: number }) => ({
    n: p.n,
    etag: r2fake.putPart(start.body.upload_id, p.n, p.size),
  }));
  const done = await call({
    action: "complete",
    session_id: S1,
    parts: [...etags].reverse(),
  });
  assertEquals(done, { status: 200, body: { ok: true, bytes } });
  assertEquals(r2fake.objects.get(`beta/${U1}/${S1}.mp4`)!.size, bytes);
  const sidecar = JSON.parse(r2fake.objects.get(`beta/${U1}/${S1}.json`)!.body);
  assertEquals(sidecar.app_reps, 12);
  assertEquals(sidecar.set_reps, [6, 6]);
  assertEquals(sidecar.session_id, S1);
  assertEquals(sidecar.exercise_id, "squat");
  assertEquals(sidecar.bytes, bytes);
  assert(sidecar.created_at && sidecar.completed_at);
  assertEquals(db.rows.get(S1)!.status, "complete");
  // Complete again: idempotent.
  assertEquals(
    (await call({ action: "complete", session_id: S1, parts: etags })).body,
    {
      ok: true,
      bytes,
    },
  );
  // Resume or start of a completed session: exists.
  assertEquals((await call({ action: "resume", session_id: S1 })).status, 409);
  assertEquals((await call(startBody())).status, 409);
  // Logs: no keys, upload ids, URLs or secrets.
  const all = logs.join("\n");
  for (const s of [U1, "X-Amz", "up-1", FAKE_R2.secretAccessKey, "jwt-1"]) {
    assert(!all.includes(s), `log leaked ${s}`);
  }
});

Deno.test("resume: done parts listed, only missing parts signed", async () => {
  const { call, r2fake } = setup();
  const start = await call(startBody({ bytes: 5 * PART_SIZE }));
  const id = start.body.upload_id;
  const e1 = r2fake.putPart(id, 1, PART_SIZE);
  const e3 = r2fake.putPart(id, 3, PART_SIZE);
  r2fake.putPart(id, 4, 7); // wrong size: uploaded again
  const r = await call({ action: "resume", session_id: S1.toUpperCase() });
  assertEquals(r.status, 200);
  assertEquals(r.body.done, [{ n: 1, etag: e1 }, { n: 3, etag: e3 }]);
  assertEquals(r.body.parts.map((p: { n: number }) => p.n), [2, 4, 5]);
  // A retried start of the same session is a resume.
  const again = await call(startBody({ bytes: 5 * PART_SIZE }));
  assertEquals(again.body.done, r.body.done);
  // ... but not with another size.
  assertEquals((await call(startBody({ bytes: 7 }))).status, 409);
  // Another user's session: not found.
  assertEquals(
    (await call({ action: "resume", session_id: S1 }, "jwt-2")).status,
    404,
  );
  assertEquals((await call({ action: "resume", session_id: S2 })).status, 404);
});

Deno.test("long session: at most 100 part URLs per call, more = true", async () => {
  const { call, r2fake } = setup();
  const bytes = 250 * PART_SIZE + 1; // 251 parts, ~3.9 GiB
  const start = await call(startBody({ bytes }));
  assertEquals(start.body.parts.length, MAX_URLS_PER_CALL);
  assertEquals(start.body.more, true);
  for (const p of start.body.parts) {
    r2fake.putPart(start.body.upload_id, p.n, p.size);
  }
  const r2 = await call({ action: "resume", session_id: S1 });
  assertEquals(r2.body.done.length, 100);
  assertEquals(r2.body.parts[0].n, 101);
  assertEquals(r2.body.parts.length, 100);
  assertEquals(r2.body.more, true);
  for (const p of r2.body.parts) {
    r2fake.putPart(start.body.upload_id, p.n, p.size);
  }
  const r3 = await call({ action: "resume", session_id: S1 });
  assertEquals(
    r3.body.parts.map((p: { n: number; size: number }) => [p.n, p.size]),
    [
      ...Array.from({ length: 50 }, (_, i) => [201 + i, PART_SIZE]),
      [251, 1],
    ],
  );
  assertEquals(r3.body.more, false);
});

Deno.test("after_part: next batch while earlier parts are still queued", async () => {
  const { call } = setup();
  const bytes = 250 * PART_SIZE + 1; // 251 parts
  await call(startBody({ bytes }));
  const next = await call({
    action: "resume",
    session_id: S1,
    after_part: 100,
  });
  assertEquals(next.status, 200);
  assertEquals(next.body.parts[0].n, 101);
  assertEquals(next.body.parts.length, 100);
  assertEquals(next.body.more, true);
  const last = await call({
    action: "resume",
    session_id: S1,
    after_part: 200,
  });
  assertEquals(last.body.parts.length, 51);
  assertEquals(last.body.more, false);
  const bad = await call({ action: "resume", session_id: S1, after_part: -1 });
  assertEquals(bad.status, 400);
});

Deno.test("limits: storage_full, daily_limit, nearly-full warning", async () => {
  const { call, logs } = setup();
  // 6.5 GiB: allowed (no per-session limit), nearly full.
  const big = await call(startBody({ bytes: 6.5 * 1024 * 1024 * 1024 }));
  assertEquals(big.status, 200);
  assertEquals(big.body.storage_nearly_full, true);
  assert(logs.some((l) => l.includes('"beta_storage_nearly_full"')));
  assert(logs.some((l) => l.includes('"level":"warning"')));
  // Resume reports it too.
  assertEquals(
    (await call({ action: "resume", session_id: S1 })).body
      .storage_nearly_full,
    true,
  );
  // Past 7 GiB: 507.
  assertEquals(
    await call(startBody({ session_id: S2, bytes: 600 * MiB })),
    { status: 507, body: { error: "storage_full" } },
  );
  // 3 sessions per user.
  const { call: c2 } = setup();
  for (let i = 0; i < 3; i++) {
    const id = `0000000${i}-0000-4000-8000-000000000000`;
    assertEquals(
      (await c2(startBody({ session_id: id, bytes: 10 }))).status,
      200,
    );
  }
  assertEquals(
    await c2(startBody({ session_id: S2, bytes: 10 })),
    { status: 429, body: { error: "daily_limit" } },
  );
});

Deno.test("complete: wrong part list, size mismatch, expired upload", async () => {
  const { call, r2fake, db } = setup();
  const start = await call(startBody({ bytes: 2 * PART_SIZE }));
  const id = start.body.upload_id;
  const e1 = r2fake.putPart(id, 1, PART_SIZE);
  // Missing part 2 in the list.
  assertEquals(
    (await call({
      action: "complete",
      session_id: S1,
      parts: [{ n: 1, etag: e1 }],
    }))
      .status,
    400,
  );
  // R2 rejects a wrong ETag (InvalidPart) → 400.
  assertEquals(
    (await call({
      action: "complete",
      session_id: S1,
      parts: [{ n: 1, etag: e1 }, { n: 2, etag: '"nope"' }],
    })).status,
    400,
  );
  // Part 2 shorter than reserved: object size differs → 422, all removed.
  const e2 = r2fake.putPart(id, 2, 10);
  assertEquals(
    await call({
      action: "complete",
      session_id: S1,
      parts: [{ n: 1, etag: e1 }, { n: 2, etag: e2 }],
    }),
    { status: 422, body: { error: "size_mismatch" } },
  );
  assertEquals(r2fake.objects.size, 0);
  assertEquals(db.rows.size, 0);

  // Upload aborted in R2 (lifecycle): resume → 404 and the row goes.
  await call(startBody({ session_id: S2, bytes: 10 }));
  r2fake.uploads.clear();
  assertEquals((await call({ action: "resume", session_id: S2 })).status, 404);
  assertEquals(db.rows.has(S2), false);
});

Deno.test("R2 failures: 502 r2_error, reservation released on create failure", async () => {
  const { call, r2fake, db, logs } = setup();
  r2fake.failing.add("CreateMultipartUpload");
  assertEquals(await call(startBody()), {
    status: 502,
    body: { error: "r2_error" },
  });
  assertEquals(db.rows.size, 0);
  assert(logs.some((l) => l.includes('"code":"InternalError"')));
  const { call: c2 } = setup({
    db: {
      ...new FakeDb().api(),
      reserve: () => Promise.reject(new DbError("XX000")),
    },
  });
  assertEquals(await c2(startBody()), {
    status: 500,
    body: { error: "server_error" },
  });
});

Deno.test("abort and delete_all remove objects, uploads and rows", async () => {
  const { call, r2fake, db } = setup();
  const s1 = await call(startBody({ bytes: 10 }));
  r2fake.putPart(s1.body.upload_id, 1, 10);
  assertEquals((await call({ action: "abort", session_id: S1 })).body, {
    ok: true,
  });
  assertEquals(r2fake.uploads.size, 0);
  assertEquals(db.rows.size, 0);
  // Idempotent.
  assertEquals((await call({ action: "abort", session_id: S1 })).body, {
    ok: true,
  });

  // Two complete sessions + one uploading for U1, one for U2.
  const finish = async (sid: string, jwt = "jwt-1") => {
    const s = await call(startBody({ session_id: sid, bytes: 10 }), jwt);
    const etag = r2fake.putPart(s.body.upload_id, 1, 10);
    await call(
      { action: "complete", session_id: sid, parts: [{ n: 1, etag }] },
      jwt,
    );
  };
  await finish(S1);
  await finish(S2);
  await finish("33333333-3333-4333-8333-333333333333", "jwt-2");
  await call(
    startBody({
      session_id: "44444444-4444-4444-8444-444444444444",
      bytes: 10,
    }),
  );
  // Another user cannot abort U1's session.
  assertEquals(
    (await call({ action: "abort", session_id: S1 }, "jwt-2")).status,
    404,
  );
  assertEquals(r2fake.objects.size, 6);

  const all = await call({ action: "delete_all" });
  assertEquals(all, { status: 200, body: { deleted: 3 } });
  assertEquals(
    [...r2fake.objects.keys()].every((k) => k.startsWith(`beta/${U2}/`)),
    true,
  );
  assertEquals(r2fake.objects.size, 2);
  assertEquals(r2fake.uploads.size, 0);
  assertEquals([...db.rows.values()].map((r) => r.user_id), [U2]);
});
