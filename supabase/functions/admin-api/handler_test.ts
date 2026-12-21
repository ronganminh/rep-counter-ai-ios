import { assert, assertEquals } from "../_shared/assert.ts";
import { fakeJws } from "../_shared/test_helpers.ts";
import { FAKE_R2, FakeR2 } from "../_shared/r2_fake.ts";
import { createR2 } from "../_shared/r2.ts";
import {
  type AdminDeps,
  type AuditRow,
  type AuthUser,
  EmailTaken,
  ERROR_STATUS,
  handleAdmin,
  LIMITS,
  type NewAccount,
  READ_ACTIONS,
  strongPassword,
  VIDEO_URL_EXPIRES_IN,
  WRITE_ACTIONS,
} from "./handler.ts";
import contract from "../../contracts/admin_api.json" with { type: "json" };

const ORIGIN = "https://repcoach-ai.duckdns.org";
const ADMIN = "aaaaaaaa-0000-4000-8000-000000000001";
const OTHER = "aaaaaaaa-0000-4000-8000-000000000002"; // signed in, not admin
const U1 = "bbbbbbbb-0000-4000-8000-000000000001";
const T1 = "bbbbbbbb-0000-4000-8000-000000000003"; // tester1
const S1 = "cccccccc-0000-4000-8000-000000000001";
const PASSWORD = "Gen3rated-Passw0rd!x";

const token = (sub: string, aal = "aal2") => fakeJws({ sub, aal });

class FakeAuth {
  users = new Map<string, AuthUser>([
    [ADMIN, { id: ADMIN, email: "owner@example.com" }],
    [OTHER, { id: OTHER, email: "other@example.com" }],
    [U1, { id: U1, email: "user1@example.com", app_metadata: {} }],
    [T1, { id: T1, email: "tester1@repcoach-ai.duckdns.org" }],
    [
      "bbbbbbbb-0000-4000-8000-000000000004",
      {
        id: "bbbbbbbb-0000-4000-8000-000000000004",
        email: "tester3@repcoach-ai.duckdns.org",
      },
    ],
  ]);
  banned = new Map<string, boolean>();
  resets: string[] = [];
  created: { account: NewAccount; password: string | null }[] = [];
  invited: NewAccount[] = [];
  private seq = 100;

  api(): AdminDeps["auth"] {
    return {
      verify: (jwt) => {
        const [, payload] = jwt.split(".");
        if (!payload) return Promise.resolve(null);
        try {
          const sub = JSON.parse(
            atob(payload.replace(/-/g, "+").replace(/_/g, "/")),
          ).sub;
          return Promise.resolve(this.users.get(sub) ?? null);
        } catch {
          return Promise.resolve(null);
        }
      },
      getUser: (id) => Promise.resolve(this.users.get(id) ?? null),
      setBanned: (id, b) => {
        this.banned.set(id, b);
        return Promise.resolve();
      },
      sendPasswordReset: (email) => {
        this.resets.push(email);
        return Promise.resolve();
      },
      createWithPassword: (a, password) => {
        this.created.push({ account: a, password });
        return Promise.resolve(this.add(a));
      },
      invite: (a) => {
        this.invited.push(a);
        return Promise.resolve(this.add(a));
      },
    };
  }

  private add(a: NewAccount) {
    for (const u of this.users.values()) {
      if (u.email === a.email) throw new EmailTaken();
    }
    const id = `dddddddd-0000-4000-8000-${
      String(++this.seq).padStart(12, "0")
    }`;
    this.users.set(id, { id, email: a.email, app_metadata: a.appMetadata });
    return { id };
  }
}

class FakeDb {
  admins = new Set([ADMIN]);
  audits: AuditRow[] = [];
  auditFails = false;
  rateAllowed = true;
  credits = new Map<string, number>();
  seeded: { userId: string; workouts: number; plans: number }[] = [];
  answers = new Map([[`${U1}:req-1`, { pick: "Push-ups today" }]]);
  sessions = new Map([[`${U1}:${S1}`, {
    object_key: `beta/${U1}/${S1}.mp4`,
    status: "complete",
  }]]);
  calls: string[] = [];

