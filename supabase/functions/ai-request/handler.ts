// ai-request (AI-1; D-07, D-08, D-09, D-21).
//
// Credited AI calls: coach chat, advanced analysis, progress review. Basic
// post-workout feedback stays free and does not come here (D-07).
//
// Order: authenticate the JWT -> validate -> charge one credit for the
// request id (ai_credit_consume; a retry of the same id is refused, never
// charged twice) -> call the provider -> on provider failure refund the
// credit (ai_credit_refund). Nothing of the conversation is stored or
// logged (D-21); the answer goes back to the app only.
//
// v2 (L-D43, the app's ENABLE_AI_COACH_V2, body "version": 2): the virtual
// PT. Extra kinds (workout_review, plan_suggestion), the coach's own
// numbers-only history of the last 4 weeks (ai_coach_history), the app's
// long-term chat memory sent back by the app (never stored here), and a JSON
// answer validated by schema.ts with a text fallback. Per-user daily and
// monthly total limits (Edge Function settings) apply on top of credits.
// Logs carry the kind, outcome and provider only, never content.
//
// BR-05 PR B (L-D66): workout_review answers are review v3 (three sentences,
// docs/product/06_COACH_REVIEW_STANDARD.md), checked by review.ts before
// delivery; one repair call on failure, then refund and 422 invalid_answer.
//
// BR-05 PR C (L-D67): the price of a request comes from KIND_COST (DN-3 =
// B: daily_pick 0, every other kind 1) and goes to ai_credit_consume.
// daily_pick is asked at most once per user per UTC day: the first request
// claims the day (ai_daily_pick_claim), the checked answer is kept for that
// day, and a later request gets it back with "cached": true, without a
// provider call or a charge. It counts toward the monthly total limit
// only. week_plan answers per day of context.week (pick_week.ts). Both are
// checked before delivery; a failing answer is refunded and answered 422.
//
// Pure request handling with injected dependencies (handler_test.ts);
// index.ts wires Supabase and the providers (providers.ts). Shapes:
// supabase/contracts/credits.json.
import { type HistoryRow, summarizeHistory } from "./coach_context.ts";
import type { Completion } from "./providers.ts";
import {
  answerText,
  fallbackText,
  parseJsonText,
  type StructuredAnswer,
  validateAnswer,
  validTarget,
  type WorkoutReview,
} from "./schema.ts";
import {
  checkDailyPick,
  checkWeekPlan,
  type DailyPick,
  type PickWeekRule,
  todayTargets,
  weekDays,
  type WeekPlan,
} from "./pick_week.ts";
import {
  namesDroppedTarget,
  type ReviewRule,
  reviewViolations,
} from "./review.ts";

export const KINDS = [
  "coach_chat",
  "advanced_analysis",
  "progress_review",
] as const;
/** Kinds a v2 request may use. */
export const KINDS_V2 = [
  "coach_chat",
  "workout_review",
  "plan_suggestion",
  "progress_review",
  "reminder_batch",
  "daily_pick",
  "week_plan",
] as const;
export type Kind = typeof KINDS[number] | typeof KINDS_V2[number];
export type Locale = "en" | "vi";

/**
 * Credits per request kind (DN-3 = B, every kind at most 1). The function
 * passes the price to ai_credit_consume.
 */
export const KIND_COST: Record<Kind, 0 | 1> = {
  coach_chat: 1,
  advanced_analysis: 1,
  progress_review: 1,
  workout_review: 1,
  plan_suggestion: 1,
  reminder_batch: 1,
  daily_pick: 0,
  week_plan: 1,
};

/** ai_daily_pick_claim: claimed (call the provider), cached or used. */
export type DailyPickClaim =
  | { status: "claimed"; balance: number }
  | { status: "cached"; answer: Record<string, unknown>; balance: number }
  | { status: "used"; balance: number };

export interface DailyPickStore {
  claim(userId: string, requestId: string): Promise<DailyPickClaim>;
  save(userId: string, requestId: string, answer: DailyPick): Promise<void>;
  /** Gives the day back when nothing reached the provider. */
  release(userId: string, requestId: string): Promise<void>;
}

