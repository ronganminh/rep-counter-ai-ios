"""Tests for fetch_guide_clips.py: synthetic videos, a fake download server
on 127.0.0.1, temporary output folders. No network, no MediaPipe.

    python3 tool/test_fetch_guide_clips.py

Skipped when ffmpeg is missing.
"""

import contextlib
import io
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import fetch_guide_clips as fgc  # noqa: E402

HAVE_FFMPEG = bool(shutil.which("ffmpeg") and shutil.which("ffprobe"))


def make_video(path, w, h, seconds=6, fps=25):
    subprocess.run(
        ["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i",
         f"testsrc2=size={w}x{h}:rate={fps}:duration={seconds}",
         "-f", "lavfi", "-i", f"sine=duration={seconds}",
         "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac",
         "-shortest", str(path)], check=True)


@unittest.skipUnless(HAVE_FFMPEG, "ffmpeg not installed")
class FetchGuideClipsTest(unittest.TestCase):
    def setUp(self):
        self.tmp = pathlib.Path(tempfile.mkdtemp())
        self.src = self.tmp / "src"
        self.src.mkdir()
        app = self.tmp / "app"
        (app / "assets").mkdir(parents=True)
        self.manifest = self.tmp / "manifest.json"
        self.patches = [
            mock.patch.object(fgc, "MANIFEST", self.manifest),
            mock.patch.object(fgc, "ASSETS", app / "assets"),
            mock.patch.object(fgc, "GENERATED", app / "files.g.dart"),
            mock.patch.object(fgc, "LICENSES", self.tmp / "GUIDE_CLIPS.md"),
        ]
        for p in self.patches:
            p.start()

    def tearDown(self):
        for p in self.patches:
            p.stop()
        shutil.rmtree(self.tmp)

    def write_manifest(self, clips):
        self.manifest.write_text(json.dumps({"clips": clips}))

    def run_tool(self, *args):
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            code = fgc.main(["--source-dir", str(self.src), *args])
        return code, err.getvalue()

    def test_offline_missing_source_stops_with_a_hint(self):
        self.write_manifest([{"app_id": "squat", "pexels_id": 111,
                              "slug": "squat", "in": 0, "out": 2}])
        with self.assertRaises(SystemExit) as e:
            self.run_tool("--offline")
        self.assertIn("111.mp4", str(e.exception))

    def test_cut_encode_and_record(self):
        make_video(self.src / "111.mp4", 1920, 1080)
        make_video(self.src / "222.mp4", 1080, 1920)
        self.write_manifest([
            {"app_id": "squat", "pexels_id": 111, "slug": "squat",
             "in": 1.0, "out": 3.0},
            {"app_id": "curl", "pexels_id": 222, "slug": "curl",
             "in": 0.5, "out": 5.5},
        ])
        code, _ = self.run_tool("--offline",
                                "--preview-dir", str(self.tmp / "pv"))
        self.assertEqual(code, 0)
        m = json.loads(self.manifest.read_text())["clips"]
        for e in m:
            mp4 = fgc.ASSETS / f"{e['slug']}.mp4"
            info = fgc.probe(mp4)
            self.assertEqual((info["width"], info["height"]), (1280, 720))
            self.assertTrue(4.0 <= e["seconds"] <= 8.0, e)
            streams = subprocess.run(
                ["ffprobe", "-v", "error", "-show_entries",
                 "stream=codec_type,codec_name", "-of", "csv=p=0", str(mp4)],
                capture_output=True, text=True).stdout.split()
            self.assertEqual(streams, ["h264,video"])  # no audio
            data = mp4.read_bytes()
            self.assertLess(data.find(b"moov"), data.find(b"mdat"))  # faststart
            self.assertEqual(e["files"]["video_sha256"], fgc.sha256(mp4))
            self.assertTrue((fgc.ASSETS / f"{e['slug']}.jpg").exists())
            self.assertTrue((self.tmp / "pv" / f"{e['app_id']}.gif").exists())
        # 2 s rep -> slowed to >= 4 s; 5 s rep stays real time.
        self.assertEqual(m[0]["speed"], 2.2)
        self.assertEqual(m[1]["speed"], 1.0)
        dart = fgc.GENERATED.read_text()
        lic = fgc.LICENSES.read_text()
        for e in m:
            self.assertIn(e["files"]["video_sha256"], dart)
            self.assertIn(f"pexels.com/video/{e['pexels_id']}", lic)
        # Same input, same bytes.
        before = (fgc.ASSETS / "squat.mp4").read_bytes()
        self.run_tool("--offline", "--only", "squat")
        self.assertEqual((fgc.ASSETS / "squat.mp4").read_bytes(), before)

    def test_rep_too_short_or_too_long_is_refused(self):
        make_video(self.src / "111.mp4", 1280, 720, seconds=12)
        for a, b in ((0, 1), (0, 9)):
            self.write_manifest([{"app_id": "squat", "pexels_id": 111,
                                  "slug": "squat", "in": a, "out": b}])
            with self.assertRaises(SystemExit):
                self.run_tool("--offline")

    def test_no_cut_without_auto(self):
        make_video(self.src / "111.mp4", 1280, 720)
        self.write_manifest([{"app_id": "squat", "pexels_id": 111,
                              "slug": "squat", "in": None, "out": None}])
        with self.assertRaises(SystemExit) as e:
            self.run_tool("--offline")
        self.assertIn("--auto", str(e.exception))

    def test_download_tries_the_next_size_after_404(self):
        make_video(self.tmp / "file.mp4", 1080, 1920, seconds=1)
        payload = (self.tmp / "file.mp4").read_bytes()
        seen = []

        class H(BaseHTTPRequestHandler):
            def do_GET(self):
                seen.append((self.path, self.headers.get("User-Agent")))
                if "w=1080&h=1920" not in self.path:
                    self.send_response(404)
                    self.end_headers()
                    return
                self.send_response(200)
                self.send_header("Content-Length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)

            def log_message(self, *_):
                pass

        srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        try:
            url = f"http://127.0.0.1:{srv.server_port}/download/video/{{id}}/{{query}}"
            with mock.patch.object(fgc, "DOWNLOAD", url), \
                    contextlib.redirect_stderr(io.StringIO()):
                fgc.download(333, self.src / "333.mp4")
        finally:
            srv.shutdown()
            srv.server_close()
        self.assertEqual((self.src / "333.mp4").read_bytes(), payload)
        self.assertEqual([p for p, _ in seen],
                         ["/download/video/333/?w=1920&h=1080",
                          "/download/video/333/?w=1080&h=1920"])
        self.assertTrue(all("Mozilla" in ua for _, ua in seen))
        self.assertFalse((self.src / "333.mp4.part").exists())


if __name__ == "__main__":
    unittest.main()
