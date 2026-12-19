// BR-05 PR B: the automatic check of a workout_review answer
// (docs/product/06_COACH_REVIEW_STANDARD.md §6), run on the server before an
// answer is delivered. The app runs the same check again
// (rep_counter_app/lib/features/coach/coach_review_rules.dart); both read the
// shared rules `supabase/contracts/coach_review_rules.json` and must give the
// same verdicts on the shared fixtures (review_test.ts).
//
// The rules file is imported from a byte-identical copy in this folder
// (`coach_review_rules.json`), because the deployed function bundle holds
// only what is under supabase/functions; review_test.ts checks the copy
// against the contract and the app asset byte for byte.
import RULES from "./coach_review_rules.json" with { type: "json" };
import type { Locale } from "./handler.ts";
import type { TargetSuggestion } from "./schema.ts";

export { RULES };

/** The three sentences, the next action and the kept targets. */
export interface ReviewLines {
  compare: string;
  good: string;
  next: string;
  next_action: string | null;
  next_session: ReviewTarget[];
}

/** The numbers of a next_session target the sentences may use. */
export type ReviewTarget =
  & Pick<TargetSuggestion, "sets" | "rest_seconds">
  & Partial<Pick<TargetSuggestion, "reps" | "seconds">>;

/** Rule names of the shared check (same names as the Dart validator). */
export const SHARED_RULES = [
  "missing_field",
  "too_long",
  "multiple_sentences",
  "emoji",
  "exclamation",
  "banned_phrase",
  "number_not_allowed",
  "language",
  "compare_needs_number",
  "next_action_unknown",
  "next_needs_number_or_action",
  "rest_not_measured",
] as const;

/** Server-only rules: not the JSON asked for; sentence 3 names a dropped target. */
export const SERVER_RULES = ["invalid_json", "dropped_target"] as const;

export type ReviewRule =
  | typeof SHARED_RULES[number]
  | typeof SERVER_RULES[number];

const BANNED: string[] = [...RULES.banned.en, ...RULES.banned.vi];
const REST_WORDS: string[] = [...RULES.rest_words.en, ...RULES.rest_words.vi];
const NEXT_ACTIONS: string[] = RULES.next_action;
const TECHNIQUE: string[] = RULES.technique_actions;

// Emoji and pictographs (not "×" or arrows like "→"); same ranges as Dart.
const EMOJI =
  /[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B50}\u{2B55}\u{FE0F}\u{231A}\u{231B}\u{23E9}-\u{23FA}]/u;
const VIETNAMESE =
  /[àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ]/iu;
