# 07 · Exercise library (workout-free-videos): plan for PR A and PR B

> **2026-12-17, plan 11 PR A (L-D48):** the two CC0 demo clips of PR A are replaced by Pexels clips for all 8 library exercises (`tool/fetch_guide_clips.py`, `docs/licenses/GUIDE_CLIPS.md`); the barbell note is gone. The PR B smoke clips below (CC0, downloaded in CI) are unchanged. The strings to review for the new clips are at the end of this page.

Status: PLAN — owner decisions recorded (see the end). The owner asked for this on 2026-11-05. Each part becomes its own small PR in a new session. Rules: open PRs only; no merge, deploy or release; no secrets; CI must be green.

## Source

- **Repository:** https://github.com/namnq/workout-free-videos. The README and `data/exercises.json` were read on 2026-11-05.
- **Content:** 57 exercises. Each has a looping 1280×720 H.264 MP4 of 4–8 s, no audio, with `faststart`. The whole set is about 28 MB, with SHA-256 checksums.
- **Data per exercise:** `id`, `slug`, `name`, `primaryMuscle`, `secondaryMuscles`, `equipment`, `level`, `type`, `jointStress`, `gear`, 3 English `cues`, and `translations`.
- **Translations:** `de`, `es`, `fr`, `it` and `ja`. **There is no `vi` for names or cues.** Vietnamese exists only for the muscle and equipment labels.
- **Licence:** CC0 1.0 (public domain), covering videos, data and code. No credit is required. We credit the source anyway, as a courtesy.
- **Hot-link:** jsDelivr with a pinned tag, for example `https://cdn.jsdelivr.net/gh/namnq/workout-free-videos@v2.0.0/media/video/<slug>.mp4`. Ids and slugs are stable.

## Match against the app's exercises

The app has four profiles (`lib/exercise.dart`): `push_up`, `pull_up` (locked: not visible in the store), `curl` and `overhead_extension`.

| App id | Library match | Fit |
|---|---|---|
| `push_up` | **none** (no push-up clip in the 57) | — |
| `pull_up` | `l02` `wide-grip-pull-up` (pull-up bar) | good: same movement; the grip is wide |
| `curl` | `b01` `standing-barbell-curl` (closest), or `b02` `incline-dumbbell-curl` | partial: a barbell, not a dumbbell; mark it "similar movement" |
| `overhead_extension` | **none** (`t02` is a lying EZ-bar skullcrusher) | — |

Consequences:

- **PR A** shows a clip for `pull_up` and `curl` only. `push_up` and `overhead_extension` keep the current guide, with no clip.
- **PR B** has a very small first smoke set: `l02` for pull-up, and possibly `b01` for curl. **There is no push-up clip**, so push-up counting cannot be smoke-tested from this library. The owner's long real videos are needed for that.

## PR A · Movement guide in the app

**Scope:** UI only. The exercise detail page (`ExerciseDetailPage`) and the pre-start screen of a workout (Train sheet / camera gate before `CameraPage` starts). No change to the camera, pose detection or the rep engine.

1. **Mapping.** A new `ExerciseGuideClip` table (`lib/features/exercises/data/exercise_guide_clips.dart`):
   - fields: `appId → {slug, sourceId, fit: exact|similar, cuesEn[3], cuesVi[3], cuesViReviewed: bool}`;
   - only `pull_up → l02` and `curl → b01`, with `fit: similar` for the curl.
2. **Cues.**
   - EN: copied from `exercises.json`.
   - VI: the library has none. Translate them, set `cuesViReviewed: false`, and show nothing different to users.
   - List the strings to review in this doc, so the owner can check them.
   - Put the strings in ARB files, keeping `lib/l10n` and the handoff copies identical.
