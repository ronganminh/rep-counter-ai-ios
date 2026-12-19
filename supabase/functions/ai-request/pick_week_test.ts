// BR-05 PR C (L-D67): KIND_COST, the daily pick (0 credits, once a day,
// kept answer), the week plan (1 credit, per-day checks), the monthly limit
// counting daily picks, and logs without content (AC8, AC9).
import { assert, assertEquals, assertFalse } from "../_shared/assert.ts";
import contract from "../../contracts/credits.json" with { type: "json" };
import {
  type AiRequestDeps,
  type CreditState,
  type DailyPickClaim,
  handleAiRequest,
  KIND_COST,
  KINDS_V2,
  type ProviderPrompt,
  type UsageCounts,
} from "./handler.ts";
import {
  checkDailyPick,
  checkWeekPlan,
  type DailyPick,
  maxIncrease,
  withinStep,
} from "./pick_week.ts";
import { JSON_SCHEMAS } from "./schema.ts";
import { systemPrompt } from "./prompts.ts";

const edge = contract.edge_functions["ai-request"];

const today = {
  targets: [
    { exercise_id: "push_up", sets: 3, reps: 12 },
    { exercise_id: "plank", sets: 2, seconds: 30 },
  ],
};

const pickJson = {
  exercise_id: "push_up",
  sets: 3,
  reps: 13,
  seconds: null,
  rest_seconds: 75,
  reason: "You held 12 reps in every set on Monday, so add 1 today.",
};

const week = [
  {
    date: "2026-12-21",
    targets: [{ exercise_id: "push_up", sets: 3, reps: 12 }],
  },
  { date: "2026-12-22", targets: [] },
  {
    date: "2026-12-23",
    targets: [{ exercise_id: "push_up", sets: 3, reps: 12 }],
  },
  {
    date: "2026-12-24",
    targets: [{ exercise_id: "plank", sets: 2, seconds: 30 }],
  },
  { date: "2026-12-25", targets: [] },
  { date: "2026-12-26", targets: [] },
  { date: "2026-12-27", targets: [] },
];

const weekJson = {
  days: [
    {
      date: "2026-12-21",
      current: [],
      suggested: [{ exercise_id: "push_up", sets: 3, reps: 13, seconds: null }],
      move_to: null,
      rest: false,
    },
    {
      date: "2026-12-23",
      current: [],
      suggested: [],
      move_to: "2026-12-22",
      rest: false,
    },
    {
      date: "2026-12-24",
      current: [],
      // +100 %: dropped, the day keeps its target.
      suggested: [{ exercise_id: "plank", sets: 2, reps: null, seconds: 60 }],
      move_to: "2026-12-21", // has a session: not a free day
      rest: true, // a session day is never turned into rest
    },
  ],
  summary: "Three sessions with 1 more push-up rep on Monday.",
};

/**
 * The ledger and the day table of 20261219000100_ai_daily_pick_week_plan.sql
 * in memory: prices, duplicates, refunds of what was taken, usage counts.
 */
