#!/usr/bin/env python3
"""Turn a CI replay pose log into a pose fixture for test/support/pose_replay.dart.

The iOS / Android video replay (camera_page._logCiPose) writes the raw ML Kit
pose of every 200 ms frame to `ci-video-poses.jsonl` in the job's artifact.
This writes the same JSON shape as tool/make_pose_fixture.py (MediaPipe), so a
profile can be checked offline on the phone detector's own landmarks:

  python3 tool/ci_poses_to_fixture.py ci-video-poses.jsonl \
      test/fixtures/curl_owner_img0967_mlkit_ios.json \
      --exercise curl --ground-truth 65 --source "IMG_0967 (owner)" \
      --platform ios
"""

from __future__ import annotations

import argparse
import json
import sys

LANDMARKS = [
    "nose",
    "leftShoulder",
    "rightShoulder",
    "leftElbow",
    "rightElbow",
    "leftWrist",
    "rightWrist",
    "leftHip",
    "rightHip",
    "leftKnee",
    "rightKnee",
    "leftAnkle",
    "rightAnkle",
]


def convert(lines: list[str]) -> tuple[list[int], list[object], list[int]]:
    t_ms: list[int] = []
    frames: list[object] = []
    view: list[int] = []
    for raw in lines:
        raw = raw.strip()
        if not raw:
            continue
        row = json.loads(raw)
        t_ms.append(int(row["t"]))
        if not view and row.get("w"):
            view = [int(row["w"]), int(row["h"])]
        pts = row.get("p")
        if pts is None:
            frames.append(None)
            continue
        if len(pts) != len(LANDMARKS):
            raise ValueError(f"t={row['t']}: {len(pts)} points, want {len(LANDMARKS)}")
        frames.append([[round(p[0], 1), round(p[1], 1), round(p[2], 3)] for p in pts])
    return t_ms, frames, view


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("log")
    ap.add_argument("out")
    ap.add_argument("--exercise", required=True)
    ap.add_argument("--ground-truth", type=int, required=True)
    ap.add_argument("--source", required=True)
    ap.add_argument("--platform", choices=["ios", "android"], required=True)
    ap.add_argument("--counted-by", default="see clip_smoke_set.json")
    ap.add_argument("--from-ms", type=int, default=None)
    ap.add_argument("--to-ms", type=int, default=None)
    a = ap.parse_args()

    with open(a.log, encoding="utf-8") as fh:
        t_ms, frames, view = convert(fh.readlines())
    if not t_ms:
        print("empty pose log", file=sys.stderr)
        return 1
    keep = [
        i
        for i, t in enumerate(t_ms)
        if (a.from_ms is None or t >= a.from_ms) and (a.to_ms is None or t <= a.to_ms)
    ]
    t_ms = [t_ms[i] for i in keep]
    frames = [frames[i] for i in keep]
    step = (t_ms[1] - t_ms[0]) if len(t_ms) > 1 else 200
    out = {
        "source": a.source,
        "detector": f"ML Kit pose ({a.platform}, CI video replay)",
        "exercise": a.exercise,
        "window_s": [t_ms[0] / 1000, t_ms[-1] / 1000],
        "fps": round(1000 / step, 2),
        "view": view or [480, 854],
        "landmarks": LANDMARKS,
        "ground_truth_reps": a.ground_truth,
        "counted_by": a.counted_by,
        "t_ms": t_ms,
        "frames": frames,
    }
    with open(a.out, "w", encoding="utf-8") as fh:
        json.dump(out, fh, separators=(",", ":"))
    none = sum(1 for f in frames if f is None)
    print(f"{a.out}: {len(frames)} frames, {none} without a pose, view {out['view']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