3. **Loading the clips.** Recommendation: **bundle in assets only the clips the app uses** (2 files, about 0.5–1 MB in total; check the exact sizes when downloading), with their SHA-256 checksums recorded.

   | | Bundle in assets | Stream from jsDelivr (pinned tag) + cache |
   |---|---|---|
   | Size | adds about 1 MB to the app for 2 clips | 0 in the app |
   | Offline | works | first view needs network; after that, cache |
   | Privacy / App Store | no third-party request | a request to a CDN; mention it in the privacy notes |
   | Failure modes | none | CDN down, blocked network → fall back to text cues |
   | Updates | ship a new build | change the tag |

   Bundling wins for 2 clips. Revisit if the app grows to many exercises.
4. **Player.** `video_player` is already a dependency. Use an autoplay, muted, looping player that respects reduced motion: when motion is reduced, show the first frame and a play button. Add a semantic label for the clip.
5. **Credit.** Name the source and CC0 in `docs/` (a third-party notices file) and on the About / Licences screen, with the source repository link.
6. **Tests.**
   - Widget tests: the detail page shows the clip widget and 3 cues for `pull_up` and `curl`, in EN and VI. `push_up` shows no clip and no error.
   - Reduced motion shows the poster.
   - The asset exists, and its size and SHA-256 match the recorded values.
   - CI needs no network, because the clips are committed.

## PR B · Clips as the first counting smoke set (measure only)

**No change to the counting algorithm.**

1. **Clips:** `l02` (pull-up), plus `b01` (barbell curl) if the curl profile is worth a check. Each is 4–8 s.
2. **Ground truth:**
   - Count the reps by eye, watching frame by frame.
   - Record them in a new manifest `test/fixtures/clip_smoke_set.json` with fields `human_ground_truth`, `counted_by: "eye, sample clip"`, `source_id`, `slug`, `sha256` and `fit`.
   - A looping clip that starts mid-rep can show a partial rep at each end. Count only full reps, and note any partial ones.
3. **Replay:** run the existing replay harness (iOS `ios-ci.yml` and Android `android-replay.yml`) on the clip.
   - **CI blocker:** the harness takes a fixed fixture list and runs about 40 min to 2 h per video. A short clip needs a separate, fast job, for example `smoke-replay.yml` with a matrix over the manifest.
   - **Pull-up limit:** the harness opens the workout for the fixture's exercise, but `pull_up` is hidden from users. Check that the CI video mode can open a locked exercise. If it cannot, that needs a small harness-only change.
   - **Clip length:** a 4–8 s clip may be shorter than the app's ready, countdown and placement steps. Play the clip **looped N times** (for example 5 loops) and compare against N × the reps per loop.
4. **Report table** (PR description and a doc):

   | clip | real reps | app counted | right | missed | extra | reason |
   |---|---|---|---|---|---|---|

   "Reason" is filled from the CI debug log (`placement`, `gate`, `raw_l/raw_r`, `signal`, `head`). Examples: pose lost, camera angle, shallow, gate closed.
5. **Scope:** a separate fast replay set that never changes the baselines of the three reference videos.

## Owner decisions (2026-11-05)

1. **Curl clip:** use `b01` `standing-barbell-curl`, labelled "minh hoạ với tạ đòn" (EN: "shown with a barbell").
2. **Loading:** bundle the clips in the app (about 1 MB). No CDN streaming.
3. **Credit:** put the source and CC0 on the existing About / Licences screen. Do not add a new screen.
4. **Push-up:** keep the current skeleton guide. Push-up counting will be tested on the owner's long real videos, not on this library.

## PR A status: Vietnamese strings to review

PR A adds these strings to `app_vi.arb` (and the handoff copy). The library has no Vietnamese, so the cues are our own translation (`cuesViReviewed: false` in `exercise_guide_clips.dart`; the ARB description says "needs review"). Nothing different is shown to users. Please check them:

