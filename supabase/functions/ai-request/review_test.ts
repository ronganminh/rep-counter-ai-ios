// BR-05 PR B: workout_review v3 (docs/product/06_COACH_REVIEW_STANDARD.md,
// docs/product/briefs/BR-05_DEV.md). Schema v3, the 06 §6 check on the
// shared fixtures (the app's Dart validator must give the same verdicts:
// rep_counter_app/test/features/coach/coach_review_test.dart), the 20
// samples with fake provider answers, one repair call then refund (AC6), the
// target guard, and logs without content (AC9).
import {
  assert,
  assertEquals,
  assertFalse,
  assertStringIncludes,
} from "../_shared/assert.ts";
import contract from "../../contracts/credits.json" with { type: "json" };
import contractRules from "../../contracts/coach_review_rules.json" with {
  type: "json",
};
import appRules from "../../../rep-counter-ai-main/rep_counter_app/assets/coach/coach_review_rules.json" with {
  type: "json",
};
import examples from "./fixtures/review_examples.json" with { type: "json" };
import samplesFile from "./fixtures/review_samples.json" with {
  type: "json",
};
import {
  type AiRequestDeps,
  checkReview,
  type CreditState,
  handleAiRequest,
  type Locale,
  type ProviderPrompt,
  retryId,
} from "./handler.ts";
import { neutralPrompt, PT_RULES, REVIEW_EXAMPLE } from "./prompts.ts";
import {
  allowedNumbers,
  numberAllowed,
  parseNumbers,
  type ReviewLines,
  reviewViolations,
  RULES,
  SERVER_RULES,
  SHARED_RULES,
} from "./review.ts";
import { JSON_SCHEMAS, outputShape } from "./schema.ts";

const edge = contract.edge_functions["ai-request"];
const LOCALES: Locale[] = ["en", "vi"];
type Ctx = Record<string, unknown>;

// ------------------------------------------------------------ rules file

// The deployed bundle holds only supabase/functions, so the function reads a
// copy of supabase/contracts/coach_review_rules.json kept in its folder. CI
// runs `deno test --no-remote` without --allow-read: the parsed files must be
// equal there; with read access (`deno test -A`) the bytes are compared too.
Deno.test("rules: the function's copy matches the contract and the app asset", async () => {
  assertEquals(RULES, contractRules);
  assertEquals(RULES, appRules);
  assertEquals(RULES.limits, { sentences: 3, chars_per_sentence: 160 });
  const here = new URL(".", import.meta.url);
  const status = await Deno.permissions.query({
    name: "read",
    path: new URL("../../..", here),
  });
  if (status.state !== "granted") return;
  const read = (p: string) => Deno.readTextFile(new URL(p, here));
  const copy = await read("./coach_review_rules.json");
  assertEquals(copy, await read("../../contracts/coach_review_rules.json"));
  assertEquals(
    copy,
    await read(
      "../../../rep-counter-ai-main/rep_counter_app/assets/coach/coach_review_rules.json",
    ),
  );
});

// ----------------------------------------------------------- schema v3

Deno.test("schema v3: closed, every field required, next_action from the rules", () => {
  const s = JSON_SCHEMAS.workout_review as {
    additionalProperties: boolean;
    required: string[];
    properties: Record<string, { enum?: string[] }>;
  };
  assertEquals(s.additionalProperties, false);
  assertEquals(s.required, [
    "compare",
    "good",
    "next",
    "next_action",
    "next_session",
  ]);
  assertEquals(Object.keys(s.properties).sort(), [...s.required].sort());
  assertEquals(s.properties.next_action.enum, RULES.next_action);
  assertEquals(edge.workout_review.next_action, RULES.next_action);
  for (const a of RULES.next_action) {
    assertStringIncludes(outputShape("workout_review"), `"${a}"`);
  }
  assertEquals(edge.errors["422"], "invalid_answer");
  assertEquals(edge.workout_review.review_version, 3);
});

// ------------------------------------------- 06 §4 examples (AC3, EN + VI)