function world(over: Partial<AiRequestDeps> = {}, answer: unknown = pickJson) {
  let balance = 10;
  const ledger = new Map<
    string,
    { kind: string; amount: number; refunded: boolean }
  >();
  const days = new Map<
    string,
    { requestId: string; answer: DailyPick | null }
  >();
  const prompts: ProviderPrompt[] = [];
  const logs: string[] = [];
  const state = (): CreditState => ({
    balance,
    weekly_allowance: 10,
    week_start: "2026-12-14",
    pro: false,
  });
  const day = "2026-12-19";
  const d: AiRequestDeps = {
    getUserId: () => Promise.resolve("user-1"),
    providerConfigured: true,
    consume(_u, id, kind, amount) {
      if (ledger.has(id)) {
        return Promise.resolve({ ...state(), status: "duplicate" as const });
      }
      if (balance < amount) {
        return Promise.resolve({ ...state(), status: "insufficient" as const });
      }
      ledger.set(id, { kind, amount, refunded: false });
      balance -= amount;
      return Promise.resolve({ ...state(), status: "charged" as const });
    },
    refund(_u, id) {
      const c = ledger.get(id);
      if (!c || c.refunded) {
        return Promise.resolve({ ...state(), refunded: false });
      }
      c.refunded = true;
      balance += c.amount;
      return Promise.resolve({ ...state(), refunded: true });
    },
    dailyPick: {
      claim(_u, requestId): Promise<DailyPickClaim> {
        const row = days.get(day);
        if (!row) {
          days.set(day, { requestId, answer: null });
          return Promise.resolve({ status: "claimed", balance });
        }
        return Promise.resolve(
          row.answer
            ? { status: "cached", answer: { ...row.answer }, balance }
            : { status: "used", balance },
        );
      },
      save(_u, requestId, a) {
        const row = days.get(day);
        if (row?.requestId === requestId && !row.answer) row.answer = a;
        return Promise.resolve();
      },
      release(_u, requestId) {
        if (days.get(day)?.requestId === requestId && !days.get(day)!.answer) {
          days.delete(day);
        }
        return Promise.resolve();
      },
    },
    complete(p) {
      prompts.push(p);
      return Promise.resolve({
        text: JSON.stringify(answer),
        provider: "groq",
        fallback: false,
      });
    },
    usage(): Promise<UsageCounts> {
      const live = [...ledger.values()].filter((c) => !c.refunded);
      return Promise.resolve({
        user_today: live.filter((c) => c.kind !== "daily_pick").length,
        total_month: live.length + monthBefore,
      });
    },
    limits: { perUserDaily: 30, monthlyTotal: 5000 },
    log: (e, f) => logs.push(JSON.stringify({ e, ...f })),
    ...over,
  };
  let monthBefore = 0;
  return {
    d,
    prompts,
    logs,
    days,
    ledger,
    balance: () => balance,
    setMonth: (n: number) => (monthBefore = n),
  };
}

const req = (body: Record<string, unknown>) =>
  new Request("http://x/ai-request", {
    method: "POST",
    headers: { authorization: "Bearer good" },
    body: JSON.stringify({ locale: "en", version: 2, ...body }),
  });
const pickReq = (id: string, extra: Record<string, unknown> = {}) =>
  req({ request_id: id, kind: "daily_pick", context: { today }, ...extra });
const weekReq = (id: string) =>
  req({ request_id: id, kind: "week_plan", context: { week } });

Deno.test("KIND_COST: daily_pick 0, every other kind 1 (DN-3 = B)", () => {
  for (const k of KINDS_V2) {
    assertEquals(KIND_COST[k], k === "daily_pick" ? 0 : 1, k);
  }
  assertEquals(KIND_COST.advanced_analysis, 1);
  assertEquals(edge.kind_cost, { daily_pick: 0, default: 1 });
  assertEquals([...KINDS_V2], edge.kinds_v2);
  assertEquals(
    contract.service_functions.ai_credit_consume.params,
    ["p_user", "p_request_id", "p_kind", "p_amount"],
  );
});

Deno.test("consume gets the price of the kind", async () => {
  const seen: [string, number][] = [];
  const w = world();
  const consume = w.d.consume;
  w.d.consume = (u, id, kind, amount) => {
    seen.push([kind, amount]);
    return consume(u, id, kind, amount);
  };
  await handleAiRequest(pickReq("p-1"), w.d);
  w.d.complete = () => Promise.resolve(JSON.stringify(weekJson));
  await handleAiRequest(weekReq("w-1"), w.d);
  assertEquals(seen, [["daily_pick", 0], ["week_plan", 1]]);
});