export interface ChatMessage {
  role: "user" | "assistant";
  content: string;
}

export interface CreditState {
  balance: number;
  weekly_allowance: number;
  week_start: string;
  pro: boolean;
}

export interface ProviderPrompt {
  kind: Kind;
  locale: Locale;
  messages: ChatMessage[];
  context: Record<string, unknown> | null;
  /** 1 (default) free text; 2 the virtual PT with a JSON answer. */
  version?: 1 | 2;
  /**
   * BR-05 workout_review: the one repair call. The previous answer goes back
   * as the assistant turn, followed by the names of the broken rules.
   */
  repair?: { answer: string; rules: ReviewRule[] };
}

export interface UsageCounts {
  /** Requests of this user today (UTC) that were charged and not refunded. */
  user_today: number;
  /** All users this month (UTC). */
  total_month: number;
}

export interface UsageLimits {
  /** 0 = no limit. */
  perUserDaily: number;
  monthlyTotal: number;
}

export interface AiRequestDeps {
  /** Tests only: replaces the BR-05 review check. */
  checkReview?: typeof checkReview;
  /** Resolves the bearer token to a user id, or null when invalid. */
  getUserId(jwt: string): Promise<string | null>;
  /** Whether the AI provider key is configured. */
  providerConfigured: boolean;
  consume(
    userId: string,
    requestId: string,
    kind: Kind,
    /** KIND_COST[kind]: 0 or 1. */
    amount: number,
  ): Promise<
    CreditState & { status: "charged" | "duplicate" | "insufficient" }
  >;
  refund(
    userId: string,
    requestId: string,
  ): Promise<CreditState & { refunded: boolean }>;
  /** Calls the provider(s); throws on any failure. Returns the answer text. */
  complete(prompt: ProviderPrompt): Promise<string | Completion>;
  /** Usage for the limits; required when any limit is set. */
  usage?(userId: string): Promise<UsageCounts>;
  limits?: UsageLimits;
  /** BR-05 PR C: today's daily pick per user (ai_daily_pick). */
  dailyPick?: DailyPickStore;
  /** v2: the user's synced workouts of the last weeks (numbers only). */
  loadHistory?(userId: string): Promise<HistoryRow[]>;
  now?(): Date;
  log?(event: string, fields?: Record<string, unknown>): void;
}

export const LIMITS = {
  bodyBytes: 65_536,
  messages: 20,
  /** v2 chat keeps the last 15 turns (user + assistant). */
  messagesV2: 30,
  messageChars: 2_000,
  contextChars: 16_000,
  memoryChars: 1_000,
  answerChars: 4_000,
  historyDays: 28,
} as const;

const json = (
  status: number,
  body: unknown,
  extra: Record<string, string> = {},
) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json", ...extra },
  });

type Parsed = {
  requestId: string;
  kind: Kind;
  locale: Locale;
  messages: ChatMessage[];
  context: Record<string, unknown> | null;
  version: 1 | 2;
  memory: string | null;
  /** BR-05: 3 when the app asks for review v3 (the answer is v3 either way). */
  reviewVersion: 3 | null;
};