  api(): AdminDeps["db"] {
    return {
      isAdmin: (id) => Promise.resolve(this.admins.has(id)),
      rateHit: () => Promise.resolve(this.rateAllowed),
      createdLastHour: (id) =>
        Promise.resolve(
          this.audits.filter((a) =>
            a.admin_id === id && a.action === "user.create"
          ).length,
        ),
      audit: (row) => {
        if (this.auditFails) return Promise.reject(new Error("db down"));
        this.audits.push(structuredClone(row));
        return Promise.resolve();
      },
      overview: () => Promise.resolve({ users: 5 }),
      listUsers: (p) => Promise.resolve({ total: 0, users: [], ...p }),
      userDetail: () => Promise.resolve({ workouts: [] }),
      aiContent: (u, r) =>
        Promise.resolve(this.answers.get(`${u}:${r}`) ?? null),
      betaSession: (u, s) =>
        Promise.resolve(this.sessions.get(`${u}:${s}`) ?? null),
      creditAdjust: (u, amount, set) => {
        this.calls.push(`credits:${u}:${amount}:${set}`);
        const v = set ? amount : (this.credits.get(u) ?? 10) + amount;
        this.credits.set(u, v);
        return Promise.resolve(v);
      },
      testerNumbers: () => Promise.resolve([1, 3]),
      seedHistory: (userId, rows) => {
        this.seeded.push({
          userId,
          workouts: rows.workouts.length,
          plans: rows.plans.length,
        });
        return Promise.resolve();
      },
    };
  }
}

function setup(over: Partial<AdminDeps> = {}) {
  const auth = new FakeAuth();
  const db = new FakeDb();
  const r2fake = new FakeR2();
  const deleted: string[] = [];
  const logs: string[] = [];
  const deps: AdminDeps = {
    auth: auth.api(),
    db: db.api(),
    deletion: {
      deleteBetaObjects: (u) => {
        deleted.push(`r2:${u}`);
        return Promise.resolve();
      },
      deleteUserData: (u) => {
        deleted.push(`rows:${u}`);
        return Promise.resolve();
      },
      deleteUser: (u) => {
        deleted.push(`user:${u}`);
        auth.users.delete(u);
        return Promise.resolve();
      },
    },
    r2: createR2(FAKE_R2, { fetch: r2fake.fetch }),
    allowedOrigin: ORIGIN,
    password: () => PASSWORD,
    log: (event, fields) => logs.push(JSON.stringify({ event, ...fields })),
    ...over,
  };
  const call = async (
    body: unknown,
    jwt: string | null = token(ADMIN),
    init: { method?: string; origin?: string | null } = {},
  ) => {
    const headers: Record<string, string> = {};
    if (jwt) headers.authorization = `Bearer ${jwt}`;
    const origin = init.origin === undefined ? ORIGIN : init.origin;
    if (origin) headers.origin = origin;
    const method = init.method ?? "POST";
    const res = await handleAdmin(
      new Request("https://x/functions/v1/admin-api", {
        method,
        headers,
        body: method === "POST" ? JSON.stringify(body) : undefined,
      }),
      deps,
    );
    const text = await res.text();
    return {
      status: res.status,
      headers: res.headers,
      body: text ? JSON.parse(text) : null,
    };
  };
  return { auth, db, deleted, logs, deps, call };
}

Deno.test("contract: actions and limits match the handler", () => {
  assertEquals(contract.read_actions, [...READ_ACTIONS]);
  assertEquals(contract.write_actions, [...WRITE_ACTIONS]);
  assertEquals(contract.limits, { ...LIMITS });
  assertEquals(contract.account_types, ["user", "tester", "reviewer"]);
  assertEquals(contract.video_url_expires_in, VIDEO_URL_EXPIRES_IN);
  assertEquals(contract.errors, ERROR_STATUS);
});

Deno.test("auth: no token / bad token 401, aal1 403, non-admin 403", async () => {
  const { call, db } = setup();
  assertEquals((await call({ action: "overview" }, null)).status, 401);
  assertEquals((await call({ action: "overview" }, "not-a-jwt")).body, {
    error: "unauthorized",
  });
  // Unknown user (GoTrue says invalid).
  assertEquals(
    (await call({ action: "overview" }, token(crypto.randomUUID()))).status,
    401,
  );
  // An admin without MFA in this session.
  for (const aal of ["aal1", ""]) {
    assertEquals(
      await call({ action: "overview" }, token(ADMIN, aal)).then((r) => r.body),
      {
        error: "mfa_required",
      },
    );
  }
  // MFA but not an admin.
  const r = await call({ action: "overview" }, token(OTHER));
  assertEquals(r.status, 403);
  assertEquals(r.body, { error: "forbidden" });
  // Not even writes are attempted, nothing audited.
  assertEquals(
    (await call({ action: "ban", user_id: U1 }, token(OTHER))).status,
    403,
  );
  assertEquals(db.audits, []);
  assertEquals((await call({ action: "overview" })).body, { users: 5 });
});

