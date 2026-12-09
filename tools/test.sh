#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # sourced via SCRIPT_DIR, resolved at runtime
source "$SCRIPT_DIR/lib/toolchain.sh"
cd "$REPO_ROOT"

status=0

if dart_cmd test packages/golpo_core; then
  echo "golpo_core (dart test): PASS"
else
  echo "golpo_core (dart test): FAIL"
  status=1
fi

if (cd "$REPO_ROOT/app" && flutter_cmd test); then
  echo "app (flutter test): PASS"
else
  echo "app (flutter test): FAIL"
  status=1
fi

exit "$status"
