"""Checks tool/fetch_beta_sessions.py against a local fake Supabase + R2 (no
network, no real key) and the AWS SigV4 documentation vectors.

    python3 -I tool/test_fetch_beta_sessions.py
"""
import datetime
import hashlib
import http.server
import importlib.util
import io
import json
import os
import pathlib
import re
import tempfile
import threading
import unittest
from contextlib import redirect_stderr, redirect_stdout

HERE = pathlib.Path(__file__).resolve().parent
_spec = importlib.util.spec_from_file_location("fbs", HERE / "fetch_beta_sessions.py")
m = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(m)

U = "11111111-1111-4111-8111-111111111111"
S1 = "22222222-2222-4222-8222-222222222222"
S2 = "33333333-3333-4333-8333-333333333333"
VIDEO = b"\x00\x00\x00\x18ftypmp42" + b"v" * 1000
ROWS = [
    {"id": S1, "user_id": U, "object_key": f"beta/{U}/{S1}.mp4",
     "exercise_id": "squat", "bytes": len(VIDEO),
     "sidecar": {"app_reps": 21, "user_reps": 20, "set_reps": [11, 10]},
     "created_at": "2026-12-20T09:00:00Z", "completed_at": "2026-12-20T09:30:00Z"},
]
SIDECAR = {"app_reps": 21, "user_reps": 20, "set_reps": [11, 10],
           "device_model": "iPhone15,2", "fps_baseline": 30, "fps_during": 28.5,
           "fps_drop": 0.05, "camera_angle": "side", "duration_ms": 1800000,
           "session_id": S1, "exercise_id": "squat", "bytes": len(VIDEO)}
AK, SK, BUCKET = "AKIDTEST", "secret-test-key", "test-bucket"


class Fake(http.server.BaseHTTPRequestHandler):
    seen = []
    objects = {}

    def do_GET(self):
        Fake.seen.append((self.path, self.headers))
        if self.path.startswith("/rest/v1/beta_sessions"):
            if self.headers.get("Authorization") != "Bearer svc-key":
                return self._send(401, b"{}")
            return self._send(200, json.dumps(ROWS).encode())
        if not self.path.startswith(f"/{BUCKET}/"):
            return self._send(404, b"")
        # Re-sign with the request's date: host, path and headers must agree.
        date = self.headers.get("x-amz-date", "")
        now = datetime.datetime.strptime(date, "%Y%m%dT%H%M%SZ").replace(
            tzinfo=datetime.timezone.utc)
        want = m.sign_headers("GET", self.headers["Host"], self.path,
                              access_key=AK, secret_key=SK, now=now)
        if self.headers.get("Authorization") != want["authorization"]:
            return self._send(403, b"<Error><Code>SignatureDoesNotMatch</Code></Error>")
        body = Fake.objects.get(self.path[len(BUCKET) + 2:])
        if body is None:
            return self._send(404, b"<Error><Code>NoSuchKey</Code></Error>")
        self._send(200, body)

    def _send(self, status, body):
        self.send_response(status)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


class SigV4Vectors(unittest.TestCase):
    now = datetime.datetime(2013, 5, 24, tzinfo=datetime.timezone.utc)
    aws = dict(access_key="AKIAIOSFODNN7EXAMPLE",
               secret_key="wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY",
               region="us-east-1")

    def test_presigned_url_vector(self):
        url = m.presign("GET", "examplebucket.s3.amazonaws.com", "/test.txt",
                        expires=86400, now=self.now, **self.aws)
        self.assertTrue(url.endswith(
            "X-Amz-Signature=aeeed9bbccd4d02ee5c0109b86d86835f995330da4c265957d157751f604d404"),
            url)
        self.assertIn("X-Amz-Credential=AKIAIOSFODNN7EXAMPLE%2F20130524%2Fus-east-1"
                      "%2Fs3%2Faws4_request", url)

    def test_header_auth_vector(self):
        h = m.sign_headers("GET", "examplebucket.s3.amazonaws.com", "/test.txt",
                           headers={"Range": "bytes=0-9"}, now=self.now, **self.aws)
        self.assertEqual(
            h["authorization"],
            "AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/"
            "aws4_request, SignedHeaders=host;range;x-amz-content-sha256;x-amz-date, "
            "Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41")

    def test_list_vector(self):
        h = m.sign_headers("GET", "examplebucket.s3.amazonaws.com", "/",
                           query={"max-keys": "2", "prefix": "J"}, now=self.now,
                           **self.aws)
        self.assertTrue(h["authorization"].endswith(
            "34b48302e7b5fa45bde8084f4b7868a86f0a534bc59db6670ed5711ef69dc6f7"))