export function parseBody(text: string): Parsed | null {
  if (new TextEncoder().encode(text).length > LIMITS.bodyBytes) return null;
  let body: unknown;
  try {
    body = JSON.parse(text);
  } catch {
    return null;
  }
  if (!body || typeof body !== "object" || Array.isArray(body)) return null;
  const b = body as Record<string, unknown>;

  const requestId = b["request_id"];
  if (
    typeof requestId !== "string" || !/^[A-Za-z0-9_-]{1,80}$/.test(requestId)
  ) return null;

  const version = b["version"] ?? 1;
  if (version !== 1 && version !== 2) return null;
  const kinds: readonly string[] = version === 2 ? KINDS_V2 : KINDS;
  const kind = b["kind"];
  if (typeof kind !== "string" || !kinds.includes(kind)) return null;

  const locale = b["locale"] ?? "en";
  if (locale !== "en" && locale !== "vi") return null;

  const messages: ChatMessage[] = [];
  const rawMessages = b["messages"] ?? [];
  const maxMessages = version === 2 ? LIMITS.messagesV2 : LIMITS.messages;
  if (!Array.isArray(rawMessages) || rawMessages.length > maxMessages) {
    return null;
  }
  for (const m of rawMessages) {
    if (!m || typeof m !== "object") return null;
    const { role, content } = m as Record<string, unknown>;
    if (role !== "user" && role !== "assistant") return null;
    if (
      typeof content !== "string" || content.trim().length === 0 ||
      content.length > LIMITS.messageChars
    ) return null;
    messages.push({ role, content });
  }

  const rawContext = b["context"] ?? null;
  let context: Record<string, unknown> | null = null;
  if (rawContext !== null) {
    if (typeof rawContext !== "object" || Array.isArray(rawContext)) {
      return null;
    }
    if (JSON.stringify(rawContext).length > LIMITS.contextChars) return null;
    context = rawContext as Record<string, unknown>;
  }

  // v2 only: the long-term chat summary the app keeps (D-21: not stored here).
  const rawMemory = b["memory"] ?? null;
  if (rawMemory !== null && (version !== 2 || typeof rawMemory !== "string")) {
    return null;
  }
  const memory = typeof rawMemory === "string" && rawMemory.trim()
    ? rawMemory.trim()
    : null;
  if (memory !== null && memory.length > LIMITS.memoryChars) return null;

  // BR-05: optional "review_version": 3, workout_review on v2 only.
  const reviewVersion = b["review_version"] ?? null;
  if (
    reviewVersion !== null &&
    (reviewVersion !== 3 || version !== 2 || kind !== "workout_review")
  ) return null;

  // Coach chat needs the user's question last; v1 analyses need the data
  // (v2 analyses also read the user's synced history).
  if (kind === "coach_chat") {
    if (messages.length === 0 || messages.at(-1)!.role !== "user") return null;
  } else if (context === null && version === 1) {
    return null;
  } else if (
    kind === "reminder_batch" &&
    (context === null || !Array.isArray(context["sessions"]))
  ) {
    // NT-2 layer 2: the upcoming sessions to word.
    return null;
  } else if (kind === "daily_pick" && todayTargets(context).length === 0) {
    // BR-05 PR C: today's planned session to pick from.
    return null;
  } else if (kind === "week_plan" && weekDays(context).length === 0) {
    // BR-05 PR C: the days of the week to plan.
    return null;
  }

  return {
    requestId,
    kind: kind as Kind,
    locale,
    messages,
    context,
    version,
    memory,
    reviewVersion,
  };
}

/** Which limit a request would exceed, or null. */
export function limitReached(
  usage: UsageCounts,
  limits: UsageLimits,
): "user_daily" | "monthly_total" | null {
  if (limits.monthlyTotal > 0 && usage.total_month >= limits.monthlyTotal) {
    return "monthly_total";
  }
  if (limits.perUserDaily > 0 && usage.user_today >= limits.perUserDaily) {
    return "user_daily";
  }
  return null;
}

