#!/usr/bin/env python3
"""Pose replay fixture from a video clip (plan 11 PR C).

    python3 tool/make_pose_fixture.py CLIP.mp4 --exercise squat \\
        --pexels-id 8837118 --reps 4 --out test/fixtures/squat_pexels_8837118.json \\
        [--window 0 20] [--fps 7.5]

Runs MediaPipe Pose (full model) on the clip and keeps, per frame, the 13
landmarks the app's profiles use, in pixels of a 480 px wide view, with
their visibility as the likelihood. The Dart replay tests feed these frames
through a profile's own signal, count gate, placement and RepCounter, so no
video is needed in the repo. `--reps` is the eye count (ground truth).

MediaPipe and the app's ML Kit share the 33-point BlazePose layout but are
not identical: the iOS/Android smoke replay (clip_smoke_set.json) runs ML
Kit on the same clip and is what decides whether an exercise is stable.

Needs ffmpeg, numpy and mediapipe.
"""
from __future__ import annotations

import argparse
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import fetch_guide_clips as fgc  # noqa: E402

# ML Kit PoseLandmarkType name -> MediaPipe index (same BlazePose layout).
LANDMARKS = {
    "nose": 0,
    "leftShoulder": 11, "rightShoulder": 12,
    "leftElbow": 13, "rightElbow": 14,
    "leftWrist": 15, "rightWrist": 16,
    "leftHip": 23, "rightHip": 24,
    "leftKnee": 25, "rightKnee": 26,
    "leftAnkle": 27, "rightAnkle": 28,
}
WIDTH = 480


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("clip", type=pathlib.Path)
    ap.add_argument("--exercise", required=True)
    ap.add_argument("--pexels-id", required=True)
    ap.add_argument("--reps", required=True, type=int)
    ap.add_argument("--out", required=True, type=pathlib.Path)
    ap.add_argument("--window", nargs=2, type=float)
    ap.add_argument("--fps", type=float, default=7.5)
    args = ap.parse_args(argv)

    import mediapipe as mp
    info = fgc.probe(args.clip)
    height = int(round(info["height"] * WIDTH / info["width"] / 2) * 2)
    opts = mp.tasks.vision.PoseLandmarkerOptions(
        base_options=mp.tasks.BaseOptions(
            model_asset_path=str(fgc._pose_model())),
        running_mode=mp.tasks.vision.RunningMode.VIDEO)
    t_ms, frames = [], []
    with mp.tasks.vision.PoseLandmarker.create_from_options(opts) as lm:
        for t, rgb in fgc._frames(args.clip, args.fps, WIDTH, args.window):
            res = lm.detect_for_video(
                mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb.copy()),
                int(t * 1000))
            t_ms.append(int(round(t * 1000)))
            if not res.pose_landmarks:
                frames.append(None)
                continue
            p = res.pose_landmarks[0]
            frames.append([[round(p[i].x * WIDTH, 1), round(p[i].y * height, 1),
                            round(p[i].visibility, 2)]
                           for i in LANDMARKS.values()])
    doc = {
        "source": f"https://www.pexels.com/video/{args.pexels_id}/",
        "license": "Pexels License",
        "exercise": args.exercise,
        "window_s": args.window,
        "fps": args.fps,
        "view": [WIDTH, height],
        "landmarks": list(LANDMARKS),
        "ground_truth_reps": args.reps,
        "counted_by": "eye (Claude) on a numbered rep sheet; not yet "
                      "confirmed by the owner",
        "t_ms": t_ms,
        "frames": frames,
    }
    text = json.dumps(doc, separators=(",", ":"))
    # One frame per line keeps diffs readable.
    text = text.replace("],[[", "],\n[[").replace(",null", ",\nnull")
    args.out.write_text(text + "\n", encoding="utf-8")
    print(f"{args.out}: {len(t_ms)} frames, {len(text) // 1024} KB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