class Fetch(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = http.server.HTTPServer(("127.0.0.1", 0), Fake)
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()
        cls.base = f"http://127.0.0.1:{cls.server.server_port}"

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()

    def setUp(self):
        Fake.seen.clear()
        Fake.objects = {f"beta/{U}/{S1}.mp4": VIDEO,
                        f"beta/{U}/{S1}.json": json.dumps(SIDECAR).encode()}
        self.out = pathlib.Path(tempfile.mkdtemp())
        self.r2 = m.R2(self.base, BUCKET, AK, SK)
        self.env = dict(os.environ)

    def tearDown(self):
        os.environ.clear()
        os.environ.update(self.env)

    def test_list_sessions_filters(self):
        rows = m.list_sessions(self.base, "svc-key", since="2026-12-20",
                               exercise="squat", limit=5)
        self.assertEqual(rows, ROWS)
        path, headers = Fake.seen[-1]
        for part in ("status=eq.complete", "created_at=gte.2026-12-20",
                     "exercise_id=eq.squat", "limit=5"):
            self.assertIn(part, path)
        self.assertEqual(headers["apikey"], "svc-key")

    def test_fetch_session_and_skip_existing(self):
        entry, fresh = m.fetch_session(self.r2, ROWS[0], self.out)
        self.assertTrue(fresh)
        video = self.out / "squat" / f"{S1}.mp4"
        self.assertEqual(video.read_bytes(), VIDEO)
        self.assertEqual(entry["sha256"], hashlib.sha256(VIDEO).hexdigest())
        self.assertEqual(entry["bytes"], len(VIDEO))
        self.assertEqual(entry["app_reps"], 21)
        self.assertEqual(entry["user_reps"], 20)
        self.assertEqual(entry["set_reps"], [11, 10])
        self.assertEqual(entry["device_model"], "iPhone15,2")
        self.assertEqual(entry["fps_drop"], 0.05)
        self.assertEqual(entry["app_minus_user"], 1)
        se = entry["smoke_entry"]
        self.assertEqual(se["kind"], "beta_session")
        self.assertIs(se["human_reviewed"], False)
        self.assertEqual(se["expected_reps"], 20)
        self.assertEqual(se["view"], "side")
        # Second run: the video is kept (same size), only the sidecar again.
        Fake.seen.clear()
        entry2, fresh2 = m.fetch_session(self.r2, ROWS[0], self.out)
        self.assertFalse(fresh2)
        self.assertEqual(entry2["sha256"], entry["sha256"])
        self.assertEqual([p for p, _ in Fake.seen], [f"/{BUCKET}/beta/{U}/{S1}.json"])

    def test_missing_sidecar_falls_back_to_row(self):
        del Fake.objects[f"beta/{U}/{S1}.json"]
        with redirect_stderr(io.StringIO()):
            entry, _ = m.fetch_session(self.r2, ROWS[0], self.out)
        self.assertIsNone(entry["sidecar_file"])
        self.assertEqual(entry["user_reps"], 20)
        self.assertIsNone(entry["device_model"])

    def test_size_mismatch_and_unsafe_keys(self):
        row = dict(ROWS[0], bytes=len(VIDEO) + 1)
        with self.assertRaises(ValueError):
            m.fetch_session(self.r2, row, self.out)
        self.assertFalse((self.out / "squat" / f"{S1}.mp4").exists())
        for key in ["../etc/passwd", f"beta/{U}/../{S1}.mp4", f"beta/{U}/{S1}.mov",
                    f"other/{U}/{S1}.mp4"]:
            with self.assertRaises(ValueError, msg=key):
                self.r2.download(key, self.out / "x")
        with self.assertRaises(ValueError):
            m.fetch_session(self.r2, dict(ROWS[0], exercise_id="../x"), self.out)
        with self.assertRaises(ValueError):
            m.fetch_session(self.r2, dict(ROWS[0], id=S2), self.out)

    def test_wrong_secret_is_refused(self):
        bad = m.R2(self.base, BUCKET, AK, "wrong")
        with self.assertRaises(m.urllib.error.HTTPError) as cm:
            bad.download(f"beta/{U}/{S1}.mp4", self.out / "x.mp4")
        self.assertEqual(cm.exception.code, 403)

    def _env(self):
        os.environ.update({
            "SUPABASE_URL": "https://abcdefghijklmnopqrst.supabase.co",
            "SUPABASE_SERVICE_ROLE_KEY": "svc-key",
            "R2_ACCOUNT_ID": "0123456789abcdef0123456789abcdef",
            "R2_BUCKET": BUCKET, "R2_ACCESS_KEY_ID": AK, "R2_SECRET_ACCESS_KEY": SK,
        })

    def test_main_end_to_end_with_manifest(self):
        self._env()
        orig_endpoint, orig_list = m.r2_endpoint, m.list_sessions
        m.r2_endpoint = lambda account: self.base
        m.list_sessions = lambda base, key, *a: orig_list(self.base, key, *a)
        try:
            with redirect_stdout(io.StringIO()) as out:
                code = m.main(["--out", str(self.out), "--since", "2026-12-20"])
        finally:
            m.r2_endpoint, m.list_sessions = orig_endpoint, orig_list
        self.assertEqual(code, 0)
        manifest = json.loads((self.out / "manifest.json").read_text())
        self.assertEqual([s["session_id"] for s in manifest["sessions"]], [S1])
        self.assertIn("1 session(s), 0 failed", out.getvalue())
        self.assertNotIn(SK, out.getvalue())

    def test_main_refuses_bad_setup(self):
        for v in ("SUPABASE_URL", "R2_SECRET_ACCESS_KEY"):
            os.environ.pop(v, None)
        with redirect_stderr(io.StringIO()):
            self.assertEqual(m.main(["--out", str(self.out)]), 2)
            self._env()
            repo = HERE.parents[2]
            self.assertEqual(m.main(["--out", str(repo / "sessions")]), 2)
            self.assertEqual(m.main(["--out", str(self.out), "--since", "x"]), 2)
            self.assertEqual(m.main(["--out", str(self.out), "--exercise", "a/b"]), 2)
            os.environ["R2_ACCOUNT_ID"] = "evil.example.com"
            self.assertEqual(m.main(["--out", str(self.out)]), 2)

    def test_key_regex(self):
        self.assertTrue(m.SAFE_KEY.fullmatch(f"beta/{U}/{S1}.json"))
        self.assertFalse(m.SAFE_KEY.fullmatch(f"beta/{U}/{S1}.mp4\n"))
        self.assertTrue(re.fullmatch(r"[0-9a-f]{64}", m.EMPTY_SHA256))


if __name__ == "__main__":
    unittest.main()