export async function handleAiRequest(
  req: Request,
  deps: AiRequestDeps,
): Promise<Response> {
  const log = deps.log ?? (() => {});
  if (req.method !== "POST") return json(405, { error: "method_not_allowed" });

  const match = /^Bearer\s+(.+)$/i.exec(req.headers.get("authorization") ?? "");
  if (!match) return json(401, { error: "unauthorized" });

  let userId: string | null;
  try {
    userId = await deps.getUserId(match[1].trim());
  } catch {
    userId = null;
  }
  if (!userId) return json(401, { error: "unauthorized" });

  const parsed = parseBody(await req.text());
  if (!parsed) return json(400, { error: "invalid_body" });

  const fields = { kind: parsed.kind, version: parsed.version };
  const price = KIND_COST[parsed.kind];

  // BR-05 PR C: today's daily pick is asked once; later requests get the
  // kept answer back without a provider call or a charge.
  const pick = parsed.kind === "daily_pick" ? deps.dailyPick : undefined;
  if (parsed.kind === "daily_pick") {
    if (!pick) return json(503, { error: "not_configured" });
    let claim: DailyPickClaim;
    try {
      claim = await pick.claim(userId, parsed.requestId);
    } catch {
      log("ai_request", { ...fields, outcome: "ledger_error" });
      return json(500, { error: "internal" });
    }
    if (claim.status === "cached") {
      const cached = checkDailyPick(
        claim.answer,
        parsed.context,
        parsed.locale,
      ).pick;
      // The kept answer is shown again even if today's plan changed since;
      // the app lays it onto the session it has (D-35).
      const data = cached ?? claim.answer;
      log("ai_request", { ...fields, outcome: "cached" });
      return json(200, {
        request_id: parsed.requestId,
        text: typeof data["reason"] === "string" ? data["reason"] : "",
        balance: claim.balance,
        data,
        cached: true,
      });
    }
    if (claim.status === "used") {
      log("ai_request", {
        ...fields,
        outcome: "limit_reached",
        scope: "daily_pick",
      });
      return json(429, { error: "limit_reached", scope: "daily_pick" });
    }
  }
  /** Gives today's pick back when the request stops before the provider. */
  const early = async (res: Response) => {
    if (pick) {
      try {
        await pick.release(userId!, parsed.requestId);
      } catch {
        log("ai_request", { ...fields, outcome: "release_failed" });
      }
    }
    return res;
  };

  // Refuse before charging when the provider cannot be reached at all.
  if (!deps.providerConfigured) {
    return await early(json(503, { error: "not_configured" }));
  }

  // Per-user daily and monthly total limits, before anything is charged.
  const configured = deps.limits ?? { perUserDaily: 0, monthlyTotal: 0 };
  // The free daily pick counts toward the monthly total only.
  const limits = parsed.kind === "daily_pick"
    ? { ...configured, perUserDaily: 0 }
    : configured;
  if (limits.perUserDaily > 0 || limits.monthlyTotal > 0) {
    let scope: ReturnType<typeof limitReached>;
    try {
      if (!deps.usage) throw new Error("usage not wired");
      scope = limitReached(await deps.usage(userId), limits);
    } catch {
      log("ai_request", { ...fields, outcome: "usage_error" });
      return await early(json(500, { error: "internal" }));
    }
    if (scope) {
      log("ai_request", { ...fields, outcome: "limit_reached", scope });
      return await early(json(429, { error: "limit_reached", scope }));
    }
  }

  // The ledger id actually charged for this answer: the request id, or for a
  // review Retry its one "-r" id (below).
  let chargeId = parsed.requestId;
  let charge: CreditState & { status: string };
  try {
    charge = await deps.consume(userId, parsed.requestId, parsed.kind, price);
    // BR-05 Retry (QA #144): the app sends the SAME request id again when it
    // could not show the review it was charged for. The first charge is
    // given back (a no-op when it was already refunded) and the retry is
    // charged once under its own id, so one review never costs two credits.
    // A second Retry finds that id charged too and gets duplicate_request.
    if (
      charge.status === "duplicate" && parsed.version === 2 &&
      parsed.kind === "workout_review"
    ) {
      await deps.refund(userId, parsed.requestId);
      chargeId = retryId(parsed.requestId);
      charge = await deps.consume(userId, chargeId, parsed.kind, price);
      log("ai_request", { ...fields, outcome: "review_retry" });
    }
  } catch {
    log("ai_request", { ...fields, outcome: "ledger_error" });
    return await early(json(500, { error: "internal" }));
  }
  if (charge.status === "duplicate") {
    log("ai_request", { ...fields, outcome: "duplicate" });
    return await early(
      json(409, { error: "duplicate_request", balance: charge.balance }),
    );
  }
  if (charge.status === "insufficient") {
    log("ai_request", { ...fields, outcome: "insufficient" });
    return await early(json(402, {
      error: "insufficient_credits",
      balance: charge.balance,
      weekly_allowance: charge.weekly_allowance,
    }));
  }

  // v2: the coach's context = the app's numbers + the synced history summary
  // + the memory the app keeps. A missing history does not fail the request.
  let context = parsed.context;
  if (parsed.version === 2) {
    let history: ReturnType<typeof summarizeHistory> | null = null;
    if (deps.loadHistory) {
      try {
        history = summarizeHistory(
          await deps.loadHistory(userId),
          deps.now?.() ?? new Date(),
          LIMITS.historyDays,
        );
      } catch {
        log("ai_request", { ...fields, outcome: "history_unavailable" });
      }
    }
    context = {
      ...(parsed.context ?? {}),
      history,
      locale: parsed.locale,
      ...(parsed.memory ? { memory: parsed.memory } : {}),
    };
  }

  const ask = async (repair?: ProviderPrompt["repair"]) => {
    const out = await deps.complete({
      kind: parsed.kind,
      locale: parsed.locale,
      messages: parsed.messages,
      context,
      version: parsed.version,
      ...(repair ? { repair } : {}),
    });
    const answer = typeof out === "string"
      ? { raw: out, provider: undefined, fallback: false }
      : { raw: out.text, provider: out.provider, fallback: out.fallback };
    answer.raw = answer.raw.trim();
    if (answer.raw.length === 0) throw new Error("empty answer");
    return answer;
  };

  let answer: Awaited<ReturnType<typeof ask>>;
  try {
    answer = await ask();
  } catch {
    return await refundAndFail();
  }

  // BR-05 PR C: the pick and the week are checked against the app's numbers
  // (pick_week.ts). No repair call: a failing answer is refunded (nothing
  // for the free pick) and the app keeps what it has on the phone.
  if (parsed.kind === "daily_pick" || parsed.kind === "week_plan") {
    const raw = parseJsonText(answer.raw);
    let checked: { data: DailyPick | WeekPlan | null; rules: PickWeekRule[] };
    try {
      if (parsed.kind === "daily_pick") {
        const r = checkDailyPick(raw, parsed.context, parsed.locale);
        checked = { data: r.pick, rules: r.rules };
      } else {
        const r = checkWeekPlan(raw, parsed.context, parsed.locale);
        checked = { data: r.plan, rules: r.rules };
      }
    } catch {
      return await refundAndFail("check_error");
    }
    const data = checked.data;
    if (!data) {
      const balance = await refund();
      log("ai_request", {
        ...fields,
        outcome: "invalid",
        rules: checked.rules,
      });
      return json(422, { error: "invalid_answer", balance });
    }
    if (pick) {
      try {
        await pick.save(userId, parsed.requestId, data as DailyPick);
      } catch {
        // The answer is still delivered; the day stays used (no 2nd call).
        log("ai_request", { ...fields, outcome: "save_failed" });
      }
    }
    log("ai_request", {
      ...fields,
      outcome: "ok",
      provider: answer.provider,
      fallback: answer.fallback,
    });
    return json(200, {
      request_id: parsed.requestId,
      text: ("reason" in data ? data.reason : data.summary).slice(
        0,
        LIMITS.answerChars,
      ),
      balance: charge.balance,
      data,
      ...(pick ? { cached: false } : {}),
    });
  }

  // BR-05 review v3: every review is checked (06 §6) before it is delivered.
  // A failing answer gets ONE repair call (no extra charge); still failing,
  // the credit is refunded and the app shows its on-phone summary.
  if (parsed.version === 2 && parsed.kind === "workout_review") {
    // A validator that throws must not keep the credit (PM 2026-12-19).
    let check: ReturnType<typeof checkReview>;
    try {
      check = (deps.checkReview ?? checkReview)(
        answer.raw,
        parsed.context,
        parsed.locale,
      );
    } catch {
      return await refundAndFail("review_check_error");
    }
    const firstRules = check.rules;
    if (firstRules.length > 0) {
      try {
        answer = await ask({
          answer: answer.raw.slice(0, LIMITS.answerChars),
          rules: firstRules,
        });
      } catch {
        return await refundAndFail();
      }
      try {
        check = (deps.checkReview ?? checkReview)(
          answer.raw,
          parsed.context,
          parsed.locale,
        );
      } catch {
        return await refundAndFail("review_check_error");
      }
    }
    const review = check.review;
    if (check.rules.length > 0 || !review) {
      return await refundAndInvalid(firstRules, check.rules);
    }
    log("ai_request", {
      ...fields,
      outcome: "ok",
      provider: answer.provider,
      fallback: answer.fallback,
      attempts: firstRules.length > 0 ? 2 : 1,
      ...(firstRules.length > 0 ? { rules: firstRules } : {}),
    });
    return json(200, {
      request_id: parsed.requestId,
      text: answerText(parsed.kind, review).slice(0, LIMITS.answerChars),
      balance: charge.balance,
      data: review,
    }, reviewHeaders(firstRules.length > 0 ? 2 : 1, firstRules));
  }

  const { raw, provider, fallback } = answer;
  let text = raw;
  let data: StructuredAnswer | null = null;
  let outcome = "ok";
  if (parsed.version === 2) {
    data = validateAnswer(parsed.kind, parseJsonText(raw));
    if (data) {
      text = answerText(parsed.kind, data);
    } else {
      // Not the JSON we asked for: show plain text if there is any.
      const plain = fallbackText(raw);
      if (!plain) return await refundAndFail("invalid_answer");
      text = plain;
      outcome = "ok_text_fallback";
    }
  }

  log("ai_request", { ...fields, outcome, provider, fallback });
  const body: Record<string, unknown> = {
    request_id: parsed.requestId,
    text: text.slice(0, LIMITS.answerChars),
    balance: charge.balance,
  };
  if (parsed.version === 2) {
    body.data = data;
    if (data && "memory" in data && data.memory) body.memory = data.memory;
  }
  return json(200, body);

  async function refund(): Promise<number> {
    try {
      return (await deps.refund(userId!, chargeId)).balance;
    } catch {
      // The refund is retried by support from the log; never charge twice.
      log("ai_request", { ...fields, outcome: "refund_failed" });
      return charge.balance;
    }
  }

  /** BR-05: the answer failed the review check twice (AC6: refunded). */
  async function refundAndInvalid(first: ReviewRule[], rules: ReviewRule[]) {
    const balance = await refund();
    // Rule names only: never the answer, its numbers or the user (AC9).
    log("ai_request", { ...fields, outcome: "invalid", rules });
    return json(
      422,
      { error: "invalid_answer", balance },
      reviewHeaders(2, first, rules),
    );
  }

  async function refundAndFail(reason = "provider_error") {
    const balance = await refund();
    log("ai_request", { ...fields, outcome: reason });
    return json(502, { error: "provider_error", balance });
  }
}