Deno.test("CORS: only the admin origin; preflight; other origins refused", async () => {
  const { call } = setup();
  const pre = await call(null, null, { method: "OPTIONS" });
  assertEquals(pre.status, 204);
  assertEquals(pre.headers.get("access-control-allow-origin"), ORIGIN);
  const evil = await call({ action: "overview" }, token(ADMIN), {
    origin: "https://evil.example.com",
  });
  assertEquals(evil.status, 403);
  assertEquals(evil.headers.get("access-control-allow-origin"), null);
  assertEquals(
    (await call({ action: "overview" }, token(ADMIN), { method: "GET" }))
      .status,
    405,
  );
});

Deno.test("every write and every view writes an audit row first", async () => {
  const { call, db, auth, deleted } = setup();
  const steps: [Record<string, unknown>, string][] = [
    [
      { action: "view_ai_content", user_id: U1, request_id: "req-1" },
      "ai.view",
    ],
    [{ action: "video_url", user_id: U1, session_id: S1 }, "video.view"],
    [{ action: "credits_add", user_id: U1, amount: 5 }, "credits.add"],
    [{ action: "credits_set", user_id: U1, amount: 30 }, "credits.set"],
    [{ action: "ban", user_id: U1 }, "user.ban"],
    [{ action: "unban", user_id: U1 }, "user.unban"],
    [{ action: "send_password_reset", user_id: U1 }, "user.password_reset"],
    [
      {
        action: "delete_user",
        user_id: U1,
        confirm_email: " User1@Example.com ",
      },
      "user.delete",
    ],
  ];
  for (const [body, audited] of steps) {
    const r = await call(body);
    assertEquals(r.status, 200, JSON.stringify(r.body));
    const last = db.audits.at(-1)!;
    assertEquals([last.action, last.admin_id, last.target_user_id], [
      audited,
      ADMIN,
      U1,
    ]);
  }
  assertEquals(db.audits.length, steps.length);
  assertEquals(auth.banned.get(U1), false);
  assertEquals(auth.resets, ["user1@example.com"]);
  assertEquals(deleted, [`r2:${U1}`, `rows:${U1}`, `user:${U1}`]);
  // The AI answer and the video URL are returned, never audited.
  for (const a of db.audits) {
    const d = JSON.stringify(a.detail);
    assert(!d.includes("Push-ups today") && !d.includes("X-Amz"), d);
  }
  // Reads are not audited.
  await call({ action: "user_detail", user_id: T1 });
  await call({ action: "list_users", search: "tester", filter: "tester" });
  assertEquals(db.audits.length, steps.length);
});

Deno.test("video link: 15 minutes, signed GET for that user's own object", async () => {
  const { call } = setup();
  const r = await call({ action: "video_url", user_id: U1, session_id: S1 });
  assertEquals(r.body.expires_in, 900);
  const url = new URL(r.body.url);
  assertEquals(url.pathname, `/${FAKE_R2.bucket}/beta/${U1}/${S1}.mp4`);
  assertEquals(url.searchParams.get("X-Amz-Expires"), "900");
  // Someone else's session id under this user: not found.
  assertEquals(
    (await call({ action: "video_url", user_id: T1, session_id: S1 })).status,
    404,
  );
  const noR2 = setup({ r2: null });
  assertEquals(
    (await noR2.call({ action: "video_url", user_id: U1, session_id: S1 }))
      .body,
    { error: "video_unavailable" },
  );
});

Deno.test("audit failure: nothing happens", async () => {
  const { call, db, auth, deleted } = setup();
  db.auditFails = true;
  for (
    const body of [
      { action: "ban", user_id: U1 },
      { action: "credits_set", user_id: U1, amount: 50 },
      { action: "send_password_reset", user_id: U1 },
      { action: "view_ai_content", user_id: U1, request_id: "req-1" },
      {
        action: "delete_user",
        user_id: U1,
        confirm_email: "user1@example.com",
      },
    ]
  ) {
    const r = await call(body);
    assertEquals([r.status, r.body], [500, { error: "audit_failed" }]);
  }
  assertEquals(auth.banned.size, 0);
  assertEquals(db.calls, []);
  assertEquals(auth.resets, []);
  assertEquals(deleted, []);
  // A created account is removed again when its audit row fails.
  const r = await call({
    action: "create_user",
    email: "new@example.com",
    password_mode: "generated",
  });
  assertEquals(r.body, { error: "audit_failed" });
  assertEquals(deleted.length, 3);
  assert(![...auth.users.values()].some((u) => u.email === "new@example.com"));
});