const lines = (
  a: {
    compare: string;
    good: string;
    next: string;
    next_action: string | null;
  },
  nextSession: ReviewLines["next_session"],
): ReviewLines => ({ ...a, next_session: nextSession });

const contexts = examples.good[0].context;

Deno.test("validator: accepts T1-T5 in both locales", () => {
  for (const e of examples.good) {
    for (const loc of LOCALES) {
      const v = reviewViolations(
        lines(e.answers[loc], e.next_session),
        e.context[loc] as Ctx,
        loc,
      );
      assertEquals(v, [], `${e.id} ${loc}`);
    }
  }
});

Deno.test("validator: rejects X1-X5 in both locales, with the expected rules", () => {
  for (const e of examples.bad) {
    for (const loc of LOCALES) {
      const v = reviewViolations(
        lines(e.answers[loc], e.next_session),
        contexts[loc] as Ctx,
        loc,
      );
      assert(v.length > 0, `${e.id} ${loc} accepted`);
      for (const rule of e.expected_violations) {
        assert(
          v.includes(rule as typeof v[number]),
          `${e.id} ${loc}: ${rule} missing from ${v}`,
        );
      }
    }
  }
});

Deno.test("validator: each rule on its own", () => {
  const t1 = examples.good[0];
  const base = (loc: Locale) => lines(t1.answers[loc], t1.next_session);
  const check = (r: ReviewLines, loc: Locale = "en", ctx?: Ctx) =>
    reviewViolations(r, ctx ?? (t1.context[loc] as Ctx), loc);
  const en = base("en");
  assertEquals(check({ ...en, good: "x".repeat(161) }), ["too_long"]);
  assertEquals(
    check({ ...en, good: "You held 11 reps. Then 9 on Monday." }),
    ["multiple_sentences"],
  );
  assertEquals(check({ ...en, good: "Your last set held 11 reps 💪." }), [
    "emoji",
  ]);
  assertEquals(check({ ...en, good: "Your last set held 11 reps!" }), [
    "exclamation",
  ]);
  assertEquals(check({ ...en, good: "Your last set held 11 reps, AWESOME." }), [
    "banned_phrase",
  ]);
  // Whole words only: "fat" is banned, "fatigue" is not.
  assertEquals(
    check({ ...en, good: "Your last set held 11 reps despite fatigue." }),
    [],
  );
  assertEquals(check({ ...en, good: "Your last set held 16 reps." }), [
    "number_not_allowed",
  ]);
  assertEquals(check({ ...en, good: "Set cuối giữ được 11 rep." }), [
    "language",
  ]);
  assertEquals(
    check({ ...base("vi"), good: "Your last set held 11 reps." }, "vi"),
    [
      "language",
    ],
  );
  assertEquals(check({ ...en, compare: "More push-ups than Monday." }), [
    "compare_needs_number",
  ]);
  assertEquals(check({ ...en, next_action: "rest_day" }), [
    "next_action_unknown",
  ]);
  assertEquals(
    check({
      ...en,
      next: "Next time go a little deeper.",
      next_action: "same",
    }),
    ["next_needs_number_or_action"],
  );
  assertEquals(
    check({
      ...en,
      next: "Next time go a little deeper.",
      next_action: "depth",
    }),
    [],
  );
  // Sample 8: rest not measured, so sentence 1 does not talk about rest.
  const s8 = samples.find((s) => s.id === 8)!;
  const ctx8 = { workout: s8.workout, previous: s8.previous } as Ctx;
  assertEquals(
    check(
      {
        ...base("vi"),
        compare: "Hôm nay 34 rep, nghỉ ít hơn lần trước.",
        good: "Set đầu đạt 12 rep.",
        next: "Buổi sau làm 3 × 12.",
        next_session: [{ sets: 3, reps: 12, seconds: null, rest_seconds: 60 }],
      },
      "vi",
      ctx8,
    ),
    ["rest_not_measured"],
  );
});