/**
 * BR-05: parses and checks a workout_review answer. Rules are names only;
 * the review is null when the answer is not the v3 JSON at all.
 */
export function checkReview(
  raw: string,
  appContext: Record<string, unknown> | null,
  locale: Locale,
): { review: WorkoutReview | null; rules: ReviewRule[] } {
  const parsed = parseJsonText(raw);
  const review = validateAnswer("workout_review", parsed) as
    | WorkoutReview
    | null;
  if (!review) return { review: null, rules: ["invalid_json"] };
  const rules = reviewViolations(review, appContext, locale);
  if (review.next_action === null && !rules.includes("next_action_unknown")) {
    // The schema requires it; the shared check lets a missing one pass.
    rules.push("next_action_unknown");
  }
  // The target guard: targets outside the plan limits were dropped, and
  // sentence 3 must not still name one.
  const rawTargets = (parsed as Record<string, unknown>)["next_session"];
  const dropped = Array.isArray(rawTargets)
    ? rawTargets.filter((t) => validTarget(t) === null)
    : [];
  if (namesDroppedTarget(review.next, dropped, review.next_session)) {
    rules.push("dropped_target");
  }
  return { review, rules };
}

/**
 * BR-05 eval (tool/eval_coach_review.ts): how many provider calls the review
 * took, the rule names the first answer broke and, on 422, the ones the
 * repaired answer still broke. Names only, no content.
 */
function reviewHeaders(
  attempts: 1 | 2,
  first: ReviewRule[],
  final?: ReviewRule[],
) {
  return {
    "x-review-attempts": String(attempts),
    "x-review-rules": first.join(","),
    ...(final ? { "x-review-final-rules": final.join(",") } : {}),
  };
}

/** The ledger id of a review Retry: the request id plus "-r", within 80. */
export function retryId(requestId: string): string {
  return `${requestId.slice(0, 78)}-r`;
}
