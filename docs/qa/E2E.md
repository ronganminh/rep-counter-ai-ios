# E2E journeys on an emulator / simulator (L-D74)

`integration_test/e2e/e2e_test.dart` drives the real app root on an Android
emulator and an iOS simulator (`.github/workflows/e2e.yml`). Only the native
boundaries are faked (`integration_test/support/app_harness.dart`): OS
permission answers, TTS, notifications, and the camera.

**Camera.** Emulators have no usable camera, and running ML Kit on a full
video takes hours there. The E2E camera is a replay of recorded poses
(`integration_test/e2e/support/replay_camera.dart`): the fake camera streams
frames at the clip's real frame times and the fake ML Kit channel answers each
frame with the clip's landmarks. The app's own frame path (`_onFrame` →
`_consumePose` → `RepCounter`) counts the reps; no app or engine code changes.

| Clip | Exercise | Reps | Source |
|---|---|---|---|
| `synthetic_push_up` | push-up | 6 (2 in E, 3 in D) | built from the real support-frame medians of `test/placement_guide_test.dart` (`support/synthetic_push_up.dart`): there is no push-up pose fixture yet |
| `squat_pexels_9001924` | squat | 3 | `test/fixtures` (Pexels License) |
| `situp_pexels_8026878` | crunch | 4 | same; landscape clip placed in a portrait frame |
| `jumping_jack_pexels_5025960` | jumping jack | 10 | same |

The beta clips are copied into `support/pose_clips.g.dart` by
`tool/make_e2e_pose_clips.py` (the device cannot read `test/fixtures`).

## Scenarios

| | Journey | Checks |
|---|---|---|
| A | fresh install → Skip → "Start my first push-up" → camera → push-up clip → Save | reps = clip −1…clip; result page shows them |
| B | Exercises → squat / crunch / jumping jack (`ENABLE_BETA_EXERCISES`) | holding still 12 s = 0; the clip counts > 0 and within ±1; "Count wrong?" saved on the device |
| C | Progress › History, plan overview, Workout reminders | history opens; plan overview; reminder switch on → off (device only: the host has no notifications plugin) |
| D | Profile › Sign in with email (fresh staging account) → push-up → Coach review → Home | three review lines or the offline fallback; daily pick card |
| E | result → video program → Decline; train again; Settings › beta videos → Accept; a session queued | decline keeps training; queued job listed in Beta videos; fake server, no R2 traffic |
| F | Profile › Delete account | `delete-done`; the clean-up step deletes the account too if F did not run |

D and F need the staging secrets; without them they are **skipped**, not
failed. Each step takes a screenshot (artifact `e2e-android` / `e2e-ios`).

## When it runs

Nightly (02:23 Vietnam time), on dispatch, and on PRs labelled `needs-e2e`
(CI_POLICY.md). Not a required check. The repository is public, so hosted
Linux and macOS minutes are free.

## Secrets (owner sets them in GitHub › Settings › Secrets › Actions)

| Name | Use |
|---|---|
| `E2E_STAGING_SERVICE_ROLE_KEY` | `tool/e2e_account.py` creates `e2e-<run>@repcoach-ai.duckdns.org` (random password, masked, never printed) and deletes it at the end |
| `E2E_STAGING_PUBLISHABLE_KEY` | the app signs in to staging (`SUPABASE_ANON_KEY` define) |

`tool/e2e_account.py` refuses any project but staging.

## Run locally

```bash
cd rep-counter-ai-main/rep_counter_app
bash tool/ci_e2e.sh <device-id>                 # Android: add --flavor store
```

Screenshots land in `build/e2e-shots/`. On the host the same file runs with
`flutter test` through a one-line runner like the ones in `test/qa_journeys/`
(not committed, so the unit-test job stays short): A, B, C and E passed on
Linux; screenshots and the reminder switch need a device.
