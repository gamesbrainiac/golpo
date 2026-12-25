#!/bin/sh
# Proves a release bundle never holds the development-only reference plugin org.golpo.mockstore
# (REF-515): `make bundle-plugins RELEASE=1` writes no file and no index entry for it, asking for it
# is refused before anything is built, and development bundling of the first-party plugins is the same
# with and without RELEASE=1. Everything is written to a scratch folder (GOLPO_BUNDLE_OUT_DIR); the
# committed app/assets/plugins is never touched.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failures=0
ids="org.golpo.librivox org.golpo.openlibrary"
id=org.golpo.mockstore

mkdir "$tmp/rel" "$tmp/dev"
if GOLPO_BUNDLE_OUT_DIR="$tmp/rel" make -s -C "$repo" bundle-plugins RELEASE=1 PLUGINS="$ids" >"$tmp/rel.out" 2>&1; then
  echo "PASS make bundle-plugins RELEASE=1 bundles the first-party plugins"
else
  echo "FAIL make bundle-plugins RELEASE=1 failed"; cat "$tmp/rel.out"; failures=$((failures + 1))
fi
if grep -rq "$id" "$tmp/rel.out" "$tmp/rel/index.json" || ls "$tmp/rel" | grep -q "$id"; then
  echo "FAIL the release bundle output or index mentions $id"; failures=$((failures + 1))
else
  echo "PASS the release bundle output, files and index contain no $id"
fi

GOLPO_BUNDLE_OUT_DIR="$tmp/dev" make -s -C "$repo" bundle-plugins PLUGINS="$ids" >/dev/null 2>&1
if [ "$(cd "$tmp/rel" && cat ./*)" = "$(cd "$tmp/dev" && cat ./*)" ] && [ "$(ls "$tmp/rel")" = "$(ls "$tmp/dev")" ]; then
  echo "PASS development bundling gives the same files as a release bundle of the same plugins"
else
  echo "FAIL development and release bundles differ"; failures=$((failures + 1))
fi

if GOLPO_BUNDLE_OUT_DIR="$tmp/x" "$repo/tools/bundle-plugins.sh" --release "$id" >"$tmp/ask.out" 2>&1; then
  echo "FAIL a release bundle of $id was accepted"; failures=$((failures + 1))
elif grep -q 'development-only plugin is refused' "$tmp/ask.out" && [ ! -e "$tmp/x" ] && ! grep -q 'golpo-plugin\|built plugin.js' "$tmp/ask.out"; then
  echo "PASS asking for $id in a release bundle is refused before anything is built or written"
else
  echo "FAIL $id was refused for another reason"; cat "$tmp/ask.out"; failures=$((failures + 1))
fi

# The development flow never bundles it either: it is reachable only by link install from the mock store.
if "$repo/tools/bundle-plugins.sh" --check "$id" >"$tmp/dev-ask.out" 2>&1; then
  echo "FAIL development bundling accepted $id"; failures=$((failures + 1))
else
  echo "PASS development bundling does not list $id"
fi

[ "$failures" -eq 0 ]
