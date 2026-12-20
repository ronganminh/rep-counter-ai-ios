#!/usr/bin/env python3
"""Download beta clips (L-D72) for the owner, with a manifest.

Testers who opted in send the video of a set with the app's count and their
own count. This script, run by the owner on their own machine, downloads the
clips from the private bucket ``beta-clips`` and writes ``manifest.json``:
one entry per clip with the exercise, the app's count and the tester's count
(the ground truth candidate), plus a ``smoke_entry`` draft in the shape of
``test/fixtures/clip_smoke_set.json`` (``kind: beta_clip``). Videos stay
OUT of the repo: put them in a fixtures folder outside it, like the owner
recordings.

Needs the service-role key of the project, from the environment only (never
on the command line, never committed):

    export SUPABASE_URL=https://rvysencgtomkzwgdjaqh.supabase.co
    export SUPABASE_SERVICE_ROLE_KEY=...   # Supabase › Settings › API keys
    python3 tool/fetch_beta_clips.py --out ~/repcoach-beta-clips --since 2026-12-20

Clips are deleted on the server after 30 days; download before that.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import pathlib
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

BUCKET = "beta-clips"
SAFE = re.compile(r"^[0-9a-f-]{36}/[0-9a-f-]{36}\.mp4$")


def _request(url, key, accept="application/json"):
    req = urllib.request.Request(url, headers={
        "apikey": key,
        "Authorization": f"Bearer {key}",
        "Accept": accept,
        "User-Agent": "repcoach-fetch-beta-clips",
    })
    return urllib.request.urlopen(req, timeout=120)


def list_clips(base, key, since=None, exercise=None, limit=200):
    q = {"select": "*", "order": "created_at.desc", "limit": str(limit)}
    if since:
        q["created_at"] = f"gte.{since}"
    if exercise:
        q["exercise_id"] = f"eq.{exercise}"
    url = f"{base}/rest/v1/beta_clips?{urllib.parse.urlencode(q)}"
    with _request(url, key) as r:
        rows = json.load(r)
    if not isinstance(rows, list):
        raise SystemExit("unexpected answer from beta_clips")
    return rows


def download(base, key, path, target):
    if not SAFE.match(path):
        raise ValueError(f"unexpected storage path {path!r}")
    url = f"{base}/storage/v1/object/{BUCKET}/{urllib.parse.quote(path)}"
    h = hashlib.sha256()
    size = 0
    tmp = target.with_suffix(".part")
    with _request(url, key, accept="*/*") as r, open(tmp, "wb") as f:
        while chunk := r.read(1 << 16):
            f.write(chunk)
            h.update(chunk)
            size += len(chunk)
    tmp.replace(target)
    return size, h.hexdigest()


def manifest_entry(row, file, size, sha):
    app, user = row.get("app_reps"), row.get("user_reps")
    return {
        "clip": f"beta-{row['exercise_id']}-{row['id'][:8]}",
        "file": str(file),
        "exercise": row["exercise_id"],
        "app_reps": app,
        "user_reps": user,
        "app_minus_user": (app - user) if isinstance(app, int) and isinstance(user, int) else None,
        "camera_angle": row.get("camera_angle"),
        "platform": row.get("platform"),
        "app_version": row.get("app_version"),
        "duration_ms": row.get("duration_ms"),
        "fps_before": row.get("fps_before"),
        "fps_during": row.get("fps_during"),
        "created_at": row.get("created_at"),
        "bytes": size,
        "sha256": sha,
        # Draft for clip_smoke_set.json. The tester's count is a claim: the
        # owner confirms it on a contact sheet (GROUND_TRUTH_RULES.md) before
        # setting human_reviewed to true.
        "smoke_entry": {
            "kind": "beta_clip",
            "exercise": row["exercise_id"],
            "source": "beta_clips",
            "beta_clip_id": row["id"],
            "bytes": size,
            "sha256": sha,
            "duration_ms": row.get("duration_ms"),
            "view": row.get("camera_angle") or "unknown",
            "human_ground_truth": user,
            "counted_by": "tester (in-app count)",
            "human_reviewed": False,
            "loops": 1,
            "reps_per_loop": user,
        },
    }


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--out", required=True, type=pathlib.Path,
                   help="folder for the videos and manifest.json (outside the repo)")
    p.add_argument("--since", help="only clips created on or after this date (YYYY-MM-DD)")
    p.add_argument("--exercise", help="only this exercise id, e.g. squat")
    p.add_argument("--limit", type=int, default=200)
    args = p.parse_args(argv)

    base = os.environ.get("SUPABASE_URL", "").rstrip("/")
    key = os.environ.get("SUPABASE_SERVICE_ROLE_KEY", "")
    if not re.fullmatch(r"https://[a-z0-9]+\.supabase\.co", base) or not key:
        print("Set SUPABASE_URL (https://<ref>.supabase.co) and "
              "SUPABASE_SERVICE_ROLE_KEY in the environment.", file=sys.stderr)
        return 2
    repo = pathlib.Path(__file__).resolve().parents[3]
    out = args.out.expanduser().resolve()
    if out == repo or repo in out.parents:
        print("--out must be outside the repository: clips are never committed.",
              file=sys.stderr)
        return 2
    out.mkdir(parents=True, exist_ok=True)

    try:
        rows = list_clips(base, key, args.since, args.exercise, args.limit)
    except urllib.error.HTTPError as e:
        print(f"listing failed: HTTP {e.code}", file=sys.stderr)
        return 1
    entries, failed = [], 0
    for row in rows:
        folder = out / row["exercise_id"]
        folder.mkdir(exist_ok=True)
        target = folder / f"{row['id']}.mp4"
        try:
            size, sha = download(base, key, row["storage_path"], target)
        except (urllib.error.URLError, ValueError, OSError) as e:
            print(f"skip {row.get('id')}: {e}", file=sys.stderr)
            failed += 1
            continue
        entries.append(manifest_entry(row, target, size, sha))
        print(f"{row['exercise_id']:>13}  app {row.get('app_reps')!s:>3}  "
              f"tester {row.get('user_reps')!s:>3}  {target.name}")
    (out / "manifest.json").write_text(
        json.dumps({"clips": entries}, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8")
    print(f"{len(entries)} clip(s), {failed} failed -> {out / 'manifest.json'}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
