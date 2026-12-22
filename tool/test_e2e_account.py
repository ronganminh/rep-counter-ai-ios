"""Tests for tool/e2e_account.py (no network)."""
import os
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import e2e_account as e  # noqa: E402


class E2eAccountTest(unittest.TestCase):
    def test_email_per_run(self):
        self.assertEqual(e.email_for("12345-2"),
                         "e2e-12345-2@repcoach-ai.duckdns.org")
        for bad in ("", "a b", "x@y", "a" * 41):
            with self.assertRaises(e.SeedError):
                e.email_for(bad)

    def test_staging_only(self):
        env = {"SUPABASE_URL": "https://prodref.supabase.co",
               "SUPABASE_SERVICE_ROLE_KEY": "s", "SUPABASE_ANON_KEY": "a"}
        with mock.patch.dict(os.environ, env, clear=True):
            with self.assertRaises(e.SeedError):
                e._client()
        env["SUPABASE_URL"] = "https://rvysencgtomkzwgdjaqh.supabase.co"
        with mock.patch.dict(os.environ, env, clear=True):
            self.assertIsNotNone(e._client())

    def test_password_masked_before_written(self):
        out = []
        with mock.patch.object(e, "seed_tester",
                               return_value=("Pw-secret-123456789A", "created", 20)), \
             mock.patch.object(e, "_client"), \
             mock.patch.dict(os.environ, {"GITHUB_ENV": os.devnull}), \
             mock.patch("builtins.print", side_effect=lambda *a, **k: out.append(a[0])):
            self.assertEqual(e.create("7"), 0)
        self.assertEqual(out[0], "::add-mask::Pw-secret-123456789A")
        self.assertTrue(all("Pw-secret" not in line for line in out[1:]))


if __name__ == "__main__":
    unittest.main()
