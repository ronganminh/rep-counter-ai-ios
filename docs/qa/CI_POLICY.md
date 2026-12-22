# CI policy (CI-1)

Goal: keep the macOS runners free. A normal PR uses Linux runners plus one
macOS release build. The iOS replay and the full clip smoke set run only where
they tell us something.

## What runs where

| Check (job name) | Workflow | Normal PR | PR touching engine paths or labelled `needs-ios-replay` | Push to main | Nightly | Dispatch |
|---|---|---|---|---|---|---|
| Analyze and Flutter tests | `ios-ci.yml` | yes | yes | yes | yes | yes |
| App Store release build (Xcode 26+) | `ios-ci.yml` | yes (macOS) | yes | yes | no | yes |
| App Store source and privacy contracts | `app-store-readiness.yml` | yes | yes | – | – | yes |
| Xcode 26+ unsigned iPhone release | `app-store-readiness.yml` | yes (macOS) | yes | – | – | yes |
| Android replay (pushup-1, pushup-rest-regression) | `android-replay.yml` | yes (Linux) | yes | yes | – | yes |
| Apple Silicon iOS replay (pushup-1, pushup-2, pushup-rest-regression) | `ios-ci.yml` | **no** | yes | yes | yes | yes |
| Clip smoke replay (full set, iOS + Android) | `smoke-replay.yml` | **no** | no (dispatch it with `clips`) | – | yes | yes |
| E2E Android emulator, E2E iOS simulator (L-D74, `docs/qa/E2E.md`) | `e2e.yml` | **no** (label `needs-e2e`) | only with `needs-e2e` | – | yes | yes |

Backend, staging-integration and Supabase workflows keep their own path filters.

## Required checks on `main`

Required for every PR:

- Analyze and Flutter tests
- App Store release build (Xcode 26+)
- App Store source and privacy contracts
- Android replay (pushup-1)
- Android replay (pushup-rest-regression)

Required only when the PR changes engine paths or carries `needs-ios-replay`:

- Apple Silicon iOS replay (pushup-1), (pushup-2), (pushup-rest-regression)

GitHub cannot make a check required only for some PRs. Leave the iOS replay
jobs out of the required list. On a normal PR they report "skipped". The
reviewer checks they are green before merging any PR they ran on. Main runs
them on every push and nightly, so an engine regression is still caught on main.

"Xcode 26+ unsigned iPhone release" stays as an informational check. The
required "App Store release build" job already builds the same release.

Branch protection is a repository setting. The repo owner updates it in
Settings → Branches (or Rules). The CI token cannot read or change it. The 2.0
release checklist (`docs/product/02_RELEASE_PLAN.md`) has a line for it.

## Rule: PRs that touch the engine get the label

If a PR changes how reps are counted, add the label `needs-ios-replay`. That
covers the counting engine, camera, pose mapping, exercise profiles and
placement, and replay fixtures or tools. Adding the label starts the iOS replay
by dispatching the full `ios-ci.yml` on the PR branch
(`ios-replay-label.yml`). The dispatched run reports real results for every
job on the head commit. A label never creates "skipped" runs of the required
checks, so a red check cannot be hidden by adding a label.

The CI also detects the usual engine paths on its own (`changes` job in
`ios-ci.yml`). The label is the safety net for anything the path list misses.

If the path check itself fails, the iOS replay runs anyway (fail-safe).

### Smoke evidence for engine PRs

The full smoke set no longer runs on PRs. A PR that changes counting must
dispatch `smoke-replay.yml` on its branch with `clips` set to the affected
clips, and link the run in the PR before review. The ship gate (≥ 95 % right,
0 extra reps, owner-confirmed ground truth) is measured only by the ML Kit smoke
runs.

### Engine paths (auto-detected)

Relative to `rep-counter-ai-main/rep_counter_app/`:

- `lib/**/rep_counter*`, `lib/**/pose*`, `lib/**/camera*`, `lib/**/exercise_profile*`
- `lib/features/pose/**`
- `lib/exercise.dart`, `lib/placement.dart` (where the exercise profiles and placement rules live today)
- `lib/main.dart` (the `REPCOACH_CI_VIDEO_*` replay harness)
- `lib/features/workout/domain/**`, `lib/features/workout/application/**` (rep tracker, head-drop fallback, workout controller)
- `fixtures/**`, `test/fixtures/**`
- `tool/replay*`, `tool/ci_*replay*`, `tool/check_video*`, `tool/report_clip*` (replay harness and the gates that read its results)
- plus `.github/workflows/ios-ci.yml` itself

Keep this list in sync with the `Match engine paths` step in `ios-ci.yml`.

## Concurrency

Every workflow uses one group per workflow and PR (or ref):

- On a PR, a new push cancels the older run of the same workflow, so old runs
  never queue for a macOS runner.
- On `main`, runs queue and are never cancelled, so each merge gets its result.
- In `ios-ci.yml`, a `labeled` event has its own group. Adding a label never
  cancels the run for the latest push.

## Smoke set

The full clip smoke set takes about 2 hours across macOS and Linux. It runs
nightly at 01:41 ICT and on dispatch. Nightly `ios-ci.yml` (02:17 ICT) runs
the tests and the iOS replays but not the App Store build, which already runs
on every push to main. For a PR that needs clip evidence,
dispatch `smoke-replay.yml` on the PR branch with `clips` set to the clip keys
or prefixes. A count never fails the smoke job; it only measures.
