#!/usr/bin/env python3
"""Download beta sessions (L-D72) from Cloudflare R2, with a manifest.

Testers who opted in upload a whole workout (video, no audio) with the
app's count per set and their own count. Run by the owner on their own
machine: lists completed sessions in ``beta_sessions`` (Supabase, service
role), downloads ``beta/<user>/<session>.mp4`` and its sidecar ``.json`` from
the R2 bucket, and writes ``manifest.json``: one entry per session with the
exercise, the counts, the device and fps, the file's sha256, and a
``smoke_entry`` draft (``kind: beta_session``, ``human_reviewed: false``).
Videos may show faces: keep them OUT of the repo (``--out`` must be outside
it) and delete them when done. Objects expire in R2 after 30 days.

Credentials from the environment only (never on the command line, never
committed). Standard library only.

    export SUPABASE_URL=https://rvysencgtomkzwgdjaqh.supabase.co
    export SUPABASE_SERVICE_ROLE_KEY=...      # Supabase > Settings > API keys
    export R2_ACCOUNT_ID=... R2_BUCKET=repcoach-beta-sessions
    export R2_ACCESS_KEY_ID=... R2_SECRET_ACCESS_KEY=...   # R2 API token (read)
    python3 tool/fetch_beta_sessions.py --out ~/repcoach-beta-sessions --since 2026-12-20

Files already downloaded with the right size are not downloaded again.
"""

from __future__ import annotations

import argparse
import datetime
import hashlib
import hmac
import json
import os
import pathlib
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

SAFE_KEY = re.compile(r"^beta/[0-9a-f-]{36}/[0-9a-f-]{36}\.(mp4|json)$")
SUPABASE_URL_RE = re.compile(r"https://[a-z0-9]+\.supabase\.co")
EXERCISE_RE = re.compile(r"^[a-z0-9_]{1,40}$")
EMPTY_SHA256 = hashlib.sha256(b"").hexdigest()
USER_AGENT = "repcoach-fetch-beta-sessions"


def r2_endpoint(account_id: str) -> str:
    return f"https://{account_id}.r2.cloudflarestorage.com"


# --------------------------------------------------------------- SigV4 ---

def _hmac(key: bytes, msg: str) -> bytes:
    return hmac.new(key, msg.encode("utf-8"), hashlib.sha256).digest()


def _uri_encode(s: str, keep_slash: bool = False) -> str:
    return urllib.parse.quote(s, safe="/~" if keep_slash else "~")


def _canonical_query(query: dict) -> str:
    pairs = sorted((_uri_encode(k), _uri_encode(v)) for k, v in query.items())
    return "&".join(f"{k}={v}" for k, v in pairs)


def _signature(secret, region, service, amz_date, canonical_request):
    day = amz_date[:8]
    scope = f"{day}/{region}/{service}/aws4_request"
    to_sign = "\n".join([
        "AWS4-HMAC-SHA256", amz_date, scope,
        hashlib.sha256(canonical_request.encode("utf-8")).hexdigest(),
    ])
    key = _hmac(("AWS4" + secret).encode("utf-8"), day)
    for part in (region, service, "aws4_request"):
        key = _hmac(key, part)
    return hmac.new(key, to_sign.encode("utf-8"), hashlib.sha256).hexdigest(), scope


