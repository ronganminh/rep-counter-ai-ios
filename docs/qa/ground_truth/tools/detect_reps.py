"""Detect reps from extracted pose signals (offline QA tool).

Usage: detect_reps.py POSE.json OUT_reps.json --exercise pushup|curl [--hi X --lo Y]
Prints a summary and writes reps with bottom/top sample indices and times.
"""
import argparse
import json
import math

import numpy as np


def angle(a, b, c):
    a, b, c = np.array(a[:2]), np.array(b[:2]), np.array(c[:2])
    u, v = a - b, c - b
    den = np.linalg.norm(u) * np.linalg.norm(v)
    if den < 1e-6:
        return math.nan
    return math.degrees(math.acos(np.clip(np.dot(u, v) / den, -1, 1)))


def signals(frames, aspect=1.0):
    """Return dict of per-sample arrays (nan when missing)."""
    n = len(frames)
    out = {k: np.full(n, np.nan) for k in (
        "t", "el_l", "el_r", "vis_l", "vis_r", "nose_y", "sh_w", "sh_y",
        "hip_y", "wr_l_y", "wr_r_y", "torso")}
    for i, f in enumerate(frames):
        out["t"][i] = f["t"]
        lm = f.get("lm")
        if not lm:
            continue
        sx = lambda p: [p[0] * aspect, p[1]]  # noqa: E731 (correct aspect)
        out["el_l"][i] = angle(sx(lm["l_sh"]), sx(lm["l_el"]), sx(lm["l_wr"]))
        out["el_r"][i] = angle(sx(lm["r_sh"]), sx(lm["r_el"]), sx(lm["r_wr"]))
        out["vis_l"][i] = min(lm["l_sh"][2], lm["l_el"][2], lm["l_wr"][2])
        out["vis_r"][i] = min(lm["r_sh"][2], lm["r_el"][2], lm["r_wr"][2])
        out["nose_y"][i] = lm["nose"][1]
        out["sh_w"][i] = abs(lm["l_sh"][0] - lm["r_sh"][0])
        out["sh_y"][i] = (lm["l_sh"][1] + lm["r_sh"][1]) / 2
        out["hip_y"][i] = (lm["l_hip"][1] + lm["r_hip"][1]) / 2
        out["wr_l_y"][i] = lm["l_wr"][1]
        out["wr_r_y"][i] = lm["r_wr"][1]
        out["torso"][i] = math.hypot((lm["l_sh"][0] - lm["l_hip"][0]) * aspect,
                                     lm["l_sh"][1] - lm["l_hip"][1])
    return out


def smooth(x, k=3):
    """Nan-aware moving median over k samples."""
    y = np.copy(x)
    h = k // 2
    for i in range(len(x)):
        w = x[max(0, i - h): i + h + 1]
        w = w[~np.isnan(w)]
        y[i] = np.median(w) if len(w) else np.nan
    return y


def hysteresis(t, s, hi, lo, min_amp, min_period=0.4, top_is_high=True):
    """Count reps on signal s: rep = top -> bottom -> top.

    top_is_high: True when the 'top' position has the high value (elbow
    angle); the signal is negated otherwise.
    Returns list of (bottom_idx, top_idx, amplitude).
    """
    if not top_is_high:
        s, hi, lo = -s, -lo, -hi
    phase = None
    reps = []
    bottom_i = None
    bottom_v = math.inf
    top_v = -math.inf
    last_top_i = None
    last_rep_t = -math.inf
    for i, v in enumerate(s):
        if math.isnan(v):
            continue
        if phase is None:
            phase = "top" if v > hi else "bottom"
            bottom_v, top_v = v, v
            continue
        if phase == "top":
            if v > top_v:
                top_v, last_top_i = v, i
            if v < lo:
                phase = "bottom"
                bottom_v, bottom_i = v, i
        else:
            if v < bottom_v:
                bottom_v, bottom_i = v, i
            if v > hi:
                # completed bottom -> top
                amp = v - bottom_v
                if bottom_i is not None and amp >= min_amp and t[i] - last_rep_t >= min_period:
                    reps.append([bottom_i, i, round(float(amp), 1)])
                    last_rep_t = t[i]
                phase = "top"
                top_v, last_top_i = v, i
    return reps


