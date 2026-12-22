#!/usr/bin/env python3
"""One staging account per E2E run (L-D74, docs/qa/E2E.md).

    create <run-id>  creates e2e-<run-id>@repcoach-ai.duckdns.org with a new
                     random password and full AI credits (same as a seeded
                     tester: no history); writes E2E_EMAIL / E2E_PASSWORD to
                     $GITHUB_ENV when set, and masks the password first.
    delete <run-id>  deletes the account through delete-account if it still
                     exists (the journey deletes it in the app; this is the
                     `if: always()` clean-up).

Environment: SUPABASE_URL (https://<staging ref>.supabase.co),
SUPABASE_SERVICE_ROLE_KEY, SUPABASE_ANON_KEY (publishable key). The
password is never printed; refuses any project but staging.
"""
from __future__ import annotations

import os
import re
import sys
import urllib.parse
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from seed_demo_accounts import (  # noqa: E402
    SeedError, Supabase, new_password, seed_tester)

STAGING_REF = "rvysencgtomkzwgdjaqh"
DOMAIN = "repcoach-ai.duckdns.org"


def email_for(run_id: str) -> str:
    if not re.fullmatch(r"[A-Za-z0-9-]{1,40}", run_id):
        raise SeedError("run id: 1-40 letters, digits or '-'")
    return f"e2e-{run_id.lower()}@{DOMAIN}"


def _client() -> Supabase:
    url = os.environ.get("SUPABASE_URL", "").strip()
    host = urllib.parse.urlparse(url).hostname or ""
    if host != f"{STAGING_REF}.supabase.co":
        raise SeedError("SUPABASE_URL must be the staging project")
    service = os.environ.get("SUPABASE_SERVICE_ROLE_KEY", "").strip()
    anon = os.environ.get("SUPABASE_ANON_KEY", "").strip()
    if not service or not anon:
        raise SeedError("SUPABASE_SERVICE_ROLE_KEY and SUPABASE_ANON_KEY "
                        "are required")
    return Supabase(url, service, anon)


def create(run_id: str) -> int:
    email = email_for(run_id)
    password, state, credits = seed_tester(_client(), email, "E2E",
                                           fresh=True)
    gh_env = os.environ.get("GITHUB_ENV")
    if gh_env:
        print(f"::add-mask::{password}")
        with open(gh_env, "a", encoding="utf-8") as f:
            f.write(f"E2E_EMAIL={email}\nE2E_PASSWORD={password}\n")
    print(f"{email}: {state}, {credits} AI credits")
    return 0


def delete(run_id: str) -> int:
    email = email_for(run_id)
    sb = _client()
    user = sb.find_user(email)
    if not user:
        print(f"{email}: already deleted")
        return 0
    password = new_password()
    sb.reset_user(user["id"], password)
    sb.delete_account(sb.sign_in(email, password))
    if sb.find_user(email):
        raise SeedError(f"{email} still exists after delete-account")
    print(f"{email}: deleted")
    return 0


def main(argv: list[str]) -> int:
    if len(argv) != 2 or argv[0] not in ("create", "delete"):
        print(__doc__, file=sys.stderr)
        return 2
    try:
        return (create if argv[0] == "create" else delete)(argv[1])
    except SeedError as e:
        print(f"error: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
