#!/usr/bin/env bash
# Checks that every local patch in tools/quickjs/patches/ is applied to the
# vendored quickjs-ng sources: on a copy, they must come off one after the
# other, the last one first (a later patch may change lines of an earlier
# one). Changes nothing and needs no network. Used by the native tests and by
# packages/plugin_sdk/scripts/build-engine.sh.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
VENDORED="packages/golpo_plugin_host/native/quickjs"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/$VENDORED"
cp "$ROOT/$VENDORED"/quickjs* "$WORK/$VENDORED/"

patches=("$ROOT"/tools/quickjs/patches/*.patch)
for ((i = ${#patches[@]} - 1; i >= 0; i--)); do
  # GIT_DIR and GIT_WORK_TREE are unset: inside the copy, git apply is a
  # plain patch tool.
  if ! (cd "$WORK" && env -u GIT_DIR -u GIT_WORK_TREE GIT_CEILING_DIRECTORIES="$WORK" \
        git apply --reverse "${patches[$i]}"); then
    echo "error: $(basename "${patches[$i]}") is not applied to $VENDORED" >&2
    exit 1
  fi
done
echo "${#patches[@]} patches applied"
