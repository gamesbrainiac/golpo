#!/bin/sh
# Packs the first-party plugins. There are two bundles, both committed (REF-214):
#   app/assets/plugins/     the DEVELOPMENT bundle: every plugin, always what the sources give. Debug, profile and test builds.
#   app/release_plugins/    the RELEASE bundle: the plugins of a finished version, signed by the owner. Every release build has
#                           it in the place of the other (app/android/app/build.gradle.kts, app/ios/release_plugins.sh).
#                           An empty list while the app holds the TEST ONLY key.
# Both hold the plugins of BOTH editions. app/store_plugins/ has, for each, the list of a store build: without the plugins that
# only the open edition has (openEditionOnlyPluginIds in packages/golpo_plugin_host/lib/src/install/open_edition_only.dart).
# The build takes that list, and only the packages it names, into a store build (complete-book-details D8).
#
# Usage: tools/bundle-plugins.sh [--check] [--release] [--for-signing] [plugin-id ...]   (default: every plugin of the bundle)
#   (nothing)            writes the development bundle. A plugin that the owner signed as it is now keeps that signature, any
#                        other is signed with the TEST ONLY key and marked "placeholder": true. A development build accepts that
#                        key beside the owner's (FirstPartyKeys.ofApp); a finished build neither lists such a plugin nor
#                        accepts its signature. Needs no key.
#   --release            (or RELEASE=1 in the environment, as `make bundle-plugins RELEASE=1` sets it; REF-515) takes the packages
#                        that the owner signed (`make sign-first-party`, build/first-party/) into the release bundle, after
#                        checking that each is signed with the app's key and is what the sources give, and writes the
#                        development bundle again.
#   --check              writes nothing; fails when the development bundle is not what the sources give, or the release bundle
#                        holds something that the owner did not sign. The owner signs only before a release (REF-213), so a
#                        plugin that waits for a signature passes, and one NOTICE line names it. `make check` runs it.
#   --check --release    checks the release bundle as a release needs it: every plugin signed, and what the sources give today.
#   --for-signing        what `make sign-first-party` starts (tools/release/sign-first-party.mjs): UNSIGNED packages of a finished
#                        version and their index in the folder GOLPO_BUNDLE_OUT_DIR, which must be given; no key is touched.
#
# THE FIXED RULE (OSP-604; owner decision of 2026-12-27): Project Gutenberg is in no finished version, whatever its contact,
# its POLICY.md or the signing key says. The list is neverReleasedPluginIds in
# packages/golpo_plugin_host/lib/src/install/never_released.dart; the app obeys the same list at run time. With --release and
# --for-signing such a plugin, and the development-only org.golpo.mockstore (in no bundle at all: it reaches development builds
# only by link install from the mock store), is never listed, built or written, and is refused when asked for.
#
# With GOLPO_BUNDLE_OUT_DIR (tests) the bundle goes into that folder, or is compared with it, and every package is signed with
# the TEST ONLY key.
#
# What it does, per plugin (all offline; npm dependencies are the plugin's own `npm ci` setup step):
#   1. for org.golpo.gutenberg the contact guard (tools/guardrails/gutenberg-contact.sh: never an email
#      address). A plugin it refuses stops the run before anything is built.
#   2. builds and validates the plugin in a scratch copy (the committed manifest keeps its hash),
#   3. signs it (see below),
#   4. packs it (the SDK writes a byte-reproducible archive) and verifies the archive with the SDK,
#   5. writes <id>.golpo and index.json. Each index entry carries the
#      name and description of the plugin's manifest, so the app can show a plugin that is not installed
#      (OSP-102; the consent screen shows the verified manifest, never the index).
# The seeding test (packages/golpo_plugin_host/test/install/bundled_seeding_test.dart) then installs
# the result through the real installer under the shipped first-party key, as the app does.
#
# THE KEY. This script signs with one key only: the TEST ONLY first-party key (docs/first-party-key.md), whose private seed
# is PUBLIC in packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json. It never prints it, and never reads or accepts
# any other key material. The entry of a package signed with it is marked "placeholder": true, so a product build never lists
# it (AssetBundledPluginCatalog), and FirstPartyKeys refuses the key there. The packages of a release are signed by the owner
# with `make sign-first-party` (task 2.11), not by this script.
#
# Test hooks (tests only; the committed files stay put):
#   GOLPO_BUNDLE_KEY_IS_PRODUCTION=1  treat the signing key as a production key, so only the
#                                     fixed rule marks an entry as placeholder
#   GOLPO_BUNDLE_OUT_DIR=<dir>        write (or compare with) <dir> instead of the app's folders
#   GOLPO_GUTENBERG_CONTACT_FILE      a fixture copy of contact.ts for the contact guard
#
# COMMITTED. Both bundles are committed (public files, no secret), so tests and builds need no Node build, and a release
# is made from its commit alone. Drift is caught by `--check`.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
scratch=${GOLPO_BUNDLE_OUT_DIR:-}
dev_dir="$repo/app/assets/plugins"
release_dir="$repo/app/release_plugins"
out_dir=${scratch:-$dev_dir}
keys_json="$repo/packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json"
key_label="golpo TEST ONLY first-party key"
all_plugins="org.golpo.librivox org.golpo.openlibrary org.golpo.audnexus org.golpo.gutenberg"

