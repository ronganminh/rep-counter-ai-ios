"""/admin (L-D73): static files served by the backend, config.json from .env
with public values only, strict nginx headers, and a page that loads no
third-party code and never writes server data as HTML."""
import base64
import http.client
import json
import os
import re
import sys
import threading
import unittest
from pathlib import Path
from unittest import mock

BACKEND = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND))

import server  # noqa: E402

ADMIN = BACKEND / "static" / "admin"
NGINX = (BACKEND / "deploy" / "repcoach-ai.nginx").read_text()
URL = "https://abcdefghijklmnopqrst.supabase.co"


def fake_jwt(payload: dict) -> str:
    enc = lambda o: base64.urlsafe_b64encode(json.dumps(o).encode()).decode().rstrip("=")
    return f"{enc({'alg': 'HS256'})}.{enc(payload)}.sig"


class AdminRouteTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.httpd = server.ThreadingHTTPServer(("127.0.0.1", 0), server.Handler)
        cls.port = cls.httpd.server_address[1]
        cls.thread = threading.Thread(target=cls.httpd.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls):
        cls.httpd.shutdown()
        cls.httpd.server_close()
        cls.thread.join(timeout=2)

    def get(self, path):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=3)
        conn.request("GET", path)
        r = conn.getresponse()
        body = r.read()
        headers = dict(r.getheaders())
        conn.close()
        return r.status, headers, body

    def test_files_are_served_with_their_types(self):
        for path, ctype, marker in (
            ("/admin/", "text/html; charset=utf-8", b"RepCoach admin"),
            ("/admin/index.html", "text/html; charset=utf-8", b"noindex"),
            ("/admin/admin.js", "text/javascript; charset=utf-8", b"admin-api"),
            ("/admin/admin.css", "text/css; charset=utf-8", b"--bg"),
        ):
            status, headers, body = self.get(path)
            self.assertEqual(status, 200, path)
            self.assertEqual(headers.get("content-type"), ctype, path)
            self.assertEqual(headers.get("cache-control"), "no-store")
            self.assertIn(marker, body, path)
        status, headers, _ = self.get("/admin")
        self.assertEqual((status, headers.get("location")), (301, "/admin/"))
        # Nothing else under /admin/ (no directory listing, no traversal).
        for path in ("/admin/../server.py", "/admin/.env", "/admin/x.js"):
            self.assertEqual(self.get(path)[0], 404, path)

    def test_config_only_with_public_values(self):
        with mock.patch.dict(os.environ, {}, clear=False):
            os.environ.pop("ADMIN_SUPABASE_URL", None)
            os.environ.pop("ADMIN_SUPABASE_PUBLISHABLE_KEY", None)
            self.assertEqual(self.get("/admin/config.json")[0], 404)
        good = {"ADMIN_SUPABASE_URL": URL + "/",
                "ADMIN_SUPABASE_PUBLISHABLE_KEY": "sb_publishable_abc"}
        with mock.patch.dict(os.environ, good):
            status, _, body = self.get("/admin/config.json")
            self.assertEqual(status, 200)
            self.assertEqual(json.loads(body), {
                "supabase_url": URL, "publishable_key": "sb_publishable_abc"})
        # A secret key never reaches the browser, whatever .env says.
        for key in ("sb_secret_abc", fake_jwt({"role": "service_role"})):
            with mock.patch.dict(os.environ, {**good, "ADMIN_SUPABASE_PUBLISHABLE_KEY": key}):
                self.assertEqual(self.get("/admin/config.json")[0], 404, key)
        with mock.patch.dict(os.environ, {**good, "ADMIN_SUPABASE_URL": "https://evil.example.com"}):
            self.assertEqual(self.get("/admin/config.json")[0], 404)
        # The legacy anon JWT is a public key too.
        with mock.patch.dict(os.environ, {**good, "ADMIN_SUPABASE_PUBLISHABLE_KEY": fake_jwt({"role": "anon"})}):
            self.assertEqual(self.get("/admin/config.json")[0], 200)


class AdminPageSecurityTests(unittest.TestCase):
    def test_nginx_headers(self):
        block = NGINX.split("location ^~ /admin/ {", 1)[1].split("\n    }", 1)[0]
        self.assertIn("limit_req zone=repcoach_api", block)
        self.assertIn("limit_except GET { deny all; }", block)
        self.assertIn('X-Robots-Tag "noindex, nofollow"', block)
        self.assertIn('Referrer-Policy "no-referrer"', block)
        csp = re.search(r'Content-Security-Policy "([^"]+)"', block).group(1)
        for part in ("default-src 'none'", "script-src 'self'", "style-src 'self'",
                     "connect-src 'self' https://*.supabase.co",
                     "frame-ancestors 'none'", "base-uri 'none'", "form-action 'self'"):
            self.assertIn(part, csp)
        self.assertNotIn("unsafe", csp)
        # Headers set in the location replace the server-level ones.
        self.assertIn("Strict-Transport-Security", block)
        self.assertIn('Cache-Control "no-store"', block)

    def test_page_loads_only_its_own_code(self):
        html = (ADMIN / "index.html").read_text()
        self.assertIn('<meta name="robots" content="noindex,nofollow">', html)
        self.assertEqual(re.findall(r'<script[^>]*src="([^"]+)"', html), ["/admin/admin.js"])
        self.assertNotRegex(html, r"<script(?![^>]*src=)")  # no inline scripts
        self.assertNotRegex(html, r'\sstyle="|<style')     # no inline styles
        self.assertNotRegex(html, r"\son[a-z]+=")           # no inline handlers
        self.assertNotIn("http://", html)

    def test_script_never_writes_html_or_secrets(self):
        js = (ADMIN / "admin.js").read_text()
        for bad in ("innerHTML", "outerHTML", "insertAdjacentHTML", "document.write",
                    "eval(", "new Function", "localStorage", "service_role"):
            self.assertNotIn(bad, js, bad)
        # Generated passwords are never stored.
        self.assertNotRegex(js, r"sessionStorage\.setItem\([^)]*(pw|password)")


if __name__ == "__main__":
    unittest.main()
