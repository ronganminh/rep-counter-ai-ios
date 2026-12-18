"""Curl rep candidates from wrist-rise (wrist-to-shoulder vertical distance / torso)
per arm, prominence-based. Offline QA tool."""
import json, sys, numpy as np
sys.path.insert(0, '.')
from scipy.signal import find_peaks
from detect_reps import smooth
pose, out = sys.argv[1], sys.argv[2]
prom = float(sys.argv[3]) if len(sys.argv) > 3 else 0.3
windows = [tuple(map(float, w.split('-'))) for w in sys.argv[4].split(',')] if len(sys.argv) > 4 else None
d = json.load(open(pose)); fr = d['frames']; t = np.array([f['t'] for f in fr])
def arr(key, idx): return np.array([f['lm'][key][idx] if 'lm' in f else np.nan for f in fr])
asp = 1080 / 1920
torso = np.hypot((arr('l_sh', 0) - arr('l_hip', 0)) * asp, arr('l_sh', 1) - arr('l_hip', 1))
torso = np.where(torso < 0.05, np.nan, torso)
sig = {'L': (arr('l_wr', 1) - arr('l_sh', 1)) / torso, 'R': (arr('r_wr', 1) - arr('r_sh', 1)) / torso}
vis = {'L': arr('l_wr', 2), 'R': arr('r_wr', 2)}
reps = []
dt = np.nanmedian(np.diff(t))
for arm in ('L', 'R'):
    s = smooth(np.where(vis[arm] > 0.3, sig[arm], np.nan), 5)
    s_f = np.where(np.isnan(s), 1.0, s)  # treat missing as extended
    pk, props = find_peaks(-s_f, prominence=prom, distance=max(1, int(0.8 / dt)))
    for p, lb, rb in zip(pk, props['left_bases'], props['right_bases']):
        if s_f[p] > 0.75:  # not contracted enough
            continue
        reps.append({'arm': arm, 'bottom_i': fr[int(lb)]['i'], 'top_i': fr[int(p)]['i'],
                     'bottom_t': float(t[lb]), 'top_t': float(t[p]),
                     'amp': round(float(s_f[lb] - s_f[p]), 2),
                     'bottom_angle': round(float(s_f[lb]), 2), 'top_angle': round(float(s_f[p]), 2)})
if windows:
    reps = [r for r in reps if any(a <= r['top_t'] <= b for a, b in windows)]
reps.sort(key=lambda r: r['top_t'])
# merge L/R peaks within 0.3 s (both-arm curl or L/R swap) as one rep
merged = []
for r in reps:
    if merged and abs(r['top_t'] - merged[-1]['top_t']) < 0.3:
        merged[-1]['arm'] = 'LR'
        continue
    merged.append(r)
for k, r in enumerate(merged): r['n'] = k + 1
res = {'frame_index_fixed': True, 'video': d['video'], 'fps': d['fps'], 'step': d['step'], 'exercise': 'curl',
       'signal': 'wrist rise = (wrist_y - shoulder_y)/torso; shown as ratio, top=contracted',
       'thresholds': {'prominence': prom, 'contracted_below': 0.75, 'min_gap_s': 0.8, 'windows_s': windows}, 'reps': merged}
json.dump(res, open(out, 'w'), indent=1)
print(len(merged), 'candidates; by arm', {a: sum(1 for r in merged if r['arm'] == a) for a in ('L', 'R', 'LR')})
# print 30-s histogram
for a in range(0, int(t[-1]) + 30, 30):
    c = [r for r in merged if a <= r['top_t'] < a + 30]
    if c: print(f"  {a:4d}-{a+30:4d}s: {len(c):3d}  " + ''.join(r['arm'][0] if r['arm'] != 'LR' else '2' for r in c))