| Key | EN (from the library for cues) | VI (to review) |
|---|---|---|
| `guideCuePullUp1` | Start from a dead hang | Bắt đầu từ tư thế treo thẳng tay |
| `guideCuePullUp2` | Pull the chest toward the bar | Kéo ngực về phía xà |
| `guideCuePullUp3` | Lower all the way each rep | Mỗi rep đều hạ người xuống hết |
| `guideCueCurl1` | Elbows stay pinned to the sides | Khuỷu tay giữ sát hai bên người |
| `guideCueCurl2` | Curl without leaning back | Cuốn lên mà không ngả người ra sau |
| `guideCueCurl3` | Lower all the way to full extension | Hạ xuống đến khi duỗi thẳng tay |
| `guideClipTitle` | How it's done | Cách thực hiện |
| `guideClipBarbellNote` | Shown with a barbell | Minh hoạ với tạ đòn |
| `guideClipPullUpLabel` | Looping demo video: wide-grip pull-up, seen from behind | Video mẫu lặp lại: kéo xà tay rộng, nhìn từ phía sau |
| `guideClipCurlLabel` | Looping demo video: standing barbell curl | Video mẫu lặp lại: đứng cuốn tạ đòn |
| `guideClipPlay` / `guideClipPause` | Play / Pause demo video | Phát / Tạm dừng video mẫu |
| `settingsDemoVideosTitle` | Exercise demo videos | Video mẫu động tác |
| `settingsDemoVideosBody` | The pull-up and curl demo videos come from workout-free-videos by namnq, released under CC0 1.0 (public domain). No credit is required; we credit the source anyway. | Video mẫu kéo xà và cuốn tạ lấy từ bộ workout-free-videos của namnq, phát hành theo CC0 1.0 (phạm vi công cộng). Nguồn này không yêu cầu ghi công; chúng tôi vẫn ghi nguồn. |
| `settingsDemoVideosOpen` | Open source page | Mở trang nguồn |

When reviewed, update `app_vi.arb` (both copies) and set `cuesViReviewed: true`.

## PR B status: clip smoke set (measure only)

- **Manifest:** `test/fixtures/clip_smoke_set.json`. Both clips have **1 full rep per loop** with no partial rep, because the loop seam is at the start position (hang / arms extended). They are counted by eye, frame by frame (`counted_by: "eye, sample clip"`). Each is replayed **10 loops → 10 real reps**.
- **Job:** `.github/workflows/smoke-replay.yml`. It runs on `workflow_dispatch` and on PRs that change its own files.
  1. It downloads each clip from jsDelivr at the pinned tag and verifies its size and SHA-256.
  2. It loops the clip and re-encodes it all-intra (`ffmpeg -stream_loop 9 … -g 1`). The source has a single keyframe, and the iOS extractor (`AVAssetImageGenerator`, default tolerance) snaps to keyframes, so a `-c copy` loop gave iOS the same frame at every sample.
  3. It replays the clip on the iOS Simulator and the Android emulator (`tool/ci_ios_clip_replay.sh`, `tool/ci_android_replay.sh`).
  4. `tool/report_clip_smoke.py` writes the table to the job summary.
- **Failures:** no job fails on a count. A job fails only when the harness breaks: there is no result, or the replay opened another exercise.
- **Locked exercise:** CI video mode now takes `REPCOACH_CI_VIDEO_EXERCISE` (default `push_up`). `ciVideoProfile` searches all engine profiles, so the locked pull-up opens. The start line reports `exercise=<id>`, and the report checks it.
- **Unchanged:** the three reference replays and `video_ground_truth.json`.
- **Results:** in the PR B description, from the smoke run.

## Owner recording: dumbbell curl (`clip-real-curl-img0967`, measure only)

