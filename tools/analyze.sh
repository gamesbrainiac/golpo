#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # sourced via SCRIPT_DIR, resolved at runtime
source "$SCRIPT_DIR/lib/toolchain.sh"
# shellcheck disable=SC1091 # sourced via SCRIPT_DIR, resolved at runtime
source "$SCRIPT_DIR/lib/plugin-sdk.sh"
cd "$REPO_ROOT"

dart_cmd analyze --fatal-infos

plugin_sdk_ensure_deps
npm --prefix "$PLUGIN_SDK_DIR" run lint
npm --prefix "$PLUGIN_SDK_DIR" run typecheck
