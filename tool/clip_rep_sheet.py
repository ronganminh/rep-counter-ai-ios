#!/usr/bin/env python3
"""Numbered rep contact sheet for a smoke clip (plan 11 PR B).

    python3 tool/clip_rep_sheet.py CLIP.mp4 --exercise push_up \\
        [--window 0 20] --out sheet.jpg [--json reps.json]

Finds the reps with MediaPipe pose landmarks (the same per-exercise signal
as tool/fetch_guide_clips.py) and draws one tile per rep at its turning
point ("#3 · 7.4 s"), plus a strip of the signal with the reps marked. The
sheet is a pointer for a person, who confirms or corrects the count: the
ground truth in clip_smoke_set.json is what the person signs off
(`human_reviewed`), not this script's guess.

Curl counts each arm (the app's unit: one arm up and down is one rep).

Needs ffmpeg, numpy, Pillow and mediapipe (`pip install mediapipe pillow`).
"""

from __future__ import annotations

import argparse
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import fetch_guide_clips as fgc  # noqa: E402

# Curl: one signal per arm (wrist minus shoulder, image left/right).
PER_ARM = {"curl": (((15,), (11,)), ((16,), (12,)))}


def signals(path, exercise, window, rate):
    import mediapipe as mp
    import numpy as np
    groups = PER_ARM.get(exercise) or (fgc.SIGNALS[exercise][:2],)
    start = fgc.SIGNALS[exercise][2]
    opts = mp.tasks.vision.PoseLandmarkerOptions(
        base_options=mp.tasks.BaseOptions(
            model_asset_path=str(fgc._pose_model())),
        running_mode=mp.tasks.vision.RunningMode.VIDEO)
    ts, frames, sig = [], [], [[] for _ in groups]
    with mp.tasks.vision.PoseLandmarker.create_from_options(opts) as lm:
        for t, rgb in fgc._frames(path, rate, 480, window):
            res = lm.detect_for_video(
                mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb.copy()),
                int(t * 1000))
            ts.append(t)
            frames.append(rgb)
            for k, (a, b) in enumerate(groups):
                v = np.nan
                if res.pose_landmarks:
                    p = res.pose_landmarks[0]
                    ya = [p[i].y for i in a if p[i].visibility > 0.5]
                    yb = [p[i].y for i in b if p[i].visibility > 0.5]
                    if ya and yb:
                        v = float(np.mean(ya) - np.mean(yb))
                sig[k].append(v)
    out = []
    for s in sig:
        s = np.array(s)
        ok = ~np.isnan(s)
        if ok.sum() >= 5:
            s = np.interp(np.arange(len(s)), np.flatnonzero(ok), s[ok])
        else:
            s = np.zeros(len(s))
        s = np.convolve(s, np.ones(3) / 3, mode="same")
        out.append(-s if start == "max" else s)  # start position = low
    return np.array(ts), frames, out, (~np.isnan(np.array(sig[0]))).mean()


def reps(ts, s, rate):
    """Turning points away from the start position (signal peaks)."""
    import numpy as np
    span = np.percentile(s, 95) - np.percentile(s, 5)
    if span < 0.03:
        return []
    found = []
    half = int(rate * 0.4)
    for i in range(1, len(s) - 1):
        lo, hi = max(0, i - half), min(len(s), i + half + 1)
        if s[i] != s[lo:hi].max():
            continue
        # Prominence over the start position on both sides (within 4 s).
        w = int(rate * 4)
        left = s[max(0, i - w):i].min() if i else s[i]
        right = s[i + 1:i + 1 + w].min() if i + 1 < len(s) else s[i]
        if s[i] - max(left, right) >= 0.45 * span:
            # A new rep only after a return toward the start position;
            # otherwise it is the same rep (a held or wobbly turning point).
            if found and s[found[-1]:i].min() > max(s[found[-1]], s[i]) \
                    - 0.45 * span:
                if s[i] > s[found[-1]]:
                    found[-1] = i
                continue
            found.append(i)
    return found


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("clip", type=pathlib.Path)
    ap.add_argument("--exercise", required=True, choices=sorted(fgc.SIGNALS))
    ap.add_argument("--window", type=float, nargs=2)
    ap.add_argument("--rate", type=float, default=10.0)
    ap.add_argument("--out", type=pathlib.Path, required=True)
    ap.add_argument("--json", type=pathlib.Path)
    ap.add_argument("--title", default="")
    args = ap.parse_args(argv)
    from PIL import Image, ImageDraw

    ts, frames, sigs, seen = signals(args.clip, args.exercise, args.window,
                                     args.rate)
    marks = []  # (index, arm)
    for k, s in enumerate(sigs):
        marks += [(i, k) for i in reps(ts, s, args.rate)]
    marks.sort()
    arms = len(sigs) > 1
    tw = 240
    th = int(frames[0].shape[0] * tw / frames[0].shape[1])
    cols = 8
    rows = max(1, -(-len(marks) // cols))
    strip_h = 120
    sheet = Image.new("RGB", (cols * (tw + 4) + 4,
                              40 + rows * (th + 4) + strip_h + 8), "white")
    d = ImageDraw.Draw(sheet)
    d.text((6, 6), f"{args.title}  {args.exercise}  reps found: {len(marks)}"
           f"  (pose seen in {seen:.0%} of frames; a pointer, confirm by eye)",
           fill="black")
    for n, (i, k) in enumerate(marks):
        im = Image.fromarray(frames[i]).resize((tw, th))
        x, y = 4 + (n % cols) * (tw + 4), 40 + (n // cols) * (th + 4)
        sheet.paste(im, (x, y))
        label = f"#{n + 1} {ts[i]:.1f}s" + (f" {'LR'[k]}" if arms else "")
        d.rectangle((x, y, x + 9 * len(label), y + 16), fill="black")
        d.text((x + 3, y + 2), label, fill="yellow")
    # Signal strip.
    y0 = 40 + rows * (th + 4) + 4
    W = sheet.width - 8
    t0, t1 = float(ts[0]), float(ts[-1])
    colors = ["#1f77b4", "#d62728"]
    for k, s in enumerate(sigs):
        lo, hi = float(min(s)), float(max(s))
        pts = [(4 + (t - t0) / max(t1 - t0, 1e-6) * W,
                y0 + strip_h - 6 - (v - lo) / max(hi - lo, 1e-6)
                * (strip_h - 12)) for t, v in zip(ts, s)]
        d.line(pts, fill=colors[k % 2], width=2)
    for n, (i, k) in enumerate(marks):
        x = 4 + (ts[i] - t0) / max(t1 - t0, 1e-6) * W
        d.line((x, y0, x, y0 + strip_h), fill="#999999")
        d.text((x + 2, y0), str(n + 1), fill="black")
    d.text((4, y0 + strip_h - 14), f"{t0:.1f}s", fill="black")
    d.text((W - 40, y0 + strip_h - 14), f"{t1:.1f}s", fill="black")
    sheet.save(args.out, quality=88)
    result = {"exercise": args.exercise, "reps": len(marks),
              "pose_seen": round(float(seen), 3),
              "rep_times_s": [round(float(ts[i]), 2) for i, _ in marks]}
    if arms:
        result["rep_arms"] = ["image_left" if k == 0 else "image_right"
                              for _, k in marks]
    if args.json:
        args.json.write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps(result))
    return 0


if __name__ == "__main__":
    sys.exit(main())
