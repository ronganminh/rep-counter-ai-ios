#!/usr/bin/env bash
# E2E journeys on a booted emulator / simulator (L-D74, docs/qa/E2E.md).
#   tool/ci_e2e.sh <device-id> [extra flutter drive args...]
# Staging account (scenarios D + F) when E2E_EMAIL / E2E_PASSWORD and
# E2E_SUPABASE_ANON_KEY are set; otherwise those are skipped. Screenshots go
# to $E2E_SHOTS. Values are passed as defines and never echoed.
set -euo pipefail
device="$1"; shift
export E2E_SHOTS="${E2E_SHOTS:-$PWD/build/e2e-shots}"
mkdir -p "$E2E_SHOTS"

defines=(--dart-define-from-file=test/qa_journeys/staging_flags.json)
if [[ -n "${E2E_EMAIL:-}" && -n "${E2E_PASSWORD:-}" && -n "${E2E_SUPABASE_ANON_KEY:-}" ]]; then
  defines+=(
    --dart-define=SUPABASE_URL=https://rvysencgtomkzwgdjaqh.supabase.co
    --dart-define=SUPABASE_ANON_KEY="$E2E_SUPABASE_ANON_KEY"
    --dart-define=E2E_EMAIL="$E2E_EMAIL"
    --dart-define=E2E_PASSWORD="$E2E_PASSWORD"
  )
  echo "E2E: staging account scenarios on"
else
  echo "E2E: no staging account; scenarios D + F are skipped"
fi

flutter drive \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/e2e/e2e_test.dart \
  -d "$device" \
  "${defines[@]}" \
  "$@" 2>&1 | tee "${E2E_LOG:-$E2E_SHOTS/../e2e-log.txt}"
