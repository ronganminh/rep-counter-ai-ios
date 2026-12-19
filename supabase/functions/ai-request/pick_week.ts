// BR-05 PR C (L-D67): the daily pick (0 credits, once per user per UTC day)
// and the week plan (1 credit). Both answers are checked against the app's
// own numbers before they are delivered: the coach may only change targets
// of exercises the session already has, by about 10 % at most (PT_RULES 6),
// and may only move a planned session to a free day of the same week. The
// app checks again before anything reaches the plan (D-35).
import type { Locale } from "./handler.ts";
import { lineViolations, type ReviewRule } from "./review.ts";

/** A target as the app sends it and as the week plan returns it. */
export interface PlanTarget {
  exercise_id: string;
  sets: number;
  reps: number | null;
  seconds: number | null;
}

/** 10 §stub 1 replaced: one exercise of today's session, its numbers, why. */
export interface DailyPick extends PlanTarget {
  rest_seconds: number;
  reason: string;
}

export interface WeekPlanDay {
  date: string;
  /** The session's targets as the app sent them (null fields dropped). */
  current: PlanTarget[];
  suggested: PlanTarget[];
  move_to: string | null;
  /** No session that day. The coach never turns a session into rest. */
  rest: boolean;
}

/** 10 §stub 5 replaced: per-day current / suggested targets and moves. */
export interface WeekPlan {
  days: WeekPlanDay[];
  summary: string;
}

/** Rule names of these checks (names only in logs, AC9). */
export type PickWeekRule =
  | ReviewRule
  | "reason_needs_number"
  | "unknown_exercise"
  | "target_out_of_range"
  | "no_days";

export const PICK_WEEK_LIMITS = {
  reasonChars: 160,
  summaryChars: 300,
  days: 7,
} as const;

const DATE = /^\d{4}-\d{2}-\d{2}$/;

const isObj = (v: unknown): v is Record<string, unknown> =>
  !!v && typeof v === "object" && !Array.isArray(v);

const int = (v: unknown, min: number, max: number): number | null =>
  typeof v === "number" && Number.isInteger(v) && v >= min && v <= max
    ? v
    : null;

/** A target within the plan model's limits (exactly one of reps / seconds). */
export function planTarget(v: unknown): PlanTarget | null {
  if (!isObj(v)) return null;
  const id = v["exercise_id"];
  if (typeof id !== "string" || !/^[a-z0-9_]{1,40}$/.test(id)) return null;
  const sets = int(v["sets"], 1, 10);
  const reps = v["reps"] == null ? null : int(v["reps"], 1, 100);
  const seconds = v["seconds"] == null ? null : int(v["seconds"], 5, 3600);
  if (sets === null) return null;
  if (
    (v["reps"] != null && reps === null) ||
    (v["seconds"] != null && seconds === null)
  ) return null;
  if ((reps === null) === (seconds === null)) return null;
  return { exercise_id: id, sets, reps, seconds };
}

const targetList = (v: unknown): PlanTarget[] =>
  Array.isArray(v)
    ? v.map(planTarget).filter((t): t is PlanTarget => t !== null).slice(0, 8)
    : [];

/** The most a reps / seconds target may grow: about 10 %, at least 1. */
export const maxIncrease = (current: number) =>
  Math.max(current + 1, Math.ceil(current * 1.1));

/**
 * [next] may replace [current]: same exercise and kind, one set more at
 * most, reps or seconds up by about 10 % at most (any decrease is fine).
 */
export function withinStep(current: PlanTarget, next: PlanTarget): boolean {
  if (next.exercise_id !== current.exercise_id) return false;
  if ((current.reps === null) !== (next.reps === null)) return false;
  if (next.sets > current.sets + 1) return false;
  if (current.reps !== null && next.reps! > maxIncrease(current.reps)) {
    return false;
  }
  if (
    current.seconds !== null && next.seconds! > maxIncrease(current.seconds)
  ) {
    return false;
  }
  return true;
}

/** Today's session targets the app sent (context.today.targets). */
export function todayTargets(
  context: Record<string, unknown> | null,
): PlanTarget[] {
  const today = context?.["today"];
  return isObj(today) ? targetList(today["targets"]) : [];
}