- **Source:** `IMG_0967.MOV`, filmed by the project owner, stored outside this public repo (internal id `owner-img0967`; link: ask the owner). It is **not** in the repo: the manifest keeps the link, 2,047,522,941 bytes and SHA-256 `51484f0a278348ed0a28d5206498f85ebea0738abbf37eb6a6bdc85deeb71289`. 693.9 s, H.264 1920×1080 stored with a 90° rotation (portrait 1080×1920), ~60 fps.
- **View:** front, portrait, phone low on the floor about 2 m away and looking slightly up. While standing, the frame runs from the head to mid-shin; dumbbells at the hips sit near the left and right edges and the curled dumbbell rises to the face. Between sets the owner walks out, sits side-on on a chair in the background, kneels with the back to the camera or stretches. The clip starts and ends on a torso close-up while the phone is handled.
- **Ground truth:** 4 sets of alternating curls, **65 single-arm curls** (19 / 14 / 16 / 16). The app counts each arm (`TwoArmMerger`), so one arm going up and down is one rep. Counted **by eye by the agent** on 2 fps contact sheets, using a 10 fps motion trace as a pointer, with timestamps ±0.5 s. **Not yet checked by a person** (`human_reviewed: false`). Each rep's time and side are in the manifest.
- **Rep Annotator:** no tool of that name exists in this repo or on any branch. The per-rep timestamps in the manifest are the annotation.
- **Replay input:** CI re-encodes the verified source all-intra at 5 fps, 720×1280 (~290 MB). This matches the replay sampling (one frame every 200 ms, at most 480 px wide), so each sample is an exact frame on iOS and Android.
- **Report:** `report_clip_smoke.py` adds a per-set table: real / app / right / missed / extra, ready → first countable sample, first count, stuck, the main not-countable status, and the frames each required landmark spent outside the guide or missing. It also lists reps added during rest. The landmark tally comes from CI-only `out=`/`miss=` fields that `_runCiVideo` adds to the 5 s status line.
- **Results (smoke run 42186193857, commit `eaac558`):** "right" counts only reps inside a set; a rep added during rest is extra.

  | platform | real | app | right | missed | extra |
  |---|---|---|---|---|---|
  | iOS | 65 | 12 | 1 | 64 | 11 (all during rest: 85–200 s +6, 495–545 s +5) |
  | Android | 65 | 7 | 3 | 62 | 4 (all during rest: 495–545 s +4) |

  Per set, on both platforms:
  - **Sets 1 and 2 are stuck in positioning the whole set** (`partiallyOut`, "3/6 landmarks outside the guide"). Left wrist and left elbow are outside the curl guide `Rect(0.20, 0.10, 0.80, 0.95)` in almost every frame, left shoulder in about half, and right wrist often. The lifter stands off-centre, and the dumbbells at the hips sit near the frame edges.
  - **Sets 3 and 4 are mostly `tooNear`:** shoulder width is 42–49 % of the short side, above the curl maximum of 42 %. Both wrists are outside the guide in nearly every frame. Set 3 counted 1 rep (iOS) or 3 reps (Android) in the one or two samples that passed. Set 4 counted none.
  - **Positioning passes only during rest,** when the lifter is small in the background. From 60 s (iOS) or 65 s (Android) the workout is active while the owner sits or stretches. All the extra reps come from these windows: arm movements while seated, then towel or stretch moves.
  - The CC0 sample clips give the same counts as in PR B: pull-up 9/10 and barbell curl 0/10 on both platforms.

## Curl placement fixes (L-D39, curl only)

Approved by the owner on 2026-11-10 (proposals 1–3 from the owner recording above).

- **Guide follows the shoulders:** the curl zone is 90 % of the view wide, centred on the shoulder midpoint and cut at the frame edge. Only shoulders and elbows must be inside; wrists and dumbbells may reach or leave the frame edge.
- **Distance:** shoulder width 25–55 % of the short side (was 12–42 %). In the sets the lifter's shoulders span 39–50 % (5th–95th percentile); during rest, standing far in the background, 16–23 %.
- **Standing gate:** both shoulders, elbows and hips seen; torso within 25° of vertical, shoulders above hips; if a knee is seen, the thigh is at least half the torso length in the image. Sitting, kneeling and bending fail. The gate also keeps the session in positioning.
- **Why the old guide failed:** the app shows the camera with `BoxFit.cover`. On a phone screen (about 9:19.5) a 9:16 video loses about 9 % on each side, so dumbbells at the hips land on or past the edge.
- **Pre-check (MediaPipe on the 5 fps replay input, cover crop for a 2.17 screen; ML Kit in CI is the real test):**

  | window | old ready | new ready |
  |---|---|---|
  | set 1 | 8.8 % | 89.6 % |
  | set 2 | 7.7 % | 100 % |
  | set 3 | 19.2 % | 97.6 % |
  | set 4 | 3.8 % | 100 % |
  | rest | 5.0 % | 5.3 % |

  Rest frames that still pass: walking out right after a set, and standing close to the camera while stretching. No placement rule can tell these from a set.
