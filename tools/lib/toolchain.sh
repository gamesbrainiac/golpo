#!/usr/bin/env bash
# Shared toolchain resolution. Sourced by the other tools/ scripts, which set
# `set -euo pipefail` themselves. Uses FVM (pinned by .fvmrc) when available,
# otherwise the bare flutter/dart found on PATH (e.g. in the CI container).

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

_toolchain_uses_fvm() {
  command -v fvm >/dev/null 2>&1 && [[ -f "$REPO_ROOT/.fvmrc" ]]
}

# Prints which Flutter toolchain will be used.
toolchain_label() {
  if _toolchain_uses_fvm; then
    echo "fvm flutter (pinned in .fvmrc)"
  elif command -v flutter >/dev/null 2>&1; then
    echo "flutter from PATH"
  else
    echo "no Flutter toolchain found"
  fi
}

_toolchain_run() {
  local tool="$1"
  shift
  if _toolchain_uses_fvm; then
    fvm "$tool" "$@"
  elif command -v "$tool" >/dev/null 2>&1; then
    "$tool" "$@"
  else
    echo "error: neither fvm nor $tool found on PATH; run 'make setup' or install FVM" >&2
    exit 127
  fi
}

flutter_cmd() {
  _toolchain_run flutter "$@"
}

dart_cmd() {
  _toolchain_run dart "$@"
}