Deno.test("numbers: data, differences, rounded %, targets and 0 only", () => {
  const ctx = contexts.en;
  const allowed = allowedNumbers(
    ctx.workout as Ctx,
    ctx.previous as Ctx,
    [{ sets: 3, reps: 13, seconds: null, rest_seconds: 75 }],
  );
  for (const n of [36, 32, 4, 2.1, 2.4, 0.3, 75, 90, 15, 13, 0, 11, 9, 2]) {
    assert(numberAllowed(n, allowed), String(n));
  }
  // 36 vs 32 is +12.5 %: 12.5, 13 (rounded) and 12.5 → "12,5" all pass.
  assert(numberAllowed(12.5, allowed));
  assert(numberAllowed(13, allowed));
  for (const n of [40, 30, 6, 20, 16]) {
    assertFalse(numberAllowed(n, allowed), String(n));
  }
  assertEquals(parseNumbers("2,1 giây và 3 × 13, 75"), [2.1, 3, 13, 75]);
});

// -------------------------------------------------------- the 20 samples

interface Sample {
  id: number;
  locale: string;
  workout: Ctx;
  previous: Ctx | null;
  plan: Ctx;
  accepted_compare?: Record<Locale, string[]>;
}
const samples = samplesFile.samples as unknown as Sample[];

const fmt = (v: number, loc: Locale) => {
  const s = String(Math.round(v * 10) / 10);
  return loc === "vi" ? s.replace(".", ",") : s;
};

/** A valid answer built from a sample's own numbers (what a good PT writes). */
function validAnswer(s: Sample, loc: Locale) {
  const w = s.workout as {
    reps: number;
    sets: number;
    avg_rep_sec?: number;
    has_enough_data?: boolean;
    set_reps?: number[];
    rest_avg_sec?: number;
  };
  const p = s.previous as { reps: number } | null;
  const pace = w.has_enough_data && typeof w.avg_rep_sec === "number"
    ? w.avg_rep_sec
    : null;
  const vi = loc === "vi";
  let compare = p
    ? vi
      ? `Hôm nay ${w.reps} rep so với ${p.reps} rep lần trước`
      : `${w.reps} reps today against ${p.reps} last time`
    : vi
    ? `Buổi đầu tiên: ${w.sets} set, ${w.reps} rep`
    : `First workout logged: ${w.sets} sets, ${w.reps} reps`;
  if (pace !== null) {
    compare += vi
      ? `, nhịp ${fmt(pace, loc)} giây/rep`
      : `, at ${fmt(pace, loc)} s per rep`;
  }
  if (typeof w.rest_avg_sec === "number") {
    compare += vi
      ? `, nghỉ ${w.rest_avg_sec} giây`
      : `, with ${w.rest_avg_sec} s rest`;
  }
  const best = w.set_reps?.length ? Math.max(...w.set_reps) : null;
  const good = best !== null
    ? vi
      ? `Set tốt nhất của bạn đạt ${best} rep.`
      : `Your best set reached ${best} reps.`
    : vi
    ? `Bạn hoàn thành ${w.sets} set.`
    : `You finished ${w.sets} sets.`;
  const reps = best ?? Math.max(1, Math.round(w.reps / w.sets));
  const target = {
    exercise_id: String(s.workout["exercise"]),
    sets: w.sets,
    reps,
    seconds: null,
    rest_seconds: w.rest_avg_sec ?? 60,
    change: "maintain",
    note: "",
  };
  const next = vi
    ? `Buổi sau giữ ${w.sets} × ${reps}.`
    : `Next time keep ${w.sets} × ${reps}.`;
  return {
    compare: `${compare}.`,
    good,
    next,
    next_action: "same",
    next_session: [target],
  };
}

const sampleContext = (s: Sample): Ctx => ({
  workout: s.workout,
  previous: s.previous,
  ...s.plan,
});

Deno.test("samples: 20 × 2 built answers pass, a made-up number fails", () => {
  assertEquals(samples.length, 20);
  for (const s of samples) {
    for (const loc of LOCALES) {
      const a = validAnswer(s, loc);
      const { review, rules } = checkReview(
        JSON.stringify(a),
        sampleContext(s),
        loc,
      );
      assert(review);
      assertEquals(rules, [], `sample ${s.id} ${loc}: ${a.compare}`);
      const made = checkReview(
        JSON.stringify({ ...a, compare: a.compare.replace(/\d+/, "4321") }),
        sampleContext(s),
        loc,
      );
      assert(
        made.rules.includes("number_not_allowed"),
        `sample ${s.id} ${loc}`,
      );
    }
  }
});