def amz_date(now: datetime.datetime) -> str:
    return now.astimezone(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")


def sign_headers(method, host, path, *, access_key, secret_key, region="auto",
                 service="s3", query=None, headers=None,
                 payload_hash=EMPTY_SHA256, now=None):
    """Header auth (AWS SigV4). Returns the headers to send, without host."""
    date = amz_date(now or datetime.datetime.now(datetime.timezone.utc))
    h = {"host": host, "x-amz-content-sha256": payload_hash, "x-amz-date": date}
    for k, v in (headers or {}).items():
        h[k.lower()] = v
    names = sorted(h)
    signed = ";".join(names)
    canonical = "\n".join([
        method, _uri_encode(path, True), _canonical_query(query or {}),
        "".join(f"{n}:{' '.join(str(h[n]).split())}\n" for n in names),
        signed, payload_hash,
    ])
    sig, scope = _signature(secret_key, region, service, date, canonical)
    out = {k: v for k, v in h.items() if k != "host"}
    out["authorization"] = (
        f"AWS4-HMAC-SHA256 Credential={access_key}/{scope}, "
        f"SignedHeaders={signed}, Signature={sig}")
    return out


def presign(method, host, path, *, access_key, secret_key, expires,
            region="auto", service="s3", now=None):
    """Query-string auth (presigned URL, host signed, unsigned payload)."""
    date = amz_date(now or datetime.datetime.now(datetime.timezone.utc))
    scope = f"{date[:8]}/{region}/{service}/aws4_request"
    query = {
        "X-Amz-Algorithm": "AWS4-HMAC-SHA256",
        "X-Amz-Credential": f"{access_key}/{scope}",
        "X-Amz-Date": date,
        "X-Amz-Expires": str(expires),
        "X-Amz-SignedHeaders": "host",
    }
    cq = _canonical_query(query)
    canonical = "\n".join([method, _uri_encode(path, True), cq,
                           f"host:{host}\n", "host", "UNSIGNED-PAYLOAD"])
    sig, _ = _signature(secret_key, region, service, date, canonical)
    return f"https://{host}{_uri_encode(path, True)}?{cq}&X-Amz-Signature={sig}"


# ------------------------------------------------------------ Supabase ---

def list_sessions(base, key, since=None, exercise=None, limit=200):
    """Completed sessions, newest first (PostgREST, service role)."""
    q = {
        "select": "id,user_id,object_key,exercise_id,bytes,sidecar,created_at,completed_at",
        "status": "eq.complete",
        "order": "created_at.desc",
        "limit": str(limit),
    }
    if since:
        q["created_at"] = f"gte.{since}"
    if exercise:
        q["exercise_id"] = f"eq.{exercise}"
    req = urllib.request.Request(
        f"{base}/rest/v1/beta_sessions?{urllib.parse.urlencode(q)}",
        headers={"apikey": key, "Authorization": f"Bearer {key}",
                 "Accept": "application/json", "User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=60) as r:
        rows = json.load(r)
    if not isinstance(rows, list):
        raise SystemExit("unexpected answer from beta_sessions")
    return rows


# ------------------------------------------------------------------ R2 ---

class R2:
    def __init__(self, endpoint, bucket, access_key, secret_key, now=None):
        u = urllib.parse.urlsplit(endpoint)
        self.scheme, self.host = u.scheme, u.netloc
        self.bucket = bucket
        self.access_key, self.secret_key = access_key, secret_key
        self.now = now

    def download(self, key, target: pathlib.Path):
        """Streams [key] to [target] (via a .part file); (bytes, sha256)."""
        if not SAFE_KEY.fullmatch(key):
            raise ValueError(f"unexpected object key {key!r}")
        path = f"/{self.bucket}/{key}"
        headers = sign_headers("GET", self.host, path,
                               access_key=self.access_key,
                               secret_key=self.secret_key, now=self.now)
        headers["User-Agent"] = USER_AGENT
        req = urllib.request.Request(
            f"{self.scheme}://{self.host}{_uri_encode(path, True)}", headers=headers)
        h, size = hashlib.sha256(), 0
        tmp = target.with_name(target.name + ".part")
        with urllib.request.urlopen(req, timeout=300) as r, open(tmp, "wb") as f:
            while chunk := r.read(1 << 20):
                f.write(chunk)
                h.update(chunk)
                size += len(chunk)
        tmp.replace(target)
        return size, h.hexdigest()


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while chunk := f.read(1 << 20):
            h.update(chunk)
    return h.hexdigest()


def manifest_entry(row, sidecar, file, sidecar_file, size, sha):
    sc = {**(row.get("sidecar") or {}), **(sidecar or {})}
    user = sc.get("user_reps")
    app = sc.get("app_reps")
    return {
        "session_id": row["id"],
        "exercise_id": row["exercise_id"],
        "app_reps": app,
        "set_reps": sc.get("set_reps"),
        "user_reps": user,
        "app_minus_user": (app - user)
        if isinstance(app, int) and isinstance(user, int) else None,
        "camera_angle": sc.get("camera_angle"),
        "duration_ms": sc.get("duration_ms"),
        "resolution": sc.get("resolution"),
        "video_bitrate": sc.get("video_bitrate"),
        "fps_baseline": sc.get("fps_baseline"),
        "fps_during": sc.get("fps_during"),
        "fps_drop": sc.get("fps_drop"),
        "device_model": sc.get("device_model"),
        "os_version": sc.get("os_version"),
        "platform": sc.get("platform"),
        "app_version": sc.get("app_version"),
        "created_at": row.get("created_at"),
        "file": str(file),
        "sidecar_file": str(sidecar_file) if sidecar_file else None,
        "bytes": size,
        "sha256": sha,
        # Draft for the smoke set. The tester's count is a claim: the owner
        # confirms it on a contact sheet (GROUND_TRUTH_RULES.md) before
        # setting human_reviewed to true.
        "smoke_entry": {
            "kind": "beta_session",
            "exercise": row["exercise_id"],
            "source": "beta_sessions",
            "beta_session_id": row["id"],
            "bytes": size,
            "sha256": sha,
            "duration_ms": sc.get("duration_ms"),
            "view": sc.get("camera_angle") or "unknown",
            "expected_reps": user,
            "set_reps": sc.get("set_reps"),
            "counted_by": "tester (in-app count)",
            "human_reviewed": False,
        },
    }


def fetch_session(r2, row, out: pathlib.Path):
    """Downloads one session; returns its manifest entry. Raises on error."""
    key = row["object_key"]
    if not SAFE_KEY.fullmatch(key) or not key.endswith(".mp4") \
            or not EXERCISE_RE.fullmatch(row["exercise_id"]) \
            or f"/{row['id']}.mp4" not in key:
        raise ValueError(f"unexpected row {row.get('id')!r}")
    folder = out / row["exercise_id"]
    folder.mkdir(exist_ok=True)
    video = folder / f"{row['id']}.mp4"
    want = int(row["bytes"])
    if video.exists() and video.stat().st_size == want:
        size, sha, fresh = want, sha256_file(video), False
    else:
        size, sha = r2.download(key, video)
        fresh = True
        if size != want:
            video.unlink()
            raise ValueError(f"{row['id']}: {size} bytes, expected {want}")
    sidecar_file, sidecar = folder / f"{row['id']}.json", None
    try:
        r2.download(key[:-4] + ".json", sidecar_file)
        sidecar = json.loads(sidecar_file.read_text(encoding="utf-8"))
    except (urllib.error.URLError, ValueError, OSError) as e:
        print(f"  no sidecar for {row['id']} ({e}); using the row", file=sys.stderr)
        sidecar_file = None
    return manifest_entry(row, sidecar, video, sidecar_file, size, sha), fresh


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--out", required=True, type=pathlib.Path,
                   help="folder for the videos and manifest.json (outside the repo)")
    p.add_argument("--since", help="only sessions created on or after this date (YYYY-MM-DD)")
    p.add_argument("--exercise", help="only this exercise id, e.g. squat")
    p.add_argument("--limit", type=int, default=200)
    args = p.parse_args(argv)

    if args.since and not re.fullmatch(r"\d{4}-\d{2}-\d{2}", args.since):
        print("--since must be YYYY-MM-DD", file=sys.stderr)
        return 2
    if args.exercise and not EXERCISE_RE.fullmatch(args.exercise):
        print("--exercise must be an exercise id like squat", file=sys.stderr)
        return 2
    if not 1 <= args.limit <= 1000:
        print("--limit must be 1..1000", file=sys.stderr)
        return 2

    env = os.environ
    base = env.get("SUPABASE_URL", "").rstrip("/")
    key = env.get("SUPABASE_SERVICE_ROLE_KEY", "")
    r2_vars = ["R2_ACCOUNT_ID", "R2_BUCKET", "R2_ACCESS_KEY_ID", "R2_SECRET_ACCESS_KEY"]
    if not SUPABASE_URL_RE.fullmatch(base) or not key \
            or not all(env.get(v) for v in r2_vars):
        print("Set SUPABASE_URL (https://<ref>.supabase.co), "
              "SUPABASE_SERVICE_ROLE_KEY and " + ", ".join(r2_vars) +
              " in the environment.", file=sys.stderr)
        return 2
    if not re.fullmatch(r"[0-9a-f]{32}", env["R2_ACCOUNT_ID"]):
        print("R2_ACCOUNT_ID must be the 32-character account id.", file=sys.stderr)
        return 2

    repo = pathlib.Path(__file__).resolve().parents[3]
    out = args.out.expanduser().resolve()
    if out == repo or repo in out.parents:
        print("--out must be outside the repository: videos are never committed.",
              file=sys.stderr)
        return 2
    out.mkdir(parents=True, exist_ok=True)

    r2 = R2(r2_endpoint(env["R2_ACCOUNT_ID"]), env["R2_BUCKET"],
            env["R2_ACCESS_KEY_ID"], env["R2_SECRET_ACCESS_KEY"])
    try:
        rows = list_sessions(base, key, args.since, args.exercise, args.limit)
    except urllib.error.HTTPError as e:
        print(f"listing failed: HTTP {e.code}", file=sys.stderr)
        return 1
    entries, failed = [], 0
    for row in rows:
        try:
            entry, fresh = fetch_session(r2, row, out)
        except urllib.error.HTTPError as e:
            print(f"skip {row.get('id')}: HTTP {e.code}", file=sys.stderr)
            failed += 1
            continue
        except (urllib.error.URLError, ValueError, KeyError, OSError) as e:
            print(f"skip {row.get('id')}: {e}", file=sys.stderr)
            failed += 1
            continue
        entries.append(entry)
        print(f"{entry['exercise_id']:>13}  app {entry['app_reps']!s:>4}  "
              f"tester {entry['user_reps']!s:>4}  "
              f"{'new ' if fresh else 'kept'}  {pathlib.Path(entry['file']).name}")
    (out / "manifest.json").write_text(
        json.dumps({"sessions": entries}, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8")
    print(f"{len(entries)} session(s), {failed} failed -> {out / 'manifest.json'}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
