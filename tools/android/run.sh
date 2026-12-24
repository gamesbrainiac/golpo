#!/usr/bin/env bash
# `make run-android-<flavour>` (usage: run.sh <flavour> [flutter run args...]): flutter run (debug, hot
# reload) of one build flavour on the single attached device, with `--flavor` and the agreeing defines
# of tools/lib/flavour.sh. No flavour, or an unknown one, fails at once with the list of valid flavours.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../lib/toolchain.sh"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/versions.env"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/lib/flavour.sh"
FLAVOUR="${1:-}"
flavour_require "$FLAVOUR" run-android
flavour_defines "$FLAVOUR"
shift
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/env.sh" || exit 1
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/device.sh"

require_one_device || exit 1
cd "$REPO_ROOT/app"
flutter_cmd run -d "$DEVICE_SERIAL" --flavor "$FLAVOUR" "${FLAVOUR_DEFINES[@]}" "$@"