dev_only_plugins="org.golpo.mockstore"
release=0
[ "${RELEASE:-0}" = 1 ] && release=1
check=0
for_signing=0
ids=""
for arg in "$@"; do
  case $arg in
    --check) check=1 ;;
    --release) release=1 ;;
    --for-signing) for_signing=1; release=1 ;;
    -*) echo "bundle-plugins: unknown option $arg" >&2; exit 2 ;;
    *) ids="$ids $arg" ;;
  esac
done

if [ "$for_signing" -eq 1 ] && [ -z "$scratch" ]; then
  echo "bundle-plugins: --for-signing needs the folder GOLPO_BUNDLE_OUT_DIR" >&2
  exit 2
fi

# What may be asked for: a release bundle has no plugin of the fixed rule, the development bundle has all.
never=$(node "$here/release/first-party-packages.mjs" never-released --root "$repo") || exit 1
if [ "$release" -eq 1 ]; then
  for id in $ids; do
    case " $dev_only_plugins $never " in
      *" $id "*) echo "bundle-plugins: a development-only plugin is refused in a release bundle; nothing was bundled" >&2; exit 1 ;;
    esac
  done
fi
released=""
for id in $all_plugins; do
  case " $never " in *" $id "*) ;; *) released="${released:+$released }$id" ;; esac
done
known=$all_plugins
[ "$release" -eq 0 ] || known=$released
ids=$(echo ${ids:-$known})

signed_dir="$repo/build/first-party"
if [ -z "$scratch" ]; then
  app_key=$(node "$here/release/first-party-packages.mjs" app-key --root "$repo") || exit 1
  if [ "$release" -eq 1 ] && [ "$app_key" != real ]; then
    echo "bundle-plugins: the app holds the TEST ONLY key, so there is no release bundle yet (docs/first-party-key.md); nothing was bundled" >&2
    exit 1
  fi
  if [ "$check" -eq 0 ]; then
    if [ "$ids" != "$known" ]; then
      echo "bundle-plugins: a bundle takes every plugin: leave PLUGINS out; nothing was bundled" >&2
      exit 1
    fi
    if [ "$release" -eq 1 ]; then
      if [ ! -f "$signed_dir/index.json" ]; then
        echo "bundle-plugins: there are no signed plugins in $signed_dir: the owner runs make sign-first-party KEY=<file> first (docs/first-party-key.md); nothing was bundled" >&2
        exit 1
      fi
      # the development bundle is written too
      known=$all_plugins
      ids=$all_plugins
    fi
  fi
fi
# Packages without a signature: to be signed, or to compare signed ones with.
unsigned=0
[ "$for_signing" -eq 1 ] || [ -z "$scratch" ] && unsigned=1

# Look at every requested plugin first, so a refusal builds and writes nothing.
for id in $ids; do
  case " $known " in
    *" $id "*) ;;
    *) echo "bundle-plugins: $id is not a bundled plugin (known: $known)" >&2; exit 1 ;;
  esac
  if [ "$id" = org.golpo.gutenberg ]; then
    "$repo/tools/guardrails/gutenberg-contact.sh" ${GOLPO_GUTENBERG_CONTACT_FILE:+"$GOLPO_GUTENBERG_CONTACT_FILE"} >/dev/null || {
      echo "bundle-plugins: the contact of $id is refused; nothing was bundled" >&2
      exit 1
    }
  fi
done

work=$(mktemp -d "${TMPDIR:-/tmp}/golpo-bundle-plugins.XXXXXX")
trap 'rm -rf "$work"' EXIT INT TERM
stage="$work/out"
mkdir -p "$stage"

if [ "$unsigned" -eq 0 ]; then
# The TEST ONLY seed, handed to the SDK through the environment only (never a file, never printed).
GOLPO_PLUGIN_KEY=$(node -e '
  const k = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).keys
    .find((x) => x.label === process.argv[2]);
  if (!k) { process.exit(1); }
  process.stdout.write(k.seedHex);
' "$keys_json" "$key_label") || { echo "bundle-plugins: TEST ONLY key not found in $keys_json" >&2; exit 1; }
export GOLPO_PLUGIN_KEY
fi

# The signing key is the TEST ONLY key unless a test says otherwise (see the test hooks above).
key_placeholder=true
[ "${GOLPO_BUNDLE_KEY_IS_PRODUCTION:-0}" = 1 ] && key_placeholder=false
# (without a signature there is no key yet: the signing step marks what the TEST ONLY key signs)
[ "$unsigned" -eq 1 ] && key_placeholder=false