Deno.test("AC8 daily_pick twice the same day: provider once, balance unchanged", async () => {
  const w = world();
  const first = await handleAiRequest(pickReq("p-1"), w.d);
  assertEquals(first.status, 200);
  const a = await first.json();
  assertEquals(a.cached, false);
  assertEquals(a.balance, 10);
  assertEquals(a.text, pickJson.reason);
  assertEquals(a.data, pickJson);
  assertEquals(
    Object.keys(a).sort(),
    [...edge.response_v2.filter((k) => k !== "memory"), "cached"].sort(),
  );
  assertEquals(Object.keys(a.data).sort(), [...edge.daily_pick.data].sort());

  // A second request (new id, e.g. after a reinstall) gets the kept answer.
  const second = await handleAiRequest(pickReq("p-2"), w.d);
  assertEquals(second.status, 200);
  const b = await second.json();
  assertEquals(b.cached, true);
  assertEquals(b.data, a.data);
  assertEquals(b.request_id, "p-2");
  assertEquals(w.prompts.length, 1, "one provider call per day");
  assertEquals(w.balance(), 10, "the daily pick is free");
  assertFalse(w.ledger.has("p-2"), "a cached answer is not a request");

  // The prompt: today's targets, the free pick task, the JSON shape.
  const p = w.prompts[0];
  assertEquals(p.kind, "daily_pick");
  assertEquals((p.context as Record<string, unknown>)["today"], today);
  const system = systemPrompt(2, "daily_pick", "vi");
  assert(system.includes("context.today.targets"));
  assert(system.includes('"rest_seconds": 0-600, "reason": string'));
});

Deno.test("daily_pick: failure uses the day; nothing sent gives it back", async () => {
  // The provider fails: refunded (nothing to give back), no second call today.
  const down = world({ complete: () => Promise.reject(new Error("down")) });
  assertEquals((await handleAiRequest(pickReq("p-1"), down.d)).status, 502);
  assertEquals(down.balance(), 10);
  assert(down.ledger.get("p-1")!.refunded, "leaves the usage counts");
  const again = await handleAiRequest(pickReq("p-2"), down.d);
  assertEquals(again.status, 429);
  assertEquals(await again.json(), {
    error: "limit_reached",
    scope: "daily_pick",
  });
  assertEquals(edge.daily_pick.used_today.scope, "daily_pick");

  // An invalid answer: 422, refunded, the day is used.
  const bad = world({}, { ...pickJson, reason: "Great job, keep it up!" });
  const res = await handleAiRequest(pickReq("p-1"), bad.d);
  assertEquals(res.status, 422);
  assertEquals(await res.json(), { error: "invalid_answer", balance: 10 });
  assertEquals(bad.days.get("2026-12-19")!.answer, null);
  assert(bad.logs.some((l) => l.includes("banned_phrase")));
  assertFalse(bad.logs.some((l) => l.includes("Great job")), "AC9");

  // The monthly limit stops it before the provider: the day is given back.
  const full = world({ limits: { perUserDaily: 30, monthlyTotal: 3 } });
  full.setMonth(3);
  const r = await handleAiRequest(pickReq("p-1"), full.d);
  assertEquals(r.status, 429);
  assertEquals((await r.json()).scope, "monthly_total");
  assertEquals(full.prompts.length, 0);
  assertEquals(full.days.size, 0, "released");
  full.setMonth(0);
  assertEquals((await handleAiRequest(pickReq("p-2"), full.d)).status, 200);

  // Not wired: refused before anything.
  const none = world({ dailyPick: undefined });
  assertEquals((await handleAiRequest(pickReq("p-1"), none.d)).status, 503);
});

Deno.test("AC8 the monthly limit counts daily_pick; the daily limit does not", async () => {
  const w = world({ limits: { perUserDaily: 1, monthlyTotal: 2 } });
  // One daily pick: counts for the month, not for the user's day.
  assertEquals((await handleAiRequest(pickReq("p-1"), w.d)).status, 200);
  const usage = await w.d.usage!("user-1");
  assertEquals(usage, { user_today: 0, total_month: 1 });
  // A week plan still fits the per-user daily limit of 1 ...
  w.d.complete = () => Promise.resolve(JSON.stringify(weekJson));
  assertEquals((await handleAiRequest(weekReq("w-1"), w.d)).status, 200);
  // ... and now the month (pick + week = 2) is full for every kind.
  const r = await handleAiRequest(weekReq("w-2"), w.d);
  assertEquals(r.status, 429);
  assertEquals((await r.json()).scope, "monthly_total");
  // The daily pick is not stopped by the per-user daily limit alone.
  const d = world({ limits: { perUserDaily: 1, monthlyTotal: 0 } });
  d.d.usage = () => Promise.resolve({ user_today: 5, total_month: 0 });
  assertEquals((await handleAiRequest(pickReq("p-1"), d.d)).status, 200);
});