Deno.test("sample 18: 1.95 s may be written 1.95, 1,95, 2 or 2,0", () => {
  const s = samples.find((x) => x.id === 18)!;
  for (const loc of LOCALES) {
    const a = validAnswer(s, loc);
    for (const compare of s.accepted_compare![loc]) {
      const v = reviewViolations({ ...a, compare }, sampleContext(s), loc);
      assertEquals(v, [], `${loc}: ${compare}`);
    }
  }
});

// ------------------------------------------------------------- prompts

Deno.test("prompts: three-sentence rules, banned list, numbers, T1 example", () => {
  for (const loc of LOCALES) {
    const sys = neutralPrompt({
      kind: "workout_review",
      locale: loc,
      messages: [],
      context: { workout: { reps: 1 } },
      version: 2,
    }).system;
    for (const r of PT_RULES[loc]) assertStringIncludes(sys, r);
    for (const p of [...RULES.banned.en, ...RULES.banned.vi]) {
      assertStringIncludes(sys, `"${p}"`);
    }
    for (const k of ["compare", "good", "next", "160", "rest_avg_sec"]) {
      assertStringIncludes(sys, k);
    }
    assertStringIncludes(sys, REVIEW_EXAMPLE.answer[loc].compare);
    // The example is 06 §4 T1 and passes the check.
    const t1 = examples.good[0];
    const { next_session: _, ...answer } = REVIEW_EXAMPLE.answer[loc];
    assertEquals(answer, t1.answers[loc]);
    assertEquals(
      checkReview(
        JSON.stringify(REVIEW_EXAMPLE.answer[loc]),
        t1.context[loc] as Ctx,
        loc,
      ).rules,
      [],
    );
  }
  assertStringIncludes(
    neutralPrompt({
      kind: "workout_review",
      locale: "en",
      messages: [],
      context: null,
      version: 2,
    }).system,
    "do not talk about rest",
  );
  // The repair turn names the rules, after the previous answer.
  const p = neutralPrompt({
    kind: "workout_review",
    locale: "vi",
    messages: [],
    context: { workout: {} },
    version: 2,
    repair: { answer: '{"compare":"x"}', rules: ["banned_phrase"] },
  });
  assertEquals(p.messages.map((m) => m.role), ["user", "assistant", "user"]);
  assertStringIncludes(p.messages[2].content, "danh sách cấm");
});

// ------------------------------------------------------------- handler

function deps(answers: unknown[], over: Partial<AiRequestDeps> = {}) {
  let balance = 10;
  const charged = new Set<string>();
  const prompts: ProviderPrompt[] = [];
  const logs: string[] = [];
  const state = (): CreditState => ({
    balance,
    weekly_allowance: 10,
    week_start: "2026-12-14",
    pro: false,
  });
  const d: AiRequestDeps = {
    getUserId: () => Promise.resolve("user-7f3a"),
    providerConfigured: true,
    consume(_u, id) {
      if (charged.has(id)) {
        return Promise.resolve({ ...state(), status: "duplicate" as const });
      }
      charged.add(id);
      balance--;
      return Promise.resolve({ ...state(), status: "charged" as const });
    },
    refund() {
      balance++;
      return Promise.resolve({ ...state(), refunded: true });
    },
    complete(p) {
      prompts.push(p);
      const a = answers[Math.min(prompts.length - 1, answers.length - 1)];
      if (a instanceof Error) return Promise.reject(a);
      return Promise.resolve({
        text: typeof a === "string" ? a : JSON.stringify(a),
        provider: "groq" as const,
        fallback: false,
      });
    },
    log: (e, f) => logs.push(JSON.stringify({ e, ...f })),
    ...over,
  };
  return { d, prompts, logs, balance: () => balance };
}

