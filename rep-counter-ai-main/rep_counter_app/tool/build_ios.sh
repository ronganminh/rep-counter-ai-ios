#!/bin/bash
# hooks_runner currently filters DEVELOPER_DIR from native-asset subprocesses.
# Keep Xcode selection local to this build, even when xcode-select points to CLT.
set -euo pipefail
cd "$(dirname "$0")/.."
# ST-02: a build from a production defines file runs the release gate first
# and stops before `flutter build` if it fails (staging URL, billing/push on,
# flags outside DN-1, placeholders left).
for repcoach_arg in "$@"; do
  case "$repcoach_arg" in
    --dart-define-from-file=*production*)
      python3 tool/check_app_store_readiness.py \
        "--production-defines=${repcoach_arg#--dart-define-from-file=}" || {
        echo "Production defines failed the release gate; not building." >&2
        exit 1
      }
      ;;
  esac
done
repcoach_developer_dir="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
if [[ ! -d "$repcoach_developer_dir/Platforms/iPhoneOS.platform" ]]; then
  echo "Set DEVELOPER_DIR to a full Xcode installation." >&2
  exit 1
fi
repcoach_flutter="${FLUTTER_BIN:-flutter}"
repcoach_tools="$(mktemp -d "${TMPDIR:-/tmp}/repcoach-xcode.XXXXXX")"
trap 'rm -rf "$repcoach_tools"' EXIT
{
  printf '#!/bin/bash\nexport DEVELOPER_DIR=%q\n' "$repcoach_developer_dir"
  printf 'exec /usr/bin/xcrun "$@"\n'
} > "$repcoach_tools/xcrun"
chmod +x "$repcoach_tools/xcrun"
export DEVELOPER_DIR="$repcoach_developer_dir"
export PATH="$repcoach_tools:$PATH"
repcoach_build_target="ios"
if [[ "${1:-}" == "--ipa" ]]; then
  repcoach_build_target="ipa"
  shift
fi
"$repcoach_flutter" build "$repcoach_build_target" "$@"
