#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # sourced via SCRIPT_DIR, resolved at runtime
source "$SCRIPT_DIR/lib/toolchain.sh"
cd "$REPO_ROOT"
ensure_dart_packages

case "${1:-}" in
  "")
    dart_cmd format --output=none --set-exit-if-changed .
    ;;
  --fix)
    dart_cmd format .
    ;;
  *)
    echo "usage: tools/format.sh [--fix]" >&2
    exit 2
    ;;
esac
