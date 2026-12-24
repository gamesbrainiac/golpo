#!/bin/sh
# Builds the development-signed reference plugin package the mock store serves for link installs
# (task REF-413). Usage: sh tools/mock-store/scripts/build-plugin.sh [out-dir]
#
# Output (default tools/mock-store/plugin-dist, git-ignored, never hand-copied):
#   <out-dir>/org.golpo.mockstore.golpo   the packed archive
#   <out-dir>/org.golpo.mockstore/        the unpacked form (manifest.json, bundle, signature)
# Both come from plugins/org.golpo.mockstore with the SDK (`build`, `sign`, `pack`, `pack --unpacked`) and are
# verified with `golpo-plugin verify`. The committed manifest is never touched: building happens in a scratch copy.
#
# THE KEY. DEVELOPMENT ONLY: the package is signed with the repository's "golpo TEST ONLY unknown publisher key"
# (packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json, whose seed is public). That key is not in
# the app's keyring, so the app shows this package as an unverified publisher (design D9, mock-store spec). The
# first-party key is never used and no other key material is read. The seed goes to the SDK through the
# environment only and is never printed.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../../.." && pwd)
out=${1:-"$here/../plugin-dist"}
id=org.golpo.mockstore
plugin_dir="$repo/plugins/$id"
cli="$plugin_dir/node_modules/.bin/golpo-plugin"
keys_json="$repo/packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json"
key_label="golpo TEST ONLY unknown publisher key"

[ -x "$cli" ] || { echo "build-plugin: $cli is missing; run 'npm --prefix plugins/$id ci' first" >&2; exit 1; }

GOLPO_PLUGIN_KEY=$(node -e '
  const k = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).keys
    .find((x) => x.label === process.argv[2]);
  if (!k) { process.exit(1); }
  process.stdout.write(k.seedHex);
' "$keys_json" "$key_label") || { echo "build-plugin: the TEST ONLY key is not in $keys_json" >&2; exit 1; }
export GOLPO_PLUGIN_KEY

work=$(mktemp -d "${TMPDIR:-/tmp}/golpo-mock-store-plugin.XXXXXX")
trap 'rm -rf "$work"' EXIT INT TERM
w="$work/$id"
mkdir -p "$w"
cp "$plugin_dir/manifest.json" "$w/"
[ ! -f "$plugin_dir/icon.svg" ] || cp "$plugin_dir/icon.svg" "$w/"
cp -R "$plugin_dir/src" "$w/src"
"$cli" validate "$w"
"$cli" build "$w"
"$cli" sign "$w"

stage="$work/out"
mkdir -p "$stage"
"$cli" pack "$w" --out "$stage/$id.golpo"
"$cli" pack "$w" --unpacked --out "$stage/$id"
"$cli" verify "$stage/$id.golpo"
"$cli" verify "$stage/$id"

mkdir -p "$out"
rm -rf "$out/$id.golpo" "$out/$id"
cp "$stage/$id.golpo" "$out/$id.golpo"
cp -R "$stage/$id" "$out/$id"
echo "build-plugin: wrote $out/$id.golpo and $out/$id/ (development-signed)"