const request = (body: Record<string, unknown>) =>
  new Request("http://x/ai-request", {
    method: "POST",
    headers: { authorization: "Bearer good" },
    body: JSON.stringify({
      request_id: "r-1",
      kind: "workout_review",
      version: 2,
      ...body,
    }),
  });

const t1 = examples.good[0];
const t1Answer = (loc: Locale) => ({
  ...t1.answers[loc],
  next_session: [{
    exercise_id: "push_up",
    sets: 3,
    reps: 13,
    seconds: null,
    rest_seconds: 75,
    change: "increase",
    note: "",
  }],
});
const x = (id: string, loc: Locale) => ({
  ...examples.bad.find((e) => e.id === id)!.answers[loc],
  next_session: t1Answer(loc).next_session,
});

Deno.test("handler: 20 samples × 2 through the function with a fake provider", async () => {
  for (const s of samples) {
    for (const loc of LOCALES) {
      const ok = deps([validAnswer(s, loc)]);
      const res = await handleAiRequest(
        request({ locale: loc, context: sampleContext(s), review_version: 3 }),
        ok.d,
      );
      assertEquals(res.status, 200, `sample ${s.id} ${loc}`);
      const body = await res.json();
      assertEquals(body.data.compare, validAnswer(s, loc).compare);
      assertEquals(ok.prompts.length, 1);

      const made = validAnswer(s, loc);
      made.compare = made.compare.replace(/\d+/, "4321");
      const bad = deps([made]);
      const r2 = await handleAiRequest(
        request({ locale: loc, context: sampleContext(s) }),
        bad.d,
      );
      assertEquals(r2.status, 422, `sample ${s.id} ${loc}`);
      assertEquals(bad.balance(), 10);
    }
  }
});

Deno.test("retry: one repair call names the broken rules, no extra charge", async () => {
  const f = deps([x("X3", "en"), t1Answer("en")]);
  const res = await handleAiRequest(
    request({ locale: "en", context: t1.context.en }),
    f.d,
  );
  assertEquals(res.status, 200);
  assertEquals(f.prompts.length, 2);
  assertEquals(f.prompts[0].repair, undefined);
  assertEquals(f.prompts[1].repair!.rules, ["banned_phrase"]);
  assertStringIncludes(f.prompts[1].repair!.answer, "perfect");
  assertEquals(f.balance(), 9, "charged once");
  assertEquals(res.headers.get("x-review-attempts"), "2");
  assertEquals(res.headers.get("x-review-rules"), "banned_phrase");
  const body = await res.json();
  assertEquals(body.data.good, t1.answers.en.good);
  assertEquals(body.balance, 9);
});

Deno.test("retry: still invalid → refund and 422 invalid_answer (AC6)", async () => {
  for (const loc of LOCALES) {
    for (const id of ["X1", "X2", "X3", "X4", "X5"]) {
      const f = deps([x(id, loc)]);
      const before = f.balance();
      const res = await handleAiRequest(
        request({ locale: loc, context: t1.context[loc] }),
        f.d,
      );
      assertEquals(res.status, 422, `${id} ${loc}`);
      const body = await res.json();
      assertEquals(body, { error: "invalid_answer", balance: before });
      assertEquals(Object.keys(body), edge.workout_review.invalid_answer.body);
      assertEquals(f.balance(), before, "balance before == after");
      assertEquals(f.prompts.length, 2, "exactly one retry");
    }
  }
  // Not JSON at all, twice.
  const junk = deps(["Great job!"]);
  const r = await handleAiRequest(request({ context: t1.context.en }), junk.d);
  assertEquals(r.status, 422);
  assertEquals(r.headers.get("x-review-rules"), "invalid_json");
  assertEquals(r.headers.get("x-review-final-rules"), "invalid_json");
  assertEquals(junk.balance(), 10);
  // The provider fails on the retry: refunded, provider_error as before.
  const down = deps([x("X5", "en"), new Error("down")]);
  const r2 = await handleAiRequest(request({ context: t1.context.en }), down.d);
  assertEquals(r2.status, 502);
  assertEquals(down.balance(), 10);
});

