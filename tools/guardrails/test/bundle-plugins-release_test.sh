#!/bin/sh
# Proves a release bundle never holds the development-only reference plugin org.golpo.mockstore
# (REF-515): `make bundle-plugins RELEASE=1` writes no file and no index entry for it, asking for it
# is refused before anything is built, and development bundling of the first-party plugins is the same
# with and without RELEASE=1.
# The same for org.golpo.gutenberg by the fixed rule (OSP-604), although development bundles hold it: also with a real,
# signed-off contact and a production key. (With the owner's key: tools/release/test/sign-first-party.test.mjs.) Everything is written to a scratch folder (GOLPO_BUNDLE_OUT_DIR); the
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

# --- the fixed rule: org.golpo.gutenberg ---
gb=org.golpo.gutenberg
script="$repo/tools/bundle-plugins.sh"
printf "export const CONTACT = 'https://github.com/gamesbrainiac/golpo';\n" > "$tmp/contact.ts"
export GOLPO_GUTENBERG_CONTACT_FILE="$tmp/contact.ts"
listed() { node -e 'process.stdout.write(JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).plugins.map((p) => p.id).join(" "))' "$1/index.json"; }

if GOLPO_BUNDLE_OUT_DIR="$tmp/gb" GOLPO_BUNDLE_KEY_IS_PRODUCTION=1 "$script" >"$tmp/gb.out" 2>&1 \
  && [ -f "$tmp/gb/$gb.golpo" ] \
  && [ "$(node -e 'process.stdout.write(JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).plugins.filter((p) => p.placeholder).map((p) => p.id).join(" "))' "$tmp/gb/index.json")" = "$gb" ]; then
  echo "PASS a development bundle holds $gb, and marks only it whatever its contact and the key"
else
  echo "FAIL the development bundle of $gb"; cat "$tmp/gb.out"; failures=$((failures + 1))
fi

# over that development bundle: its package goes
if GOLPO_BUNDLE_OUT_DIR="$tmp/gb" GOLPO_BUNDLE_KEY_IS_PRODUCTION=1 "$script" --release >"$tmp/gb.out" 2>&1 \
  && [ "$(listed "$tmp/gb")" = "$ids org.golpo.audnexus" ] && [ "$(ls "$tmp/gb" | tr '\n' ' ')" = "index.json org.golpo.audnexus.golpo org.golpo.librivox.golpo org.golpo.openlibrary.golpo " ]; then
  echo "PASS a release bundle neither holds nor lists $gb, with a real contact, a production key and a development bundle before it"
else
  echo "FAIL the release bundle"; ls "$tmp/gb"; cat "$tmp/gb.out"; failures=$((failures + 1))
fi
: > "$tmp/gb/$gb.golpo"
if GOLPO_BUNDLE_OUT_DIR="$tmp/gb" "$script" --release --check >"$tmp/gb.out" 2>&1; then
  echo "FAIL the check of a release bundle accepted a package of $gb"; failures=$((failures + 1))
elif grep -q "$gb.golpo does not belong in a release bundle" "$tmp/gb.out"; then
  echo "PASS the check of a release bundle refuses a package of $gb"
else
  echo "FAIL the check failed for another reason"; cat "$tmp/gb.out"; failures=$((failures + 1))
fi
for args in "--release $gb" "--release org.golpo.librivox $gb"; do
  if GOLPO_BUNDLE_OUT_DIR="$tmp/x" "$script" $args >"$tmp/ask.out" 2>&1; then
    echo "FAIL $args was accepted"; failures=$((failures + 1))
  elif grep -q 'development-only plugin is refused' "$tmp/ask.out" && [ ! -e "$tmp/x" ] && ! grep -q 'golpo-plugin\|built plugin.js' "$tmp/ask.out"; then
    echo "PASS $args is refused before anything is built or written"
  else
    echo "FAIL $args was refused for another reason"; cat "$tmp/ask.out"; failures=$((failures + 1))
  fi
done
unset GOLPO_GUTENBERG_CONTACT_FILE

# The development flow never bundles org.golpo.mockstore either: it is reachable only by link install from the mock store.
if "$repo/tools/bundle-plugins.sh" --check "$id" >"$tmp/dev-ask.out" 2>&1; then
  echo "FAIL development bundling accepted $id"; failures=$((failures + 1))
else
  echo "PASS development bundling does not list $id"
fi

[ "$failures" -eq 0 ]
