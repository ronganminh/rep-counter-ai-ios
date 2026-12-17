# 11 · Counting engines for the six remaining exercises: plan

Status: PLAN (owner request 2026-12-17, plan 11 PR C). One PR per exercise, in this order: **squat → sit-up → jumping jack → lunge → pull-up → overhead extension**. Rules: open PRs only; no merge, deploy or release; analyze, tests and the iOS/Android replays green.

## Scope rules (from the owner)

- Each PR adds an `ExerciseProfile` (signal, thresholds, placement fields, count gate) plus a replay fixture from a whole-body Pexels clip and tests. Pull-up and overhead extension already have a profile; their PRs add the fixture and retune that profile only.
- **Not touched:** `rep_counter.dart`, `CameraPage._onFrame`, `_consumePose`, `_handle`, and the push-up and curl profiles. `placement.dart` is not changed either: every placement need below is met with the profile's own fields.
- An exercise whose replay is not stable stays **"Coming soon"** in the store build. It can be tried only with `--dart-define=ENABLE_ALL_EXERCISES=true`. No PR changes `FeatureFlags.visibleExerciseIds`; opening an exercise in the store is a separate owner decision.
- When a profile joins `allExercises`, its legacy "coming soon" picker entry is removed in the same PR so the card is not shown twice. The card keeps its id, name and Pexels guide clip (PR A).

## What the engine gives a profile

The pipeline is fixed; a profile chooses only these:

| Field | Use |
|---|---|
| `signal` | One value per side (`left`, `right`) per frame. |
| `combineArms` | `mean`: average both sides, count once. `perArm`: count each side, merging both within 400 ms. |
| `repHi`, `repLo`, `minAmplitude`, `minPeriod`, `startFromTop` | The hysteresis counter: a rep is a swing past `repLo` and back past `repHi` (or the reverse with `startFromTop`). |
| `smoothWindow`, `smoothDuration` | Rolling mean. At the 5 fps CI replay rate, `smoothDuration` keeps short peaks. |
| `requiredLandmarks` | More than 25% missing → `partiallyOut`. They are also the points checked against the guide zone (more than 35% outside → `partiallyOut`). |
| `orientation` | Only chooses the guide zone: `vertical` → Rect(0.20, 0.10, 0.80, 0.95); `horizontal` → Rect(0.06, 0.35, 0.99, 0.82). |
| `torsoAngleTolerance` | Placement always wants the shoulder→hip axis at **90° on screen** ± this. 90 disables the check. |
| `shoulderWidthFraction` | Distance check: shoulder width / short side of the view. The only distance measure. |
| `countGate`, `countGateGrace` | Pose condition per frame (e.g. standing); rejects reps in the wrong posture. |

Two engine facts drive most choices below:

1. **The torso check wants a vertical torso on screen.** Fine for standing exercises filmed from the front or side. It must be widened for squat (forward lean) and disabled for sit-up (torso goes from flat to upright).
2. **Distance is measured only by shoulder width.** Seen side-on, shoulders overlap: 0.01–0.05 of the short side in every side-view clip below, far under any "too far" limit. Side-view exercises must set the lower limit near 0. "Too far" then relies on the landmarks being found at all.

## Measurements

MediaPipe Pose (full model) on the Pexels shortlist at 7.5 fps, 480 px wide. The values are the 5th / 50th / 95th percentile. Angles are 2-D image angles in degrees. "Shoulders" is shoulder width as a share of the short side. "Torso" is the shoulder→hip axis angle from horizontal.

| Clip | View | Signal p5 / p50 / p95 | Torso p5–p95 | Shoulders p50 |
|---|---|---|---|---|
| squat 8837118 | side, landscape | knee 74 / 133 / 178 | 54–88 | 0.05 |
| squat 9001924 | side, portrait | knee 97 / 152 / 174 | 38–90 | 0.16 |
| squat 7117089 | side, backlit | knee 114 / 157 / 179 | 55–89 | 0.14 |
| squat 6980132 | front, far | knee 95 / 173 / 178 | 82–90 | 0.11 |
| squat 4764175 | front, shins cut | knee 131 / 175 / 179 | 88–90 | 0.31 |
| sit-up 8026878 | side, lying | hip 77 / 122 / 155 | 2–75 | 0.04 |
| sit-up 8026862 | front-oblique, cut at knees | hip 42 / 66 / 118 | 53–83 | 0.34 |
| jumping jack 5025960 | front | wrists above shoulders / torso −1.14 / 0.15 / 0.96; ankle gap / hip width 0.6 / 2.0 / 3.3 | 88–90 | 0.21 |
| jumping jack 32620160 | front, waist up | arms −1.17 / −0.15 / 0.92; no ankles | 87–90 | 0.19 |
| lunge 8233047 | side | knee 89 / 132 / 174 | 70–80 | 0.04 |
| lunge 6390400 | oblique, dark | knee 174 / 175 / 177 (no knee bend) | 84–90 | 0.11 |
| pull-up 10092608 | back, park | elbow 51 / 144 / 175 | 78–89 | 0.12 |
| pull-up 10506829 | far, moving camera | elbow 45 / 131 / 174 | 18–90 | 0.13 |
| overhead 6286166 | side, chest up | elbow 33 / 114 / 138 | 71–85 | 0.08 |
| overhead 6296281 | back-oblique, band | elbow 116 / 141 / 167 | 69–74 | 0.19 |

