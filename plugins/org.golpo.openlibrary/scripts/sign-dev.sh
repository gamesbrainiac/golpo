#!/bin/sh
# Builds, signs and packs the Open Library plugin with the DEVELOPMENT key, then verifies the package.
#
# Usage: sh scripts/sign-dev.sh   (after `npm install` in the plugin directory)
#
# - The key is a development key, never the first-party key. It is generated on first use into
#   .dev-keys/dev-signing.key (git-ignored, with its .pub beside it) and never printed.
# - The build runs in a scratch copy of manifest.json, icon.svg and src/, so the committed
#   manifest keeps its empty bundle hash and the repository is not changed.
# - Output: dist/org.golpo.openlibrary-dev.golpo (git-ignored).
set -eu

plugin_dir=$(cd "$(dirname "$0")/.." && pwd)
golpo_plugin="$plugin_dir/node_modules/.bin/golpo-plugin"
keys_dir="$plugin_dir/.dev-keys"
key="$keys_dir/dev-signing.key"
out="$plugin_dir/dist/org.golpo.openlibrary-dev.golpo"

if [ ! -x "$golpo_plugin" ]; then
  echo "sign-dev: $golpo_plugin is missing; run 'npm install' in $plugin_dir first" >&2
  exit 1
fi

if [ ! -f "$key" ]; then
  mkdir -p "$keys_dir"
  "$golpo_plugin" keygen --out "$key" >/dev/null
  echo "sign-dev: created the development key $key (not the first-party key)"
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/golpo-openlibrary.XXXXXX")
trap 'rm -rf "$work"' EXIT INT TERM
cp "$plugin_dir/manifest.json" "$plugin_dir/icon.svg" "$work/"
cp -R "$plugin_dir/src" "$work/src"

"$golpo_plugin" validate "$work"
"$golpo_plugin" build "$work"
"$golpo_plugin" sign "$work" --key "$key"
mkdir -p "$plugin_dir/dist"
"$golpo_plugin" pack "$work" --out "$out"
"$golpo_plugin" verify "$out"
echo "sign-dev: wrote $out"