def refine_top(s, reps, top_is_high=True, look=20):
    """Move each rep's top index to the extreme of the plateau after it
    (before the next rep's bottom) so the frame shows the real top."""
    sig = s if top_is_high else -s
    out = []
    for k, (b, tp, amp) in enumerate(reps):
        end = reps[k + 1][0] if k + 1 < len(reps) else min(len(s), tp + look)
        end = min(end, tp + look)
        seg = sig[tp:end]
        if len(seg) and not np.all(np.isnan(seg)):
            tp = tp + int(np.nanargmax(seg))
        out.append([b, tp, amp])
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("pose")
    ap.add_argument("out")
    ap.add_argument("--exercise", choices=["pushup", "curl"], required=True)
    ap.add_argument("--hi", type=float)
    ap.add_argument("--lo", type=float)
    ap.add_argument("--min-amp", type=float)
    ap.add_argument("--gate", type=float)
    ap.add_argument("--aspect", type=float, default=1080 / 1920,
                    help="width/height so x,y share units")
    args = ap.parse_args()
    d = json.load(open(args.pose))
    fr = d["frames"]
    S = signals(fr, args.aspect)
    t = S["t"]
    result = {"video": d["video"], "fps": d["fps"], "step": d["step"],
              "exercise": args.exercise}
    if args.exercise == "pushup":
        # Front view, phone on the floor: the head drops toward the camera at
        # the bottom, so nose_y (0 = top of frame) rises. Gate on shoulder
        # width so standing/sitting far from the phone never counts.
        el = np.where(S["vis_l"] > 0.5, S["el_l"], np.nan)
        er = np.where(S["vis_r"] > 0.5, S["el_r"], np.nan)
        with np.errstate(all="ignore"):
            e = smooth(np.nanmean(np.vstack([el, er]), axis=0), 3)
        gate = S["sh_w"] > (args.gate if args.gate is not None else 0.33)
        ny = smooth(np.where(gate, S["nose_y"], np.nan), 3)
        hi, lo, amp = args.hi or 0.62, args.lo or 0.45, args.min_amp or 0.2
        # bottom = HIGH nose_y, so top_is_high=False
        reps = hysteresis(t, ny, hi, lo, amp, min_period=0.5, top_is_high=False)
        reps = refine_top(ny, reps, top_is_high=False)
        result["frame_index_fixed"] = True
        result["signal"] = "nose_y head-drop (gated sh_w>%.2f); angle shown = elbow" % (
            args.gate if args.gate is not None else 0.33)
        result["thresholds"] = {"bottom_above": hi, "top_below": lo, "min_amp": amp}
        def ang(i):
            v = e[i]
            return round(float(v), 1) if not math.isnan(v) else None
        result["reps"] = [{"n": k + 1, "bottom_i": fr[b]["i"], "top_i": fr[tp]["i"],
                           "bottom_t": float(t[b]), "top_t": float(t[tp]),
                           "amp": a, "bottom_angle": ang(b), "top_angle": ang(tp),
                           "bottom_nose_y": round(float(ny[b]), 2),
                           "top_nose_y": round(float(ny[tp]), 2)}
                          for k, (b, tp, a) in enumerate(reps)]
    else:
        # Alternating single-arm curls: count each arm separately.
        hi, lo, amp = args.hi or 130, args.lo or 80, args.min_amp or 40
        allreps = []
        for side, key, vis in (("L", "el_l", "vis_l"), ("R", "el_r", "vis_r")):
            e = smooth(np.where(S[vis] > 0.3, S[key], np.nan), 3)
            # curl: top (contracted) = LOW angle; "bottom"/start = high angle
            reps = hysteresis(t, e, hi, lo, amp, min_period=0.5, top_is_high=False)
            reps = refine_top(e, reps, top_is_high=False)
            for b, tp, a in reps:
                allreps.append({"arm": side, "bottom_i": fr[b]["i"], "top_i": fr[tp]["i"],
                                "bottom_t": float(t[b]), "top_t": float(t[tp]),
                                "amp": a, "bottom_angle": round(float(e[b]), 1),
                                "top_angle": round(float(e[tp]), 1)})
        allreps.sort(key=lambda r: r["top_t"])
        for k, r in enumerate(allreps):
            r["n"] = k + 1
        result["signal"] = "elbow_angle_per_arm (bottom=extended, top=contracted)"
        result["thresholds"] = {"hi": hi, "lo": lo, "min_amp": amp}
        result["reps"] = allreps
    json.dump(result, open(args.out, "w"), indent=1)
    print(f"{args.pose}: {len(result['reps'])} reps")
    for r in result["reps"]:
        print(f"  #{r['n']:3d} {r.get('arm','')} bottom {r['bottom_t']:8.2f}s "
              f"({r['bottom_angle']}°)  top {r['top_t']:8.2f}s "
              f"({r['top_angle']}°) amp {r['amp']}")


if __name__ == "__main__":
    main()