Deno.test("logs: outcome and rule names only, no content, numbers or user id (AC9)", async () => {
  const f = deps([x("X5", "vi")]);
  await handleAiRequest(
    request({ locale: "vi", context: t1.context.vi }),
    f.d,
  );
  const ok = deps([x("X3", "en"), t1Answer("en")]);
  await handleAiRequest(request({ context: t1.context.en }), ok.d);
  const all = [...f.logs, ...ok.logs];
  const allowedKeys = new Set([
    "e",
    "kind",
    "version",
    "outcome",
    "provider",
    "fallback",
    "attempts",
    "rules",
  ]);
  const ruleNames = new Set<string>([...SHARED_RULES, ...SERVER_RULES]);
  for (const line of all) {
    const o = JSON.parse(line) as Record<string, unknown>;
    for (const k of Object.keys(o)) assert(allowedKeys.has(k), k);
    for (const r of (o.rules as string[] | undefined) ?? []) {
      assert(ruleNames.has(r), r);
    }
  }
  assertStringIncludes(f.logs.join(), '"outcome":"invalid"');
  assertStringIncludes(f.logs.join(), '"rules":["number_not_allowed"');
  const text = all.join("\n");
  for (
    const s of [
      "user-7f3a",
      "40",
      "30",
      "36",
      "rep",
      "push",
      "perfect",
      "hoàn hảo",
      "thứ Hai",
      "Monday",
    ]
  ) assertFalse(text.includes(s), s);
});

Deno.test("target guard: a dropped target is not delivered or named", async () => {
  // rest 700 s is outside the plan limits (0-600): the target is dropped,
  // and "3 × 12" in sentence 3 would still state it.
  const dropped = {
    ...t1Answer("en"),
    next: "Next time do 3 × 12 with 75 s rest.",
    next_session: [{
      exercise_id: "push_up",
      sets: 3,
      reps: 12,
      seconds: null,
      rest_seconds: 700,
      change: "maintain",
      note: "",
    }],
  };
  const c = checkReview(JSON.stringify(dropped), t1.context.en, "en");
  assertEquals(c.review!.next_session, []);
  assertEquals(c.rules, ["dropped_target"]);
  // A kept target with the same numbers is fine.
  const kept = {
    ...dropped,
    next_session: [dropped.next_session[0], {
      ...dropped.next_session[0],
      rest_seconds: 75,
    }],
  };
  assertEquals(
    checkReview(JSON.stringify(kept), t1.context.en, "en").rules,
    [],
  );
  // 3 × 20 (sets fine, reps over the limit of the plan model? no: 20 is
  // valid, but not an allowed number): caught as a made-up number.
  const big = {
    ...t1Answer("en"),
    next: "Next time do 3 × 101.",
    next_session: [{ ...dropped.next_session[0], reps: 101, rest_seconds: 60 }],
  };
  const b = checkReview(JSON.stringify(big), t1.context.en, "en");
  assert(b.rules.includes("number_not_allowed"));
  assert(b.rules.includes("dropped_target"));

  const f = deps([dropped, t1Answer("en")]);
  const res = await handleAiRequest(request({ context: t1.context.en }), f.d);
  assertEquals(res.status, 200);
  assertEquals(f.prompts[1].repair!.rules, ["dropped_target"]);
  const body = await res.json();
  assertEquals(body.data.next_session[0].rest_seconds, 75);
});

Deno.test("request: review_version 3 only, on v2 workout_review", async () => {
  const ok = deps([t1Answer("en")]);
  assertEquals(
    (await handleAiRequest(
      request({ context: t1.context.en, review_version: 3 }),
      ok.d,
    )).status,
    200,
  );
  for (
    const body of [
      { context: t1.context.en, review_version: 2 },
      { context: t1.context.en, review_version: "3" },
      {
        kind: "coach_chat",
        messages: [{ role: "user", content: "q" }],
        review_version: 3,
      },
      { version: 1, context: t1.context.en, review_version: 3 },
    ]
  ) {
    const f = deps([t1Answer("en")]);
    assertEquals((await handleAiRequest(request(body), f.d)).status, 400);
    assertEquals(f.balance(), 10);
  }
});