- **Results:** in the PR description, from the smoke run and the reference replays.

## Plan 11 PR A: Pexels clips for all 8 exercises (L-D48)

- **Clips:** one repetition each, cut by `tool/fetch_guide_clips.py` from `tool/guide_clips_manifest.json`. Sources, cuts and checksums: `docs/licenses/GUIDE_CLIPS.md` (generated).
- **Download:** the official Free download link `https://www.pexels.com/download/video/<id>/` (tries `?w=1920&h=1080`, then portrait sizes, then the original), with a normal browser User-Agent and retries. No API, no key, no page scraping. With `--offline` the script only reads `<source-dir>/<id>.mp4`, for files downloaded by hand.
- **Cut:** `--auto` finds one rep with MediaPipe pose landmarks (a per-exercise difference of two body parts, from start position to start position, the two ends most alike) and pins `in`/`out` in the manifest. Pull-up was set by hand (29.35–31.10 s): the auto cut started mid-pull. A rep shorter than 4 s is slowed down (frame blending) to about 4.4 s; the factor is recorded as `speed` (max 3×).
- **Format:** MP4 H.264 1280×720, 30 fps, no audio, `faststart`, bit-exact flags (a re-run gives the same bytes); portrait sources sit on a blurred copy of themselves; `crop` zooms curl and pull-up. Poster: first frame, 640 px.
- **Where it shows:** exercise page and the Train sheet opened from it. The Train button sheet (today's plan + free push-up) shows no clip, so the main flow keeps its length.
- **Clip notes for review:** the sit-up clip (8026878) is a crunch: no clip in the shortlist shows a full sit-up. PM decision (2026-12-17): the app counts crunches; the card is "Crunch" in EN and keeps "Gập bụng" in VI, and the guide says the shoulders lift without sitting all the way up (id stays `situp`). Overhead extension (6286166) is one-arm, chest up. Squat and lunge are slow reps (7.4 s and 7.8 s at real speed).

### Strings to review (EN and VI are our own)

| Key | EN | VI |
|---|---|---|
| `overheadName` | Overhead extension | Duỗi tay sau qua đầu |
| `legacyExercisePickerSquat` | Squat | Ngồi xổm |
| `legacyExercisePickerJumpingJack` | Jumping jack | Bật nhảy dang tay |
| `guideClipPushUpLabel` | Looping demo video: push-up, seen from the front at an angle | Video mẫu lặp lại: hít đất, nhìn chéo phía trước |
| `guideClipPullUpLabel` | Looping demo video: pull-up, seen from the front | Video mẫu lặp lại: kéo xà, nhìn từ phía trước |
| `guideClipCurlLabel` | Looping demo video: standing dumbbell curl | Video mẫu lặp lại: đứng cuốn tạ đơn |
| `guideClipOverheadLabel` | Looping demo video: one-arm overhead dumbbell extension, seen from the side | Video mẫu lặp lại: duỗi tay sau qua đầu với tạ đơn một tay, nhìn từ bên cạnh |
| `guideClipSquatLabel` | Looping demo video: bodyweight squat, seen from the side | Video mẫu lặp lại: ngồi xổm không tạ, nhìn từ bên cạnh |
| `guideClipSitUpLabel` | Looping demo video: crunch, seen from the side | Video mẫu lặp lại: gập bụng kiểu crunch (không ngồi dậy hết), nhìn từ bên cạnh |
| `guideClipJumpingJackLabel` | Looping demo video: jumping jack, seen from the front | Video mẫu lặp lại: bật nhảy dang tay, nhìn từ phía trước |
| `guideClipLungeLabel` | Looping demo video: lunge, seen from the side | Video mẫu lặp lại: chùng chân, nhìn từ bên cạnh |
| `guideCuePullUp1` | Start from a dead hang | Bắt đầu từ tư thế treo thẳng tay |
| `guideCuePullUp2` | Pull the chest toward the bar | Kéo ngực về phía xà |
| `guideCuePullUp3` | Lower all the way each rep | Mỗi rep đều hạ người xuống hết |
| `guideCueCurl1` | Elbows stay pinned to the sides | Khuỷu tay giữ sát hai bên người |
| `guideCueCurl2` | Curl without leaning back | Cuốn lên mà không ngả người ra sau |
| `guideCueCurl3` | Lower all the way to full extension | Hạ xuống đến khi duỗi thẳng tay |
| `guideCuePushUp1` | Hands under the shoulders, body in one straight line | Tay đặt dưới vai, người thẳng một đường |
| `guideCuePushUp2` | Lower the chest until the elbows pass 90° | Hạ ngực đến khi khuỷu tay gập quá 90° |
| `guideCuePushUp3` | Push back up to straight arms | Đẩy lên đến khi duỗi thẳng tay |
| `guideCueOverhead1` | Hold the dumbbell overhead, arms straight | Giữ tạ trên đầu, tay duỗi thẳng |
| `guideCueOverhead2` | Bend only at the elbows, lowering behind the head | Chỉ gập khuỷu tay, hạ tạ ra sau đầu |
| `guideCueOverhead3` | Elbows point up and stay close to the head | Khuỷu tay hướng lên, giữ sát đầu |
| `guideCueSquat1` | Feet shoulder-width apart, chest up | Hai chân rộng bằng vai, ngực mở |
| `guideCueSquat2` | Sit back and down until the thighs are level | Đẩy hông ra sau, hạ đến khi đùi song song sàn |
| `guideCueSquat3` | Push through the heels to stand tall | Dồn lực xuống gót chân để đứng thẳng lên |
| `guideCueSitUp1` | Lie on your back, knees bent, feet flat | Nằm ngửa, co gối, bàn chân đặt sát sàn |
| `guideCueSitUp2` | Curl the shoulders up; don't sit all the way up | Cuộn vai lên, không ngồi dậy hết |
| `guideCueSitUp3` | Lower slowly, without pulling on the neck | Hạ xuống chậm, không kéo cổ |
| `guideCueJumpingJack1` | Start with feet together, arms by the sides | Bắt đầu chụm chân, tay xuôi hai bên |
| `guideCueJumpingJack2` | Jump the feet wide as the arms go overhead | Bật dang chân, đồng thời đưa tay lên quá đầu |
| `guideCueJumpingJack3` | Jump back to the start and land softly | Bật về tư thế đầu, tiếp đất nhẹ nhàng |
| `guideCueLunge1` | Step one foot forward, torso upright | Bước một chân lên trước, giữ thân thẳng |
| `guideCueLunge2` | Lower until both knees bend about 90° | Hạ người đến khi hai gối gập khoảng 90° |
| `guideCueLunge3` | Push through the front heel to come up | Dồn lực gót chân trước để đứng lên |
| `settingsDemoVideosBody` | The exercise demo videos are cut from videos on Pexels (pexels.com), used under the Pexels License. No credit is required; we credit the source anyway. | Video mẫu động tác được cắt từ các video trên Pexels (pexels.com), dùng theo Giấy phép Pexels. Nguồn này không yêu cầu ghi công; chúng tôi vẫn ghi nguồn. |
