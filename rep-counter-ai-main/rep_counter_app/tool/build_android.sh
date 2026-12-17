#!/bin/bash
# Play build wrapper: runs the production release gate (ST-02) on any defines
# file whose name contains "prod", then `flutter build appbundle --flavor store`.
# Example:
#   tool/build_android.sh --release --build-number=<N> \
#     --dart-define-from-file=dart_defines.production.json
set -euo pipefail
cd "$(dirname "$0")/.."
source tool/production_defines_gate.sh
repcoach_production_gate "$@"
"${FLUTTER_BIN:-flutter}" build appbundle --flavor store "$@"