Deno.test("AC8 week_plan charges exactly 1; checked per day", async () => {
  const w = world({}, weekJson);
  const res = await handleAiRequest(weekReq("w-1"), w.d);
  assertEquals(res.status, 200);
  assertEquals(w.balance(), 9, "exactly 1");
  const body = await res.json();
  assertEquals(body.balance, 9);
  assertFalse("cached" in body);
  assertEquals(body.text, weekJson.summary);
  assertEquals(Object.keys(body.data).sort(), [...edge.week_plan.data].sort());
  const days = body.data.days;
  assertEquals(days.map((d: { date: string }) => d.date), [
    "2026-12-21",
    "2026-12-23",
    "2026-12-24",
  ]);
  assertEquals(Object.keys(days[0]).sort(), [...edge.week_plan.day].sort());
  // current comes from the app's data, not from the model.
  assertEquals(days[0].current, [
    { exercise_id: "push_up", sets: 3, reps: 12, seconds: null },
  ]);
  assertEquals(days[0].suggested[0].reps, 13);
  assertEquals(days[1].move_to, "2026-12-22");
  assertEquals(days[2].suggested, [], "+100 % dropped");
  assertEquals(days[2].move_to, null, "a day with a session is not free");
  assertEquals(days[2].rest, false);

  // The same id again: no second charge.
  assertEquals((await handleAiRequest(weekReq("w-1"), w.d)).status, 409);
  assertEquals(w.balance(), 9);

  // An answer that cannot be used is refunded: 422 and the balance back.
  const bad = world({}, { days: "soon", summary: "x" });
  const r = await handleAiRequest(weekReq("w-1"), bad.d);
  assertEquals(r.status, 422);
  assertEquals(await r.json(), { error: "invalid_answer", balance: 10 });
  assertEquals(bad.balance(), 10, "refunded");

  // No credit left: refused before the provider.
  const poor = world();
  for (let i = 0; i < 10; i++) {
    await poor.d.consume("user-1", `x-${i}`, "coach_chat", 1);
  }
  const p = await handleAiRequest(weekReq("w-9"), poor.d);
  assertEquals(p.status, 402);
  assertEquals(poor.prompts.length, 0);
  // ... while the free pick still works at 0 credits.
  assertEquals((await handleAiRequest(pickReq("p-1"), poor.d)).status, 200);
  assertEquals(poor.balance(), 0);
});

Deno.test("bodies: daily_pick needs today's targets, week_plan the days", async () => {
  const w = world();
  const status = async (body: Record<string, unknown>) =>
    (await handleAiRequest(req({ request_id: "b-1", ...body }), w.d)).status;
  assertEquals(await status({ kind: "daily_pick", context: {} }), 400);
  assertEquals(
    await status({ kind: "daily_pick", context: { today: { targets: [] } } }),
    400,
  );
  assertEquals(await status({ kind: "week_plan", context: { week: [] } }), 400);
  assertEquals(
    await status({
      kind: "week_plan",
      context: { week: [{ date: "monday" }] },
    }),
    400,
  );
  // v1 does not know the new kinds.
  assertEquals(
    await status({ kind: "daily_pick", context: { today }, version: 1 }),
    400,
  );
  assertEquals(w.prompts.length, 0);
});

