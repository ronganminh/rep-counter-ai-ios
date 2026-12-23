#!/bin/bash
# ST-02: shared by tool/build_ios.sh and tool/build_android.sh.
# A defines file whose name contains "prod" (production.json, prod.json, ...)
# goes through the release gate before `flutter build`. A failure stops the
# build (staging URL, billing/push on, flags outside DN-1, placeholders left).
repcoach_production_gate() {
  local file="" arg prev="" prod="" testonly=""
  for arg in "$@"; do
    case "$arg" in
      --dart-define-from-file=*) file="${arg#--dart-define-from-file=}" ;;
      *) [[ "$prev" == "--dart-define-from-file" ]] && file="$arg" ;;
    esac
    # Test-only defines on the command line (QA P2, #157).
    case "$arg" in
      --dart-define=REPCOACH_CI_*|--dart-define=E2E_*) testonly="${arg#--dart-define=}" ;;
      REPCOACH_CI_*|E2E_*) [[ "$prev" == "--dart-define" ]] && testonly="$arg" ;;
    esac
    prev="$arg"
    if [[ -n "$file" ]]; then
      case "$(basename "$file")" in
        *prod*)
          prod=1
          python3 tool/check_app_store_readiness.py \
            "--production-defines=$file" || {
            echo "Production defines failed the release gate; not building." >&2
            echo "(Every defines file whose name contains 'prod' is checked.)" >&2
            exit 1
          }
          ;;
      esac
      file=""
    fi
  done
  if [[ -n "$prod" && -n "$testonly" ]]; then
    echo "Production build with a test-only define (${testonly%%=*}); not building." >&2
    exit 1
  fi
}