const INNER_STOP = /[.?!…。][\s"”’)]*\s/;
const NUMBER = /\d+(?:[.,]\d+)?/g;

const escape = (s: string) => s.replace(/[.*+?^${}()|[\]\\/]/g, "\\$&");
const phraseCache = new Map<string, RegExp>();
/** Whole-word, case-insensitive match: no letter touches either end. */
function phrase(p: string): RegExp {
  let re = phraseCache.get(p);
  if (!re) {
    re = new RegExp(`(?<!\\p{L})${escape(p)}(?!\\p{L})`, "iu");
    phraseCache.set(p, re);
  }
  return re;
}

/** Every number written in [text] ("1,95" reads as 1.95). */
export function parseNumbers(text: string): number[] {
  return [...text.matchAll(NUMBER)].map((m) => Number(m[0].replace(",", ".")));
}

/** Half away from zero, robust to binary fractions (1.95 → 2.0). */
export function roundTo(v: number, decimals: number): number {
  const f = 10 ** decimals;
  const x = (v + (v >= 0 ? 1e-7 : -1e-7)) * f;
  return (Math.sign(x) * Math.round(Math.abs(x))) / f;
}

const close = (a: number, b: number) => Math.abs(a - b) < 1e-6;

/** [x] is one of [allowed], exactly or rounded to 0 or 1 decimal. */
export function numberAllowed(x: number, allowed: Iterable<number>): boolean {
  for (const a of allowed) {
    if (close(x, a) || close(x, roundTo(a, 0)) || close(x, roundTo(a, 1))) {
      return true;
    }
  }
  return false;
}

const isObj = (v: unknown): v is Record<string, unknown> =>
  !!v && typeof v === "object" && !Array.isArray(v);

function* numbersIn(v: unknown): Generator<number> {
  if (typeof v === "number") {
    if (Number.isFinite(v)) yield v;
  } else if (Array.isArray(v)) {
    for (const x of v) yield* numbersIn(x);
  } else if (isObj(v)) {
    for (const x of Object.values(v)) yield* numbersIn(x);
  }
}

const ints = (v: unknown): number[] =>
  Array.isArray(v)
    ? v.filter((n): n is number => typeof n === "number").map(Math.trunc)
    : [];

/**
 * 06 §3: numbers of this workout and the previous one, their differences
 * and rounded % changes, the next-session targets, and 0.
 */
export function allowedNumbers(
  workout: Record<string, unknown>,
  previous: Record<string, unknown> | null,
  nextSession: ReviewLines["next_session"],
): Set<number> {
  const out = new Set<number>([
    ...RULES.numbers.always_allowed,
    ...numbersIn(workout),
    ...numbersIn(previous),
  ]);
  for (const t of nextSession) {
    out.add(t.sets);
    out.add(t.rest_seconds);
    if (t.reps != null) out.add(t.reps);
    if (t.seconds != null) out.add(t.seconds);
  }
  const change = (a: number, b: number) => {
    out.add(Math.abs(a - b));
    if (b !== 0) out.add(Math.abs((a - b) / b * 100));
  };
  if (previous) {
    for (const [k, a] of Object.entries(workout)) {
      const b = previous[k];
      if (typeof a === "number" && typeof b === "number") change(a, b);
    }
  }
  // Set by set: any two sets of either workout ("13 down to 11"), and the
  // same set against the previous workout.
  const now = ints(workout["set_reps"]);
  const before = ints(previous?.["set_reps"]);
  const all = [...now, ...before];
  for (const a of all) for (const b of all) out.add(Math.abs(a - b));
  for (let i = 0; i < now.length && i < before.length; i++) {
    change(now[i], before[i]);
  }
  return out;
}

/**
 * The 06 §6 rules a review breaks; empty when it may be delivered. [context]
 * is the app's request context (`workout`, `previous`).
 */
export function reviewViolations(
  review: ReviewLines,
  context: Record<string, unknown> | null,
  locale: Locale,
): ReviewRule[] {
  const out = new Set<ReviewRule>();
  // NFC first, so decomposed Vietnamese (NFD) is judged like the app does.
  review = {
    ...review,
    compare: review.compare.normalize("NFC"),
    good: review.good.normalize("NFC"),
    next: review.next.normalize("NFC"),
  };
  const lines = [review.compare, review.good, review.next];
  if (
    lines.length !== RULES.limits.sentences ||
    lines.some((s) => s.trim().length === 0)
  ) out.add("missing_field");
  const workout = isObj(context?.["workout"])
    ? context["workout"] as Record<string, unknown>
    : {};
  const previous = isObj(context?.["previous"])
    ? context["previous"] as Record<string, unknown>
    : null;
  const allowed = allowedNumbers(workout, previous, review.next_session);
  const current = [...numbersIn(workout)];
  for (const raw of lines) {
    const s = raw.trim();
    if (s.length === 0) continue;
    if ([...s].length > RULES.limits.chars_per_sentence) out.add("too_long");
    if (s.includes("\n") || INNER_STOP.test(s)) out.add("multiple_sentences");
    if (EMOJI.test(s)) out.add("emoji");
    if (s.includes("!") || s.includes("！")) out.add("exclamation");
    if (BANNED.some((p) => phrase(p).test(s))) out.add("banned_phrase");
    if (parseNumbers(s).some((n) => !numberAllowed(n, allowed))) {
      out.add("number_not_allowed");
    }
    const vi = VIETNAMESE.test(s);
    if (locale === "vi" ? !vi : vi) out.add("language");
  }
  if (!parseNumbers(review.compare).some((n) => numberAllowed(n, current))) {
    out.add("compare_needs_number");
  }
  const action = review.next_action;
  if (action != null && !NEXT_ACTIONS.includes(action)) {
    out.add("next_action_unknown");
  }
  if (
    review.next.trim().length > 0 && parseNumbers(review.next).length === 0 &&
    !(action != null && TECHNIQUE.includes(action))
  ) out.add("next_needs_number_or_action");
  // 06 §3: rest that was not measured is not talked about in sentence 1.
  if (
    typeof workout["rest_avg_sec"] !== "number" &&
    REST_WORDS.some((w) => phrase(w).test(review.compare))
  ) out.add("rest_not_measured");
  return [...out];
}

/**
 * BR-05 PR C: the per-sentence rules of 06 §6 for one line written outside a
 * review (the daily pick's reason, the week plan's summary): length, one
 * sentence, no emoji or "!", the banned list, and the language. Rule names
 * only; [text] is read in NFC.
 */
export function lineViolations(
  text: string,
  locale: Locale,
  maxChars: number = RULES.limits.chars_per_sentence,
  oneSentence = true,
): ReviewRule[] {
  const s = text.normalize("NFC").trim();
  if (s.length === 0) return ["missing_field"];
  const out: ReviewRule[] = [];
  if ([...s].length > maxChars) out.push("too_long");
  if (oneSentence && (s.includes("\n") || INNER_STOP.test(s))) {
    out.push("multiple_sentences");
  }
  if (EMOJI.test(s)) out.push("emoji");
  if (s.includes("!") || s.includes("！")) out.push("exclamation");
  if (BANNED.some((p) => phrase(p).test(s))) out.push("banned_phrase");
  const vi = VIETNAMESE.test(s);
  if (locale === "vi" ? !vi : vi) out.push("language");
  return out;
}

const PAIR = /(\d+)\s*[×xX*]\s*(\d+)/g;

/**
 * The target guard (BR-05 B §5): a target outside the plan limits is dropped
 * from next_session, and sentence 3 must not still name it ("3 × 20").
 */
export function namesDroppedTarget(
  next: string,
  dropped: unknown[],
  kept: ReviewLines["next_session"],
): boolean {
  const pairs = (sets: unknown, amount: unknown) =>
    typeof sets === "number" && typeof amount === "number"
      ? `${sets}x${amount}`
      : null;
  const keptPairs = new Set(
    kept.flatMap((t) => [pairs(t.sets, t.reps), pairs(t.sets, t.seconds)]),
  );
  const droppedPairs = new Set(
    dropped.flatMap((t) =>
      isObj(t)
        ? [pairs(t["sets"], t["reps"]), pairs(t["sets"], t["seconds"])]
        : []
    ).filter((p): p is string => p !== null && !keptPairs.has(p)),
  );
  for (const m of next.matchAll(PAIR)) {
    if (droppedPairs.has(`${Number(m[1])}x${Number(m[2])}`)) return true;
  }
  return false;
}

const RULE_TEXT: Record<ReviewRule, Record<Locale, string>> = {
  invalid_json: {
    en: "the answer must be ONE JSON object with compare, good, next, " +
      "next_action and next_session",
    vi: "câu trả lời phải là MỘT đối tượng JSON có compare, good, next, " +
      "next_action và next_session",
  },
  missing_field: {
    en: "compare, good and next must each be one non-empty sentence",
    vi: "compare, good và next mỗi trường phải là một câu, không để trống",
  },
  too_long: {
    en: "each sentence must be at most 160 characters",
    vi: "mỗi câu tối đa 160 ký tự",
  },
  multiple_sentences: {
    en: "each field must be exactly one sentence, no full stop inside it",
    vi: "mỗi trường đúng một câu, không có dấu chấm câu ở giữa",
  },
  emoji: { en: "no emoji", vi: "không dùng emoji" },
  exclamation: {
    en: 'no exclamation marks ("!")',
    vi: 'không dùng dấu chấm than ("!")',
  },
  banned_phrase: {
    en: "remove generic praise, slogans and body or diet words (banned list)",
    vi: "bỏ lời khen chung chung, khẩu hiệu và từ về cơ thể, ăn uống " +
      "(danh sách cấm)",
  },
  number_not_allowed: {
    en: "use only numbers from context.workout, context.previous, their " +
      "differences or rounded % changes, next_session, or 0",
    vi: "chỉ dùng số trong context.workout, context.previous, hiệu hoặc phần " +
      "trăm thay đổi làm tròn của chúng, next_session, hoặc 0",
  },
  language: {
    en: "write in English only",
    vi: "viết hoàn toàn bằng tiếng Việt có dấu",
  },
  compare_needs_number: {
    en: "compare must contain at least one number of this workout",
    vi: "compare phải có ít nhất một con số của buổi này",
  },
  next_action_unknown: {
    en: "next_action must be one of the allowed values",
    vi: "next_action phải là một trong các giá trị cho phép",
  },
  next_needs_number_or_action: {
    en: "next must contain a number (sets × reps, seconds or rest) or use " +
      "next_action depth, pace or placement",
    vi: "next phải có con số (set × rep, giây hoặc nghỉ) hoặc dùng " +
      "next_action depth, pace hoặc placement",
  },
  rest_not_measured: {
    en: "rest was not measured: do not talk about rest",
    vi: "không đo được thời gian nghỉ: không nói về nghỉ",
  },
  dropped_target: {
    en: "next must only name targets that are in next_session and within " +
      "the plan limits",
    vi: "next chỉ được nêu mục tiêu có trong next_session và nằm trong " +
      "giới hạn của kế hoạch",
  },
};

/** The one repair turn: names the broken rules, never echoes user data. */
export function repairMessage(rules: ReviewRule[], locale: Locale): string {
  const items = rules.map((r) => `- ${RULE_TEXT[r][locale]}`).join("\n");
  return locale === "vi"
    ? `Câu trả lời trước vi phạm các quy tắc sau:\n${items}\nHãy viết lại ` +
      "toàn bộ câu trả lời, tuân thủ mọi quy tắc, chỉ trả về một đối tượng JSON."
    : `Your previous answer broke these rules:\n${items}\nWrite the whole ` +
      "answer again following every rule, as one JSON object only.";
}
