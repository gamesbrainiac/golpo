#!/bin/sh
# Packs the first-party plugins into app/assets/plugins/ (task REF-209, add-reference-plugins 2.9).
#
# Usage: tools/bundle-plugins.sh [--check] [plugin-id ...]     (default: every bundled plugin below)
#   --check   build into a scratch folder and fail when app/assets/plugins/ differs (drift check;
#             writes nothing). `make check` runs it through tools/test.sh.
#
# What it does, per plugin (all offline; npm dependencies are the plugin's own `npm ci` setup step):
#   1. the release gate for that plugin, if it has one (only org.golpo.gutenberg: the owner's
#      POLICY.md sign-off, tools/guardrails/gutenberg-policy-signoff.sh). A gated plugin that is
#      not signed off is REFUSED before anything is built; the other plugins are not affected.
#   2. builds and validates the plugin in a scratch copy (the committed manifest keeps its hash),
#   3. signs it with the TEST ONLY first-party key from the host's fixture keys (see below),
#   4. packs it (the SDK writes a byte-reproducible archive) and verifies the archive with the SDK,
#   5. writes app/assets/plugins/<id>.golpo and app/assets/plugins/index.json.
# The seeding test (packages/golpo_plugin_host/test/install/bundled_seeding_test.dart) then installs
# the result through the real installer under the shipped first-party key, as the app does.
#
# THE KEY. The app seeds only packages that verify under its first-party key. That key is today the
# TEST ONLY placeholder (docs/first-party-key.md), whose private seed is PUBLIC in
# packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json. This script uses exactly that
# key, never prints it, and never reads or accepts any other key material. Because the package is
# signed with a public key, every index entry is marked "placeholder": true, so a product build
# never lists it (AssetBundledPluginCatalog) and FirstPartyKeys refuses the key there. Release
# packages are signed by the owner-started workflow (task 2.11), not by this script.
#
# COMMITTED. The packed .golpo and index.json are committed, so the seeding test and
# `make build-android-host` need no Node build. Drift is caught by `--check`.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
out_dir="$repo/app/assets/plugins"
keys_json="$repo/packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json"
key_label="golpo TEST ONLY first-party key"
all_plugins="org.golpo.librivox org.golpo.openlibrary org.golpo.gutenberg"

check=0
ids=""
for arg in "$@"; do
  case $arg in
    --check) check=1 ;;
    -*) echo "bundle-plugins: unknown option $arg" >&2; exit 2 ;;
    *) ids="$ids $arg" ;;
  esac
done
[ -n "$ids" ] || ids=$all_plugins

# Per-plugin release gates. Only the Gutenberg plugin is gated on the owner's policy sign-off.
gate() {
  case $1 in
    org.golpo.gutenberg) "$repo/tools/guardrails/gutenberg-policy-signoff.sh" ;;
    *) return 0 ;;
  esac
}

# Gate every requested plugin first, so a refusal builds and writes nothing.
for id in $ids; do
  gate "$id" || { echo "bundle-plugins: $id is not released; nothing was bundled" >&2; exit 1; }
done
for id in $ids; do
  case " $all_plugins " in
    *" $id "*) ;;
    *) echo "bundle-plugins: $id is not a bundled plugin (known: $all_plugins)" >&2; exit 1 ;;
  esac
done

work=$(mktemp -d "${TMPDIR:-/tmp}/golpo-bundle-plugins.XXXXXX")
trap 'rm -rf "$work"' EXIT INT TERM
stage="$work/out"
mkdir -p "$stage"

# The TEST ONLY seed, handed to the SDK through the environment only (never a file, never printed).
GOLPO_PLUGIN_KEY=$(node -e '
  const k = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).keys
    .find((x) => x.label === process.argv[2]);
  if (!k) { process.exit(1); }
  process.stdout.write(k.seedHex);
' "$keys_json" "$key_label") || { echo "bundle-plugins: TEST ONLY key not found in $keys_json" >&2; exit 1; }
export GOLPO_PLUGIN_KEY

index_entries=""
for id in $ids; do
  plugin_dir="$repo/plugins/$id"
  cli="$plugin_dir/node_modules/.bin/golpo-plugin"
  if [ ! -x "$cli" ]; then
    echo "bundle-plugins: $cli is missing; run 'npm --prefix plugins/$id ci' first" >&2
    exit 1
  fi
  w="$work/$id"
  mkdir -p "$w"
  cp "$plugin_dir/manifest.json" "$plugin_dir/icon.svg" "$w/"
  cp -R "$plugin_dir/src" "$w/src"
  "$cli" validate "$w"
  "$cli" build "$w"
  "$cli" sign "$w"
  "$cli" pack "$w" --out "$stage/$id.golpo"
  "$cli" verify "$stage/$id.golpo"
  version=$(node -e 'process.stdout.write(JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).version)' "$w/manifest.json")
  index_entries="$index_entries $id:$version"
done

node -e '
  const entries = process.argv.slice(1).map((s) => {
    const i = s.lastIndexOf(":");
    const id = s.slice(0, i);
    return { id, version: s.slice(i + 1), file: id + ".golpo", placeholder: true };
  });
  process.stdout.write(JSON.stringify({ format: "golpo-bundled-plugins", version: 1, plugins: entries }, null, 2) + "\n");
' $index_entries > "$stage/index.json"

if [ "$check" -eq 1 ]; then
  # Compare against what is committed (only the plugins this run built, plus the index).
  status=0
  for f in "$stage"/*; do
    name=$(basename "$f")
    # The index lists every bundled plugin: a run for a subset cannot be compared with it.
    [ "$name" = index.json ] && [ "$(echo $ids)" != "$all_plugins" ] && continue
    cmp -s "$f" "$out_dir/$name" || { echo "bundle-plugins: $out_dir/$name is stale or missing; run 'make bundle-plugins'" >&2; status=1; }
  done
  [ "$status" -eq 0 ] && echo "bundle-plugins: app/assets/plugins is up to date"
  exit "$status"
fi

mkdir -p "$out_dir"
for f in "$stage"/*; do
  cp "$f" "$out_dir/$(basename "$f")"
done
echo "bundle-plugins: wrote $out_dir (ids:$ids)"