Deno.test("delete: confirm_email must match; never yourself", async () => {
  const { call, db, deleted } = setup();
  const r = await call({
    action: "delete_user",
    user_id: U1,
    confirm_email: "user2@example.com",
  });
  assertEquals([r.status, r.body], [400, { error: "confirm_mismatch" }]);
  assertEquals(
    (await call({ action: "delete_user", user_id: U1 })).status,
    400,
  );
  const self = await call({
    action: "delete_user",
    user_id: ADMIN,
    confirm_email: "owner@example.com",
  });
  assertEquals(self.body, { error: "self_action" });
  assertEquals((await call({ action: "ban", user_id: ADMIN })).body, {
    error: "self_action",
  });
  assertEquals(deleted, []);
  assertEquals(db.audits, []);
});

Deno.test("reset_tester: only testerK accounts; wipes, recreates, password once", async () => {
  const { call, db, deleted, auth, logs } = setup();
  const r0 = await call({ action: "reset_tester", user_id: U1 });
  assertEquals([r0.status, r0.body], [400, { error: "not_a_tester" }]);
  assertEquals(deleted, []);
  const r = await call({ action: "reset_tester", user_id: T1 });
  assertEquals(r.status, 200);
  assertEquals(r.body.email, "tester1@repcoach-ai.duckdns.org");
  assertEquals(r.body.password, PASSWORD);
  assertEquals(deleted, [`r2:${T1}`, `rows:${T1}`, `user:${T1}`]);
  assert(r.body.user_id !== T1);
  assertEquals(db.audits.map((a) => a.action), [
    "user.reset_tester",
    "user.create",
  ]);
  assertEquals(db.audits[1].detail.replaces, T1);
  assertEquals(auth.created[0].account.appMetadata, {
    repcoach_account_type: "tester",
    repcoach_beta_upload: true,
  });
  assert(!JSON.stringify(db.audits).includes(PASSWORD));
  assert(!logs.join("\n").includes(PASSWORD));
});

Deno.test("credits: add/set validated", async () => {
  const { call, db } = setup();
  assertEquals(
    (await call({ action: "credits_add", user_id: U1, amount: 1.5 })).status,
    400,
  );
  assertEquals(
    (await call({ action: "credits_set", user_id: U1, amount: -1 })).status,
    400,
  );
  assertEquals(
    (await call({ action: "credits_add", user_id: U1, amount: -3 })).body,
    { balance: 7 },
  );
  assertEquals(db.calls, [`credits:${U1}:-3:false`]);
  assertEquals(
    (await call({ action: "credits_add", user_id: "nope", amount: 1 })).status,
    400,
  );
  assertEquals(
    (await call({
      action: "credits_add",
      user_id: crypto.randomUUID(),
      amount: 1,
    })).status,
    404,
  );
});

Deno.test("rate limits: requests per minute and accounts per hour → 429", async () => {
  const { call, db, auth } = setup();
  db.rateAllowed = false;
  assertEquals((await call({ action: "overview" })).body, {
    error: "rate_limited",
  });
  db.rateAllowed = true;
  for (let i = 0; i < LIMITS.accountsPerHour; i++) {
    db.audits.push({
      admin_id: ADMIN,
      action: "user.create",
      target_user_id: null,
      detail: {},
    });
  }
  const r = await call({ action: "create_testers", count: 1 });
  assertEquals([r.status, r.body], [429, { error: "rate_limited" }]);
  assertEquals(
    (await call({ action: "create_user", email: "x@example.com" })).status,
    429,
  );
  assertEquals(auth.created.length + auth.invited.length, 0);
});

Deno.test("create_user: admin type refused; invite mode returns no password", async () => {
  const { call, auth, db } = setup();
  for (const type of ["admin", "superuser", 3]) {
    assertEquals(
      (await call({ action: "create_user", email: "a@example.com", type }))
        .body,
      { error: "invalid_type" },
    );
  }
  assertEquals(
    (await call({ action: "create_user", email: "not an email" })).status,
    400,
  );
  const r = await call({
    action: "create_user",
    email: " New@Example.com ",
    password_mode: "invite",
  });
  assertEquals(r.status, 200);
  assertEquals(r.body.mode, "invite");
  assertEquals("password" in r.body, false);
  assertEquals(auth.invited.map((a) => a.email), ["new@example.com"]);
  assertEquals(auth.created, []);
  assertEquals(db.audits.at(-1)!.detail, {
    type: "user",
    mode: "invite",
    beta_upload: true,
    sample_history: false,
    credits: null,
  });
  // Same email again: 409.
  assertEquals(
    (await call({ action: "create_user", email: "new@example.com" })).body,
    { error: "email_taken" },
  );
});