Notes on the clips:

- **All three sit-up clips are crunches** (shoulders lift, the lower back stays down). A full sit-up reaches a hip angle near 50°. There is no full sit-up clip to check that range.
- **Lunge 6390400 shows no lunge** (knees stay straight), so it is not used.
- **Overhead 6296281 uses a resistance band**, and 6286166 is chest-up only. Neither shows a whole body.
- **Pull-up:** 10441577 is hanging leg raises, not pull-ups; 10506829 has a moving camera and bar tricks. 10092608 (from behind) is the usable one.

## Per exercise

### 1. Squat (`squat`)

- **Signal:** knee angle hip–knee–ankle, `combineArms: mean` (both legs move together). Standing ≈ 170–180°, parallel ≈ 90°, a shallow squat ≈ 110°.
- **Counter:** `repHi` 155, `repLo` 115, `minAmplitude` 35, `minPeriod` 900 ms, `smoothDuration` 350 ms. A 115° bottom keeps shallow reps (7117089 never goes under 114°); depth feedback is a separate, later concern.
- **Placement:** `requiredLandmarks` shoulders, hips, knees and ankles (the whole body). `orientation: vertical`. `torsoAngleTolerance` 60 (forward lean reaches 38° from horizontal). `shoulderWidthFraction` (0.0, 0.60) because of side views.
- **Count gate `_standingLegs`:** ankles below knees below hips on screen, with the ankles at least 0.5 torso length under the hips. This rejects sitting on the floor, lying and kneeling.
- **Placement rule for the user:** phone at hip height, 2–3 m away, side-on or 45°, whole body from head to feet in frame.
- **Fixture:** 8837118 (side) and 9001924 (side, portrait); 6980132 (front, far) as a second view. 4764175 (shins cut) is a negative placement case: it must report `partiallyOut`, not count.
- **Risks:** a front view gives a smaller 2-D knee bend when the knees point at the camera; deep squats hide the far leg side-on (mean of the visible leg); no distance check side-on; sitting down on a chair looks like a squat (the gate does not catch it).

### 2. Sit-up (`situp`)

- **Signal:** hip angle shoulder–hip–knee, `combineArms: mean`. Lying ≈ 130–155°, a crunch top ≈ 75–95°, a full sit-up ≈ 50°.
- **Counter:** `startFromTop` (start lying at a high value), `repHi` 125, `repLo` 100, `minAmplitude` 25, `minPeriod` 900 ms. These are set for crunches because only crunch clips exist; a full sit-up passes them as well.
- **Placement:** `orientation: horizontal` (the wide, low guide zone), `torsoAngleTolerance` 90 (no torso check), `shoulderWidthFraction` (0.0, 0.60). `requiredLandmarks` shoulders, hips and knees.
- **Count gate `_lyingKneesBent`:** knee angle under 140° (knees bent) and the hips no higher than the knees on screen. This rejects standing and walking.
- **Placement rule:** phone on the floor 1.5–2 m away, side-on, the whole body from head to feet in frame.
- **Fixture:** 8026878 (side, lying).
- **Risks:** crunch versus sit-up (one word in the app, two depths: which is counted is an owner decision); arms crossed over the chest hide the shoulders; the far side is hidden in a side view.

### 3. Jumping jack (`jumping_jack`)

- **Signal:** wrists below the shoulders, in torso lengths: (wrist y − shoulder y) / (shoulder–hip distance). `combineArms: mean`. Arms down ≈ +1.1, overhead ≈ −0.9. Torso length is used because it does not change with the arm swing, unlike shoulder width.
- **Counter:** `repHi` 0.5, `repLo` −0.4, `minAmplitude` 0.8, `minPeriod` 450 ms, `smoothWindow` 2, `smoothDuration` 200 ms. A jack takes 0.6–1 s, so at 5 fps a rep is 3–5 samples and smoothing must stay short.
- **Placement:** `requiredLandmarks` shoulders, wrists, hips, knees and ankles, but **not** the elbows. With arms overhead the wrists leave the guide zone; 2 of 10 points out stays under the 35% limit. `orientation: vertical`, tolerance 30, `shoulderWidthFraction` (0.08, 0.50).
- **Count gate `_standingLegs`** (shared with squat).
- **Placement rule:** phone at chest height, 2.5–3 m away, facing the camera, room above the head.
- **Fixture:** 5025960 (front, whole body).
- **Risks:** **the 5 fps CI replay rate** (fast reps can alias; this is the main reason the replay might not be stable); motion blur on the arms; arms-only "jacks" without the leg jump also count (the ankle gap could be required later).

