"""Plot the detection signal per set with rep marks, for miss-checking."""
import json, sys, numpy as np
sys.path.insert(0, '.')
import matplotlib; matplotlib.use("Agg")
import matplotlib.pyplot as plt
from detect_reps import signals, smooth
pose, reps_f, out, ex = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
d = json.load(open(pose)); S = signals(d['frames'], 1080/1920); t = S['t']
R = json.load(open(reps_f))['reps']
if ex == 'pushup':
    sig = smooth(np.where(S['sh_w'] > 0.33, S['nose_y'], np.nan), 3); lab = 'nose_y (gated)'
else:
    sig = None
# sets: gap > 8 s
sets = []
for r in R:
    if sets and r['top_t'] - sets[-1][-1]['top_t'] < 8: sets[-1].append(r)
    else: sets.append([r])
n = len(sets)
fig, axes = plt.subplots(n, 1, figsize=(16, 2.2 * n))
if n == 1: axes = [axes]
for ax, s in zip(axes, sets):
    a, b = s[0]['bottom_t'] - 6, s[-1]['top_t'] + 6
    m = (t >= a) & (t <= b)
    if ex == 'pushup':
        ax.plot(t[m], sig[m], lw=0.8, color='k')
        ax.axhline(0.62, color='r', lw=0.5, ls='--'); ax.axhline(0.45, color='g', lw=0.5, ls='--')
    else:
        ax.plot(t[m], smooth(S['el_l'][m], 3), lw=0.8, color='b', label='elbow L')
        ax.plot(t[m], smooth(S['el_r'][m], 3), lw=0.8, color='orange', label='elbow R')
        ax.axhline(130, color='r', lw=0.5, ls='--'); ax.axhline(80, color='g', lw=0.5, ls='--')
    for r in s:
        ax.axvline(r['bottom_t'], color='r', lw=0.6, alpha=0.6)
        ax.text(r['bottom_t'], ax.get_ylim()[1], str(r['n']), fontsize=7, ha='center', va='top',
                color='red' if r.get('qa_exclude') else 'black')
    ax.set_xlim(a, b); ax.set_title(f"reps #{s[0]['n']}–#{s[-1]['n']}  ({len(s)})  {a+6:.0f}s–{b-6:.0f}s", fontsize=9)
    ax.grid(alpha=0.3)
plt.tight_layout(); plt.savefig(out, dpi=80); print(out)
