#!/usr/bin/env bash
# flutter run (debug, hot reload) on the single attached device.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../lib/toolchain.sh"
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/env.sh" || exit 1
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/device.sh"

require_one_device || exit 1
cd "$REPO_ROOT/app"
flutter_cmd run -d "$DEVICE_SERIAL" "$@"