### 4. Lunge (`lunge`)

- **Signal:** knee angle like squat, `combineArms: mean`. In a lunge both knees bend to about 90°, so the mean drops the same way.
- **Counter:** `repHi` 155, `repLo` 120, `minAmplitude` 30, `minPeriod` 900 ms, `smoothDuration` 350 ms. Each lunge (left or right) is one rep.
- **Placement:** like squat, with `torsoAngleTolerance` 30 (the torso stays upright in a lunge: 70–80° in 8233047).
- **Count gate `_standingLegs`.**
- **Placement rule:** side-on, 2.5–3 m away, the whole body in frame, room for a long step.
- **Fixture:** 8233047 (side, park). 6390400 is not used (no knee bend).
- **Risks:** a lunge and a squat give the same signal (the app trusts the chosen exercise); in a side view the back knee is often hidden behind the front leg; walking lunges leave the frame.

### 5. Pull-up (`pull_up`, existing profile)

- No new profile. The PR adds a Pexels replay fixture (10092608, from behind, park) next to the two owner fixtures and checks the current profile against it: elbow 51–175° matches `repHi` 140 / `repLo` 90; shoulders 0.12 sit inside (0.06, 0.45).
- Release gate A8 stays as it is (it needs real-device validation). This PR does not unlock pull-up.
- **Risks:** a park bar outdoors (light behind the person), the camera from behind (no face, wrists against the sky).

### 6. Overhead extension (`overhead_extension`, existing profile)

- **The current signal is wrong for this movement.** `_wristAboveNose` measures how far the wrists rise above the nose: that is an overhead **press**. In a triceps extension the wrists stay above the head the whole time, and only the forearms move behind the head and back.
- **Proposed signal:** elbow angle shoulder–elbow–wrist, `combineArms: mean`. Arms straight up ≈ 140–170°, weight behind the head ≈ 35–60° (6286166: 33–138°). `repHi` 125, `repLo` 75, `minAmplitude` 40, `startFromTop`.
- **Count gate `_elbowsUp`:** both elbows above the shoulders. This rejects curls, presses and arms down.
- **Placement:** `shoulderWidthFraction` (0.0, 0.60) for side views; `requiredLandmarks` shoulders, elbows, wrists and nose (no legs: most people film this from the waist up).
- **Fixture:** 6286166 is chest-up, not whole body, and there is no whole-body clip on the shortlist. The PR uses it but flags this; a whole-body or owner clip is needed before it can come out of "Coming soon".
- **Risks:** the head hides the wrists from the front; elbows flare (the angle stays large); this is a profile change for an exercise that was already reachable through plan sessions (see below).

## Replay fixtures and tests

- Each PR adds `test/fixtures/<exercise>_pexels_<id>.json`: frame times (≈7.5 fps), the landmarks the profile needs (x, y in view pixels, likelihood), the view size, the eye-counted reps and the expected count times. They are made by a small script from the Pexels clip (MediaPipe), so the test does not need the video. No video is committed.
- The Dart test replays the frames through the profile's own `signal`, `countGate`, `evaluatePlacement` and `RepCounter`, the same way `test/pull_up_test.dart` does. It checks the count against the eye count, that nothing is counted during the setup, and the negative placement cases.
- Each PR also adds its clip to the measure-only smoke set (kind `pexels`, PR B), so the full app pipeline runs on the iOS Simulator and the Android emulator. This includes the camera mapping that the Dart test skips. `REPCOACH_CI_VIDEO_EXERCISE` opens any profile in `allExercises`.
- "Stable" for this plan means: the Dart replay matches the eye count exactly; the iOS and Android smoke replays are within ±1 of it; and there are no reps during setup or walk-in. Even when it is stable, the exercise stays behind `ENABLE_ALL_EXERCISES` until the owner opens it.

## Risks across all six

- **MediaPipe in the plan versus ML Kit in the app.** The thresholds are measured with MediaPipe Pose. The app uses ML Kit Pose, which is close (the same 33-point BlazePose topology) but not identical. The CI smoke replay runs ML Kit and is what decides "stable".
- **Stock clips are not phone recordings.** They are filmed by a camera operator, often side-on and landscape. A user's phone is usually in front of them. Each exercise needs at least one owner recording before it is released.
- **Gate leak through plans (found during this work).** Plan sessions start an exercise directly by id (`startPlanTarget`). The Full Body templates include overhead extension (A and C) and pull-up (B and C), so those hidden exercises can already be opened in the store build from a plan session. This is outside this plan; it is listed here so it is decided before more profiles exist.
- **Push-up on Pexels side views (from PR B).** The push-up profile wants a front view (torso vertical on screen, shoulders ≥ 20% of the short side). The Pexels push-up clips are side or oblique views, so the store push-up engine is expected to count few or no reps on them. This is a limit of the camera position the app asks for, not an engine bug.
