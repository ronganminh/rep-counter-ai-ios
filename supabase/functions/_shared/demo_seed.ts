// Sample history for an account created from /admin with "sample history"
// (L-D73): the same workouts and plan documents as the App Review accounts
// get from tool/seed_demo_accounts.py (build_docs). Both are checked against
// supabase/contracts/demo_seed_docs.json, so they cannot drift apart.

export const DEMO_TIMEZONE = "America/Los_Angeles";
export const PLAN_ID = "demo-plan";

const TEMPLATES = [
  {
    id: "full_body_a",
    name: "Full Body A",
    targets: [
      { exercise_id: "push_up", sets: 3, reps: 6, tracking: "camera" },
      { exercise_id: "curl", sets: 3, reps: 10, tracking: "camera" },
      {
        exercise_id: "overhead_extension",
        sets: 2,
        reps: 10,
        tracking: "camera",
      },
    ],
  },
  {
    id: "full_body_b",
    name: "Full Body B",
    targets: [
      { exercise_id: "push_up", sets: 2, reps: 6, tracking: "camera" },
      { exercise_id: "curl", sets: 2, reps: 10, tracking: "camera" },
    ],
  },
  {
    id: "full_body_c",
    name: "Full Body C",
    targets: [
      { exercise_id: "push_up", sets: 1, seconds: 45, tracking: "camera" },
      {
        exercise_id: "overhead_extension",
        sets: 3,
        reps: 10,
        tracking: "camera",
      },
    ],
  },
];

// (days ago, exercise, reps, sets, target reps, seconds, quality score,
// flagged reps), as WORKOUTS in seed_demo_accounts.py.
const WORKOUTS: [
  number,
  string,
  number,
  number,
  number,
  number,
  number,
  number,
][] = [
  [14, "push_up", 15, 3, 18, 210, 74, 2],
  [11, "curl", 27, 3, 30, 240, 81, 1],
  [8, "push_up", 17, 3, 18, 205, 79, 1],
  [4, "curl", 30, 3, 30, 230, 85, 0],
  [1, "push_up", 19, 3, 18, 200, 83, 1],
];
const EXERCISE_NAMES: Record<string, string> = {
  push_up: "Push-up",
  curl: "Dumbbell curl",
};

/** A calendar day as YYYY-MM-DD, moved by [days]. */
export function addDays(day: string, days: number): string {
  const d = new Date(`${day}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + days);
  return d.toISOString().slice(0, 10);
}

/** ISO weekday (Monday 1 .. Sunday 7) of a YYYY-MM-DD day. */
const isoWeekday = (day: string) =>
  ((new Date(`${day}T00:00:00Z`).getUTCDay() + 6) % 7) + 1;

/** Minutes east of UTC of [timeZone] at the instant [at]. */
function offsetMinutes(timeZone: string, at: Date): number {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone,
    hourCycle: "h23",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
  }).formatToParts(at);
  const v = (t: string) => Number(parts.find((p) => p.type === t)!.value);
  const local = Date.UTC(
    v("year"),
    v("month") - 1,
    v("day"),
    v("hour"),
    v("minute"),
    v("second"),
  );
  return Math.round((local - at.getTime()) / 60000);
}

/** Noon local time of [day] in [timeZone], as ...Z (like _iso). */
function localNoonIso(day: string, timeZone: string): string {
  const guess = new Date(`${day}T12:00:00Z`);
  const off = offsetMinutes(timeZone, guess);
  const at = new Date(guess.getTime() - off * 60000);
  // Re-check across a DST change between the guess and the answer.
  const off2 = offsetMinutes(timeZone, at);
  const fixed = off2 === off ? at : new Date(guess.getTime() - off2 * 60000);
  return fixed.toISOString().replace(".000Z", "Z");
}

/** "Today" (YYYY-MM-DD) in [timeZone] at [now]. */
export function localToday(now: Date, timeZone = DEMO_TIMEZONE): string {
  return new Date(now.getTime() + offsetMinutes(timeZone, now) * 60000)
    .toISOString().slice(0, 10);
}

export interface DemoDocs {
  workouts: Record<string, unknown>[];
  plan: { plan: Record<string, unknown>; sessions: unknown[] };
}

/** seed_demo_accounts.build_docs(today, now, tz). */
export function buildDemoDocs(
  today: string,
  now: Date,
  timeZone = DEMO_TIMEZONE,
): DemoDocs {
  const workouts = WORKOUTS.map(
    ([ago, ex, reps, sets, target, secs, score, flagged], i) => {
      const poses = secs * 15;
      return {
        id: `demo-w${i + 1}`,
        exercise_id: ex,
        exercise_name: EXERCISE_NAMES[ex],
        started_at: localNoonIso(addDays(today, -ago), timeZone),
        duration_seconds: secs,
        reps,
        sets,
        target_reps: target,
        mode: "targetReps",
        pose_frames: poses,
        ready_frames: Math.floor(poses * 94 / 100),
        lost_frames: Math.floor(poses * 3 / 100),
        quality: {
          flagged_reps: flagged,
          avg_rep_sec: ex === "push_up" ? 2.4 : 2.1,
          avg_amplitude: 0.62,
          amplitude_drop_percent: 12.0,
          left_right_diff_percent: 6.0,
          quality_score: score,
          range_of_motion: score + 2,
          cadence_consistency: score - 3,
          left_right_balance: score + 1,
          pose_alignment: score,
          has_enough_data: true,
        },
      };
    },
  );
  const rest = isoWeekday(addDays(today, -1));
  const nowIso = now.toISOString().replace(".000Z", "Z");
  const plan = {
    id: PLAN_ID,
    name: "Full Body · 6 days",
    goal: "generalFitness",
    difficulty: "beginner",
    weekdays: [1, 2, 3, 4, 5, 6, 7].filter((d) => d !== rest),
    templates: TEMPLATES,
    timezone: timeZone,
    start_date: addDays(today, -14),
    status: "active",
    version: 1,
    day_overrides: {},
    progressive_overload: false,
    created_at: nowIso,
    updated_at: nowIso,
  };
  return { workouts, plan: { plan, sessions: [] } };
}

/** The rows admin_seed_history passes to sync_push_workouts / _plans. */
export function demoSyncRows(docs: DemoDocs, now: Date) {
  const at = now.toISOString();
  return {
    workouts: docs.workouts.map((w) => ({
      client_id: w.id,
      raw: w,
      client_updated_at: at,
      deleted_at: null,
    })),
    plans: [{
      plan_id: PLAN_ID,
      doc: docs.plan,
      client_updated_at: at,
      deleted_at: null,
    }],
  };
}
