// BR-05 AC5: real eval of workout_review v3 on staging (Groq). Run by the
// owner, never in CI. Sends the 20 sample sessions
// (supabase/functions/ai-request/fixtures/review_samples.json) in both
// languages to the deployed ai-request function and reports how many answers
// passed the 06 §6 check on the first try and after the one repair call.
// The report holds rule names only: no answer text, no numbers, no user id.
//
// Environment (never commit these):
//   SUPABASE_URL           e.g. https://<staging-ref>.supabase.co
//   COACH_EVAL_JWT         a staging test user's access token (signed in)
//   SUPABASE_ANON_KEY      optional: sent as the `apikey` header
//
// Usage:
//   deno run --allow-env --allow-net --allow-read --allow-write \
//     tool/eval_coach_review.ts [--locale en|vi] [--out report.json]
//
// Cost: one credit per request (refunded when the answer is invalid), so 40
// credits for a full run. The per-user daily limit (AI_DAILY_LIMIT_PER_USER,
// default 30) also applies: use a Pro / topped-up test user and raise the
// limit on staging, or run `--locale en` and `--locale vi` on two days. The
// script stops at the first 402 / 429 and reports what it has.
import samplesFile from "../supabase/functions/ai-request/fixtures/review_samples.json" with {
  type: "json",
};
import {
  checkReview,
  type Locale,
} from "../supabase/functions/ai-request/handler.ts";

type Ctx = Record<string, unknown>;
interface Sample {
  id: number;
  workout: Ctx;
  previous: Ctx | null;
  plan: Ctx;
}

const WEEKDAYS: [string, string][] = [
  ["Monday", "thứ Hai"],
  ["Tuesday", "thứ Ba"],
  ["Wednesday", "thứ Tư"],
  ["Thursday", "thứ Năm"],
  ["Friday", "thứ Sáu"],
  ["Saturday", "thứ Bảy"],
  ["Sunday", "Chủ nhật"],
];

/** The app sends `previous.day` in the review language. */
function dayIn(day: unknown, locale: Locale): unknown {
  const pair = WEEKDAYS.find(([en, vi]) => day === en || day === vi);
  return pair ? pair[locale === "en" ? 0 : 1] : day;
}

/** The request context the app builds (CoachReviewPayload.context). */
export function contextFor(s: Sample, locale: Locale): Ctx {
  return {
    workout: s.workout,
    previous: s.previous
      ? { ...s.previous, day: dayIn(s.previous["day"], locale) }
      : null,
    ...s.plan,
  };
}

function arg(name: string): string | undefined {
  const i = Deno.args.indexOf(`--${name}`);
  return i >= 0 ? Deno.args[i + 1] : undefined;
}

const rulesOf = (h: string | null) => h ? h.split(",").filter(Boolean) : [];

async function main() {
  const base = Deno.env.get("SUPABASE_URL")?.replace(/\/+$/, "");
  const jwt = Deno.env.get("COACH_EVAL_JWT");
  const anon = Deno.env.get("SUPABASE_ANON_KEY");
  if (!base || !jwt) {
    console.error("Set SUPABASE_URL and COACH_EVAL_JWT (see the header).");
    Deno.exit(2);
  }
  const only = arg("locale");
  const locales: Locale[] = only === "en" || only === "vi"
    ? [only]
    : ["en", "vi"];
  const samples = samplesFile.samples as unknown as Sample[];
  const run = crypto.randomUUID().slice(0, 8);
  const results: Record<string, unknown>[] = [];
  let stopped: string | null = null;

  outer: for (const locale of locales) {
    for (const s of samples) {
      const context = contextFor(s, locale);
      const res = await fetch(`${base}/functions/v1/ai-request`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          authorization: `Bearer ${jwt}`,
          ...(anon ? { apikey: anon } : {}),
        },
        body: JSON.stringify({
          request_id: `eval-${run}-${s.id}-${locale}`,
          kind: "workout_review",
          locale,
          version: 2,
          review_version: 3,
          context,
        }),
      });
      const body = await res.json().catch(() => null) as
        | Record<string, unknown>
        | null;
      const attempts = Number(res.headers.get("x-review-attempts") ?? 0);
      const firstRules = rulesOf(res.headers.get("x-review-rules"));
      const finalRules = rulesOf(res.headers.get("x-review-final-rules"));
      // The app checks every delivered review again (AC1): do the same.
      const recheck = res.status === 200 && body?.data
        ? checkReview(JSON.stringify(body.data), context, locale).rules
        : [];
      results.push({
        sample: s.id,
        locale,
        status: res.status,
        attempts,
        first_try_rules: firstRules,
        final_rules: finalRules,
        recheck_rules: recheck,
        error: res.ok ? undefined : body?.error,
      });
      if (res.status === 402 || res.status === 429) {
        stopped = String(body?.error ?? res.status);
        break outer;
      }
      await new Promise((r) => setTimeout(r, 1_000));
    }
  }

  const ok = (r: Record<string, unknown>) =>
    r.status === 200 && (r.recheck_rules as string[]).length === 0;
  const report = {
    run,
    locales,
    total: results.length,
    first_try_pass: results.filter((r) => ok(r) && r.attempts === 1).length,
    after_retry_pass: results.filter(ok).length,
    target: { first_try_pass: 36, after_retry_pass: 40, of: 40 },
    stopped,
    results,
  };
  const out = JSON.stringify(report, null, 2);
  const file = arg("out");
  if (file) await Deno.writeTextFile(file, `${out}\n`);
  console.log(out);
}

if (import.meta.main) await main();