/** The days the app sent (context.week): date and that day's targets. */
export function weekDays(
  context: Record<string, unknown> | null,
): { date: string; targets: PlanTarget[] }[] {
  const week = context?.["week"];
  if (!Array.isArray(week)) return [];
  const seen = new Set<string>();
  return week.flatMap((d) => {
    if (!isObj(d)) return [];
    const date = d["date"];
    if (typeof date !== "string" || !DATE.test(date) || seen.has(date)) {
      return [];
    }
    seen.add(date);
    return [{ date, targets: targetList(d["targets"]) }];
  }).slice(0, PICK_WEEK_LIMITS.days);
}

/** Checks a daily_pick answer. [pick] is null when it may not be delivered. */
export function checkDailyPick(
  v: unknown,
  context: Record<string, unknown> | null,
  locale: Locale,
): { pick: DailyPick | null; rules: PickWeekRule[] } {
  if (!isObj(v)) return { pick: null, rules: ["invalid_json"] };
  const target = planTarget(v);
  const rest = int(v["rest_seconds"], 0, 600);
  const reason = typeof v["reason"] === "string"
    ? (v["reason"] as string).normalize("NFC").trim()
    : null;
  if (!target || rest === null || reason === null) {
    return { pick: null, rules: ["invalid_json"] };
  }
  const rules = new Set<PickWeekRule>(
    lineViolations(reason, locale, PICK_WEEK_LIMITS.reasonChars),
  );
  if (!/\d/.test(reason)) rules.add("reason_needs_number");
  const current = todayTargets(context).find((t) =>
    t.exercise_id === target.exercise_id &&
    (t.reps === null) === (target.reps === null)
  );
  if (!current) rules.add("unknown_exercise");
  else if (!withinStep(current, target)) rules.add("target_out_of_range");
  if (rules.size > 0) return { pick: null, rules: [...rules] };
  return { pick: { ...target, rest_seconds: rest, reason }, rules: [] };
}

/**
 * Checks a week_plan answer against context.week. Suggestions outside the
 * step or for exercises the day does not have are dropped (the day keeps
 * its targets); moves go only to a free day of the same week; `current`
 * and `rest` come from the app's data, not from the model.
 */
export function checkWeekPlan(
  v: unknown,
  context: Record<string, unknown> | null,
  locale: Locale,
): { plan: WeekPlan | null; rules: PickWeekRule[] } {
  if (!isObj(v) || !Array.isArray(v["days"])) {
    return { plan: null, rules: ["invalid_json"] };
  }
  const summary = typeof v["summary"] === "string"
    ? (v["summary"] as string).normalize("NFC").trim()
    : null;
  if (summary === null) return { plan: null, rules: ["invalid_json"] };
  const rules = new Set<PickWeekRule>(
    lineViolations(summary, locale, PICK_WEEK_LIMITS.summaryChars, false),
  );
  const week = weekDays(context);
  const byDate = new Map(week.map((d) => [d.date, d.targets]));
  const free = new Set(
    week.filter((d) => d.targets.length === 0).map((d) => d.date),
  );
  const out = new Map<string, WeekPlanDay>();
  for (const d of v["days"]) {
    if (!isObj(d)) continue;
    const date = d["date"];
    if (typeof date !== "string" || !byDate.has(date) || out.has(date)) {
      continue;
    }
    const current = byDate.get(date)!;
    const left = [...current];
    const suggested: PlanTarget[] = [];
    for (const t of targetList(d["suggested"])) {
      const i = left.findIndex((c) => withinStep(c, t));
      if (i < 0) continue;
      left.splice(i, 1);
      suggested.push(t);
    }
    let moveTo: string | null = null;
    const move = d["move_to"];
    if (
      current.length > 0 && typeof move === "string" && move !== date &&
      free.has(move)
    ) {
      moveTo = move;
      free.delete(move);
    }
    out.set(date, {
      date,
      current,
      suggested,
      move_to: moveTo,
      rest: current.length === 0,
    });
  }
  if (out.size === 0) rules.add("no_days");
  if (rules.size > 0) return { plan: null, rules: [...rules] };
  const days = [...out.values()].sort((a, b) => a.date.localeCompare(b.date));
  return { plan: { days, summary }, rules: [] };
}
