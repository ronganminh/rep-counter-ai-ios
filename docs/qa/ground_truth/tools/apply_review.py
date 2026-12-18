"""Apply QA visual-review marks to a reps JSON.
Usage: apply_review.py REPS.json  'n:exclude:note' 'n-m:exclude:note' 'n:doubt:note' ..."""
import json, sys
p = sys.argv[1]; R = json.load(open(p))
for spec in sys.argv[2:]:
    rng, kind, note = spec.split(':', 2)
    lo, hi = (rng.split('-') + [rng])[:2] if '-' in rng else (rng, rng)
    for r in R['reps']:
        if int(lo) <= r['n'] <= int(hi):
            r.pop('qa_exclude', None); r.pop('qa_doubt', None)
            r['qa_' + kind] = True; r['qa_note'] = note
kept = [r for r in R['reps'] if not r.get('qa_exclude')]
R['qa_count'] = len(kept); R['machine_count'] = len(R['reps'])
R['qa_doubt_count'] = sum(1 for r in kept if r.get('qa_doubt'))
json.dump(R, open(p, 'w'), indent=1)
print(f"machine {R['machine_count']}  qa_kept {R['qa_count']}  of which doubt {R['qa_doubt_count']}")