index_entries="$work/index-entries.jsonl"
: > "$index_entries"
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
  if [ "$unsigned" -eq 1 ]; then
    "$cli" pack "$w" --allow-unsigned --out "$stage/$id.golpo"
    "$cli" verify "$stage/$id.golpo" --allow-unsigned
  else
    "$cli" sign "$w"
    "$cli" pack "$w" --out "$stage/$id.golpo"
    "$cli" verify "$stage/$id.golpo"
  fi
  placeholder=$key_placeholder
  case " $never " in *" $id "*) placeholder=true ;; esac
  node -e '
    const [file, id, placeholder] = process.argv.slice(1);
    const { version, name, description } = JSON.parse(require("fs").readFileSync(file, "utf8"));
    for (const [field, text] of Object.entries({ name, description })) {
      if (typeof text !== "string" || text.trim() === "") {
        console.error(`bundle-plugins: the manifest of ${id} has no ${field}`);
        process.exit(1);
      }
    }
    const entry = { id, version, name, description, file: id + ".golpo", placeholder: placeholder === "true" };
    process.stdout.write(JSON.stringify(entry) + "\n");
  ' "$w/manifest.json" "$id" "$placeholder" >> "$index_entries"
done

node -e '
  const entries = require("fs").readFileSync(process.argv[1], "utf8").split("\n").filter(Boolean).map((l) => JSON.parse(l));
  process.stdout.write(JSON.stringify({ format: "golpo-bundled-plugins", version: 1, plugins: entries }, null, 2) + "\n");
' "$index_entries" > "$stage/index.json"

if [ -z "$scratch" ]; then
  packages() { node "$here/release/first-party-packages.mjs" "$@" --root "$repo" --fresh "$stage"; }
  part=""
  [ "$ids" = "$known" ] || part="--part"
  if [ "$check" -eq 1 ] && [ "$release" -eq 1 ]; then
    packages compare --signed "$release_dir" $part || {
      echo "bundle-plugins: $release_dir is not ready for a release; the owner runs make sign-first-party KEY=<file>, then make bundle-plugins RELEASE=1 (docs/first-party-key.md)" >&2
      exit 1
    }
    echo "bundle-plugins: app/release_plugins is up to date and signed with the app's key"
    exit 0
  fi
  if [ "$release" -eq 1 ]; then
    packages compare --signed "$signed_dir" || {
      echo "bundle-plugins: the signed plugins in $signed_dir cannot be used; the owner runs make sign-first-party KEY=<file>, then make bundle-plugins RELEASE=1 (docs/first-party-key.md); nothing was bundled" >&2
      exit 1
    }
    # the packages of an earlier release go, so that one that is left out now does not stay behind
    mkdir -p "$release_dir"
    rm -f "$release_dir"/*.golpo
    for id in $released; do cp "$signed_dir/$id.golpo" "$release_dir/$id.golpo"; done
    cp "$signed_dir/index.json" "$release_dir/index.json"
    echo "bundle-plugins: took the signed plugins of $signed_dir into $release_dir (ids: $released)"
  fi
  notice=""
  if [ "$check" -eq 1 ]; then
    if [ "$app_key" = real ]; then
      # (the plugins of the fixed rule are never signed: nothing to look at when only they are asked for)
      asked=""
      for id in $ids; do case " $released " in *" $id "*) asked="$asked $id" ;; esac; done
      [ -z "$asked" ] || notice=$(packages compare --signed "$release_dir" --development $part) || {
        echo "bundle-plugins: $release_dir holds something that the owner did not sign (docs/first-party-key.md)" >&2
        exit 1
      }
    else
      node "$here/release/first-party-packages.mjs" release-ready --root "$repo" >/dev/null || exit 1
    fi
  fi
  packages develop --signed "$release_dir" || { echo "bundle-plugins: nothing was bundled" >&2; exit 1; }
  [ -z "$notice" ] || echo "bundle-plugins: $notice"
fi

if [ "$check" -eq 1 ]; then
  # Compare against what is committed (only the plugins this run built, plus the index).
  status=0
  for f in "$stage"/*; do
    name=$(basename "$f")
    # The index lists every bundled plugin: a run for a subset cannot be compared with it.
    [ "$name" = index.json ] && [ "$ids" != "$known" ] && continue
    cmp -s "$f" "$out_dir/$name" || { echo "bundle-plugins: $out_dir/$name is stale or missing; run 'make bundle-plugins'" >&2; status=1; }
  done
  if [ "$release" -eq 1 ]; then
    for id in $never; do
      [ ! -e "$out_dir/$id.golpo" ] || { echo "bundle-plugins: $out_dir/$id.golpo does not belong in a release bundle" >&2; status=1; }
    done
  fi
  [ -n "$scratch" ] || node "$here/release/first-party-packages.mjs" store-lists --root "$repo" --check || status=1
  [ "$status" -eq 0 ] && echo "bundle-plugins: app/assets/plugins is up to date"
  exit "$status"
fi

mkdir -p "$out_dir"
# (a plugin that is no longer bundled does not stay behind)
[ -n "$scratch" ] || rm -f "$out_dir"/*.golpo
for f in "$stage"/*; do
  cp "$f" "$out_dir/$(basename "$f")"
done
if [ "$release" -eq 1 ] && [ -n "$scratch" ]; then
  for id in $never; do rm -f "$out_dir/$id.golpo"; done
fi
[ -n "$scratch" ] || node "$here/release/first-party-packages.mjs" store-lists --root "$repo"
echo "bundle-plugins: wrote $out_dir (ids: $ids)"