Deno.test("checkDailyPick: number, banned list, length, today's exercises, step", () => {
  const ok = checkDailyPick(pickJson, { today }, "en");
  assertEquals(ok.rules, []);
  assertEquals(ok.pick!.reps, 13);
  const rules = (v: Record<string, unknown>, locale: "en" | "vi" = "en") =>
    checkDailyPick({ ...pickJson, ...v }, { today }, locale).rules;
  assertEquals(rules({ reason: "Add one rep today." }), [
    "reason_needs_number",
  ]);
  assert(
    rules({ reason: "Perfect, 13 reps today." }).includes("banned_phrase"),
  );
  assert(rules({ reason: `${"1".repeat(161)}` }).includes("too_long"));
  assert(
    rules({ reason: "Do 13 reps. Rest 75 s." }).includes("multiple_sentences"),
  );
  assert(rules({ reason: "Do 13 reps 💪" }).includes("emoji"));
  assert(rules({ reason: "Do 13 reps!" }).includes("exclamation"));
  assertEquals(rules({ exercise_id: "squat" }), ["unknown_exercise"]);
  assertEquals(rules({ reps: 20 }), ["target_out_of_range"]);
  assertEquals(rules({ sets: 5 }), ["target_out_of_range"]);
  assertEquals(rules({ reps: null, seconds: 30 }), ["unknown_exercise"]);
  assertEquals(rules({ reps: 8 }), [], "lowering is fine");
  // VI, also in decomposed form (NFD), like the review check.
  const vi = "Thứ Hai bạn giữ 12 rep mỗi set, hôm nay thêm 1 rep.";
  assertEquals(rules({ reason: vi }, "vi"), []);
  assertEquals(rules({ reason: vi.normalize("NFD") }, "vi"), []);
  assertEquals(
    checkDailyPick(
      { ...pickJson, reason: vi.normalize("NFD") },
      { today },
      "vi",
    )
      .pick!.reason,
    vi,
  );
  assertEquals(rules({ reason: vi }, "en"), ["language"]);
  assertEquals(checkDailyPick("nope", { today }, "en").rules, ["invalid_json"]);
  assertEquals(
    checkDailyPick({ ...pickJson, rest_seconds: 900 }, { today }, "en").rules,
    ["invalid_json"],
  );
});

Deno.test("checkWeekPlan and the step rule", () => {
  assertEquals(maxIncrease(12), 14);
  assertEquals(maxIncrease(30), 33);
  assertEquals(maxIncrease(5), 6);
  const t = { exercise_id: "push_up", sets: 3, reps: 12, seconds: null };
  assert(withinStep(t, { ...t, reps: 14, sets: 4 }));
  assertFalse(withinStep(t, { ...t, reps: 15 }));
  assertFalse(withinStep(t, { ...t, reps: null, seconds: 12 }));
  const r = checkWeekPlan(weekJson, { week }, "en");
  assertEquals(r.rules, []);
  // Unknown dates are left out; a second move to the same free day is not.
  const twice = checkWeekPlan(
    {
      days: [
        { date: "2026-12-21", suggested: [], move_to: "2026-12-22" },
        { date: "2026-12-23", suggested: [], move_to: "2026-12-22" },
        { date: "2027-01-01", suggested: [], move_to: null },
      ],
      summary: "Move Monday to Tuesday for 1 extra rest day.",
    },
    { week },
    "en",
  );
  assertEquals(twice.plan!.days.map((d) => d.move_to), ["2026-12-22", null]);
  assertEquals(
    checkWeekPlan({ days: [], summary: "1 week." }, { week }, "en").rules,
    ["no_days"],
  );
  assert(
    checkWeekPlan({ ...weekJson, summary: "Amazing week!" }, { week }, "en")
      .rules.includes("banned_phrase"),
  );
});

Deno.test("schemas: daily_pick and week_plan close every object", () => {
  for (const kind of ["daily_pick", "week_plan"] as const) {
    const walk = (s: Record<string, unknown>) => {
      if (s["type"] === "object") {
        assertEquals(s["additionalProperties"], false, kind);
        assertEquals(
          [...(s["required"] as string[])].sort(),
          Object.keys(s["properties"] as object).sort(),
          kind,
        );
        for (const p of Object.values(s["properties"] as object)) walk(p);
      }
      if (s["items"]) walk(s["items"] as Record<string, unknown>);
    };
    walk(JSON_SCHEMAS[kind]!);
  }
  assertEquals(
    Object.keys(
      (JSON_SCHEMAS.daily_pick!["properties"]) as Record<string, unknown>,
    ).sort(),
    [...edge.daily_pick.data].sort(),
  );
});

Deno.test("AC9 logs: kind and outcome only, no content, numbers or user", async () => {
  const w = world();
  await handleAiRequest(pickReq("p-1"), w.d);
  await handleAiRequest(pickReq("p-2"), w.d);
  w.d.complete = () => Promise.resolve(JSON.stringify(weekJson));
  await handleAiRequest(weekReq("w-1"), w.d);
  const all = w.logs.join("\n");
  for (const secret of ["user-1", "push_up", "Monday", "13", "2026-12-2"]) {
    assertFalse(all.includes(secret), secret);
  }
  assert(all.includes('"outcome":"cached"'));
});