Deno.test("create_user generated: password once, never in audit, logs or console", async () => {
  const printed: string[] = [];
  const saved = { log: console.log, error: console.error, warn: console.warn };
  const capture = (...a: unknown[]) => printed.push(a.map(String).join(" "));
  console.log = console.error = console.warn = capture;
  try {
    // Real random passwords and the default console logger.
    const { call, db, auth } = setup({
      password: undefined,
      log: (event, fields) => console.log(JSON.stringify({ event, ...fields })),
    });
    const r = await call({
      action: "create_user",
      email: "reviewer-x@repcoach-ai.duckdns.org",
      type: "reviewer",
      password_mode: "generated",
      credits: 40,
      beta_upload: false,
      sample_history: true,
    });
    assertEquals(r.status, 200);
    const pw: string = r.body.password;
    assertEquals(pw.length, 20);
    assertEquals(auth.created[0].password, pw);
    assertEquals(auth.created[0].account.appMetadata, {
      repcoach_account_type: "reviewer",
      repcoach_beta_upload: false,
    });
    assertEquals(db.calls, [`credits:${r.body.user_id}:40:true`]);
    assertEquals(db.seeded, [{
      userId: r.body.user_id,
      workouts: 5,
      plans: 1,
    }]);
    const audit = JSON.stringify(db.audits);
    assert(!audit.includes(pw), "password in audit");
    assert(audit.includes('"sample_history":true'));
    assert(printed.length > 0, "nothing logged");
    assert(!printed.join("\n").includes(pw), "password in console");
  } finally {
    Object.assign(console, saved);
  }
});

Deno.test("create_testers: numbering continues after existing testers", async () => {
  const { call, db, auth, logs } = setup({ password: strongPassword });
  const r = await call({ action: "create_testers", count: 2 });
  assertEquals(r.status, 200);
  assertEquals(r.body.accounts.map((a: { email: string }) => a.email), [
    "tester4@repcoach-ai.duckdns.org",
    "tester5@repcoach-ai.duckdns.org",
  ]);
  const passwords = r.body.accounts.map((a: { password: string }) =>
    a.password
  );
  assertEquals(new Set(passwords).size, 2);
  assertEquals(db.audits.map((a) => a.action), ["user.create", "user.create"]);
  for (const pw of passwords) {
    assert(!JSON.stringify(db.audits).includes(pw));
    assert(!logs.join("\n").includes(pw));
  }
  assertEquals(auth.created.map((c) => c.account.userMetadata.repcoach_demo), [
    true,
    true,
  ]);
  assertEquals(
    (await call({
      action: "create_testers",
      count: LIMITS.testersPerBatch + 1,
    }))
      .status,
    400,
  );
  assertEquals(
    (await call({ action: "create_testers", count: 0 })).status,
    400,
  );
});

Deno.test("strong passwords: 20 chars, all four classes, random", () => {
  const all = new Set<string>();
  for (let i = 0; i < 200; i++) {
    const p = strongPassword();
    assertEquals(p.length, 20);
    assert(/[A-Z]/.test(p) && /[a-z]/.test(p) && /[0-9]/.test(p), p);
    assert(/[-_.!]/.test(p), p);
    all.add(p);
  }
  assertEquals(all.size, 200);
});

Deno.test("bad requests: unknown action, bad body, bad filter", async () => {
  const { call } = setup();
  assertEquals((await call({ action: "drop_tables" })).status, 400);
  assertEquals((await call([1, 2])).status, 400);
  assertEquals((await call({ action: "list_users", filter: "x" })).status, 400);
  assertEquals((await call({ action: "list_users", limit: 500 })).status, 400);
  assertEquals(
    (await call({ action: "view_ai_content", user_id: U1, request_id: "nope" }))
      .status,
    404,
  );
});

Deno.test("create_user: generated password is the default", async () => {
  const { call, auth } = setup();
  const r = await call({ action: "create_user", email: "d@example.com" });
  assertEquals(r.status, 200);
  assertEquals(r.body.mode, "generated");
  assertEquals(typeof r.body.password, "string");
  assertEquals(auth.invited, []);
});
