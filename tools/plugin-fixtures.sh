#!/usr/bin/env bash
# Regenerates packages/golpo_plugin_host/test/fixtures/packages/ (TEST ONLY keys,
# good packages and the hostile package corpus). See tools/plugin-fixtures/README.md.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # sourced via SCRIPT_DIR, resolved at runtime
source "$SCRIPT_DIR/lib/toolchain.sh"
cd "$REPO_ROOT"

dart_cmd run tools/plugin-fixtures/bin/generate.dart \
  --out packages/golpo_plugin_host/test/fixtures/packages
