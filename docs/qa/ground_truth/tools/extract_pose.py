"""Run MediaPipe PoseLandmarker over a video at a reduced sample rate and
write per-frame landmark signals to JSON (offline QA tool, not app code).

Usage: extract_pose.py VIDEO OUT.json [--step N] [--width W] [--model PATH]
"""
import argparse
import json
import sys
import time

import cv2
import mediapipe as mp
from mediapipe.tasks.python import BaseOptions
from mediapipe.tasks.python import vision

NAMES = {
    0: "nose", 11: "l_sh", 12: "r_sh", 13: "l_el", 14: "r_el",
    15: "l_wr", 16: "r_wr", 23: "l_hip", 24: "r_hip",
    25: "l_knee", 26: "r_knee", 27: "l_ank", 28: "r_ank",
}


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("video")
    ap.add_argument("out")
    ap.add_argument("--step", type=int, default=3)
    ap.add_argument("--width", type=int, default=640)
    ap.add_argument("--model", default="models/pose_landmarker_full.task")
    ap.add_argument("--max-seconds", type=float, default=0)
    args = ap.parse_args()

    cap = cv2.VideoCapture(args.video)
    fps = cap.get(cv2.CAP_PROP_FPS) or 30.0
    total = int(cap.get(cv2.CAP_PROP_FRAME_COUNT))
    opts = vision.PoseLandmarkerOptions(
        base_options=BaseOptions(model_asset_path=args.model),
        running_mode=vision.RunningMode.VIDEO,
        num_poses=1,
        min_pose_detection_confidence=0.5,
        min_pose_presence_confidence=0.5,
        min_tracking_confidence=0.5,
    )
    frames = []
    t0 = time.time()
    idx = -1
    with vision.PoseLandmarker.create_from_options(opts) as lm:
        while True:
            ok = cap.grab()
            if not ok:
                break
            idx += 1
            if idx % args.step:
                continue
            ok, frame = cap.retrieve()
            if not ok:
                break
            ts_ms = cap.get(cv2.CAP_PROP_POS_MSEC)
            if ts_ms <= 0:
                ts_ms = idx * 1000.0 / fps
            if args.max_seconds and ts_ms > args.max_seconds * 1000:
                break
            h, w = frame.shape[:2]
            if w > args.width:
                s = args.width / w
                frame = cv2.resize(frame, (args.width, int(h * s)))
            rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
            img = mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb)
            res = lm.detect_for_video(img, int(ts_ms))
            rec = {"i": idx, "t": round(ts_ms / 1000.0, 3)}
            if res.pose_landmarks:
                p = res.pose_landmarks[0]
                rec["lm"] = {
                    n: [round(p[k].x, 4), round(p[k].y, 4), round(p[k].visibility, 3)]
                    for k, n in NAMES.items()
                }
            frames.append(rec)
            if len(frames) % 500 == 0:
                el = time.time() - t0
                print(f"{idx}/{total} frames, {el:.0f}s, "
                      f"{idx / max(el, 1e-6):.0f} fps", file=sys.stderr, flush=True)
    cap.release()
    json.dump({"video": args.video, "fps": fps, "step": args.step,
               "total_frames": total, "frames": frames}, open(args.out, "w"))
    print(f"done {len(frames)} samples in {time.time() - t0:.0f}s", file=sys.stderr)


if __name__ == "__main__":
    main()
