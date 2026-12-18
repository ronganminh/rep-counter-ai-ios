# CI policy (CI-1)

Goal: keep the macOS runners free. A normal PR uses Linux runners plus one
macOS release build. The iOS replay and the full clip smoke set run only where
they tell us something.

## What runs where

| Check (job name) | Workflow | Normal PR | PR touching engine paths or labelled `needs-ios-replay` | Push to main | Nightly | Dispatch |
|---|---|---|---|---|---|---|
| Analyze and Flutter tests | `ios-ci.yml` | yes | yes | yes | yes | yes |
| App Store release build (Xcode 26+) | `ios-ci.yml` | yes (macOS) | yes | yes | yes | yes |
| App Store source and privacy contracts | `app-store-readiness.yml` | yes | yes | – | – | yes |
| Xcode 26+ unsigned iPhone release | `app-store-readiness.yml` | yes (macOS) | yes | – | – | yes |
| Android replay (pushup-1, pushup-rest-regression) | `android-replay.yml` | yes (Linux) | yes | yes | – | yes |
| Apple Silicon iOS replay (pushup-1, pushup-2, pushup-rest-regression) | `ios-ci.yml` | **no** | yes | yes | yes | yes |
| Clip smoke replay (full set, iOS + Android) | `smoke-replay.yml` | **no** | no (dispatch it with `clips`) | – | yes | yes |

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
Settings → Branches (or Rules). The CI token cannot read or change it.

## Rule: PRs that touch the engine get the label

If a PR changes how reps are counted, add the label `needs-ios-replay`. That
covers the counting engine, camera, pose mapping, exercise profiles and
placement, and replay fixtures or tools. Adding the label starts the iOS replay
without re-running the other checks.

The CI also detects the usual engine paths on its own (`changes` job in
`ios-ci.yml`). The label is the safety net for anything the path list misses.

### Engine paths (auto-detected)

Relative to `rep-counter-ai-main/rep_counter_app/`:

- `lib/**/rep_counter*`, `lib/**/pose*`, `lib/**/camera*`, `lib/**/exercise_profile*`
- `lib/features/pose/**`
- `lib/exercise.dart`, `lib/placement.dart` (where the exercise profiles and placement rules live today)
- `fixtures/**`, `test/fixtures/**`
- `tool/replay*`, `tool/ci_*replay*`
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
nightly at 01:41 ICT and on dispatch. For a PR that needs clip evidence,
dispatch `smoke-replay.yml` on the PR branch with `clips` set to the clip keys
or prefixes. A count never fails the smoke job; it only measures.