// ------------------------------------------- NFC and Retry (QA #144, PM)

/** A ledger that refunds a charged id at most once, like the SQL. */
function ledger() {
  let balance = 10;
  const charged = new Set<string>();
  const refunded = new Set<string>();
  const state = (): CreditState => ({
    balance,
    weekly_allowance: 10,
    week_start: "2026-12-14",
    pro: false,
  });
  const over: Partial<AiRequestDeps> = {
    consume(_u, id) {
      if (charged.has(id)) {
        return Promise.resolve({ ...state(), status: "duplicate" as const });
      }
      charged.add(id);
      balance--;
      return Promise.resolve({ ...state(), status: "charged" as const });
    },
    refund(_u, id) {
      const ok = charged.has(id) && !refunded.has(id);
      if (ok) {
        refunded.add(id);
        balance++;
      }
      return Promise.resolve({ ...state(), refunded: ok });
    },
  };
  return { over, balance: () => balance, charged };
}

Deno.test("NFC: a Vietnamese review in decomposed form (NFD) is checked and returned composed", async () => {
  const s = samples[0];
  const nfc = validAnswer(s, "vi");
  const nfd = {
    ...nfc,
    compare: nfc.compare.normalize("NFD"),
    good: nfc.good.normalize("NFD"),
    next: nfc.next.normalize("NFD"),
  };
  assert(nfd.compare !== nfc.compare, "the sample has Vietnamese marks");
  assertEquals(
    reviewViolations(nfd, sampleContext(s), "vi"),
    reviewViolations(nfc, sampleContext(s), "vi"),
  );
  const ok = deps([nfd]);
  const res = await handleAiRequest(
    request({ locale: "vi", context: sampleContext(s) }),
    ok.d,
  );
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.data.compare, nfc.compare);
  assertEquals(ok.prompts.length, 1);
});

Deno.test("Retry with the same request id: one review never costs two credits", async () => {
  const s = samples[0];
  const l = ledger();
  const ok = deps([validAnswer(s, "en")], l.over);
  const ask = () =>
    handleAiRequest(
      request({ locale: "en", context: sampleContext(s) }),
      ok.d,
    );
  assertEquals((await ask()).status, 200);
  assertEquals(l.balance(), 9);
  // The app could not show it and retries with the same id.
  const again = await ask();
  assertEquals(again.status, 200);
  assertEquals(l.balance(), 9);
  assert(l.charged.has(retryId("r-1")));
  // A second Retry is a duplicate, not a third answer.
  const third = await ask();
  assertEquals(third.status, 409);
  assertEquals(l.balance(), 9);
});

Deno.test("Retry after invalid_answer (already refunded) charges the retry once", async () => {
  const s = samples[0];
  const bad = validAnswer(s, "en");
  bad.compare = bad.compare.replace(/\d+/, "4321");
  const l = ledger();
  const d = deps([bad, bad, validAnswer(s, "en")], l.over);
  const ask = () =>
    handleAiRequest(
      request({ locale: "en", context: sampleContext(s) }),
      d.d,
    );
  assertEquals((await ask()).status, 422);
  assertEquals(l.balance(), 10);
  assertEquals((await ask()).status, 200);
  assertEquals(l.balance(), 9);
});

Deno.test("a validator that throws refunds the credit", async () => {
  const s = samples[0];
  const l = ledger();
  const d = deps([validAnswer(s, "en")], {
    ...l.over,
    checkReview: () => {
      throw new Error("broken rules");
    },
  });
  const res = await handleAiRequest(
    request({ locale: "en", context: sampleContext(s) }),
    d.d,
  );
  assertEquals(res.status, 502);
  assertEquals(l.balance(), 10);
  assert(d.logs.some((x) => x.includes("review_check_error")));
});

Deno.test("retryId stays within the 80-character request id limit", () => {
  assertEquals(retryId("r-1"), "r-1-r");
  assertEquals(retryId("x".repeat(80)).length, 80);
});
