#!/bin/sh
# Packs the first-party plugins into app/assets/plugins/ (task REF-209, add-reference-plugins 2.9).
#
# Usage: tools/bundle-plugins.sh [--check] [--release] [--for-signing] [plugin-id ...]   (default: every bundled plugin below)
#   --release (or RELEASE=1 in the environment, as `make bundle-plugins RELEASE=1` sets it; REF-515)
#             a release bundle: the development-only plugin org.golpo.mockstore is refused by name if
#             asked for and is never listed, built or written. It is not in the bundled list in any mode
#             (it reaches development builds only by link install from the mock store); this makes the
#             exclusion explicit and tested.
#   --check   build into a scratch folder and fail when app/assets/plugins/ differs (drift check;
#             writes nothing). `make check` runs it through tools/test.sh.
#
#   --for-signing   what `make sign-first-party` starts (tools/release/sign-first-party.mjs): UNSIGNED packages and their
#             index in the folder GOLPO_BUNDLE_OUT_DIR, which must be given; no key is touched. A plugin whose release
#             gate refuses is left out and named, and the others are built.
#
# WITH THE OWNER'S KEY (REF-211). Once first_party_keys.json holds a real key, packages signed with the TEST ONLY key are of
# no use to a finished app, and this script cannot sign with the real one. For app/assets/plugins it then does this instead:
#   --release  takes the packages the owner signed (`make sign-first-party`, build/first-party/), after checking that each is
#              signed with the app's key and holds exactly what the sources give today; a plugin whose gate refuses is left out
#   --check    checks the committed packages. The owner signs only before a release (REF-213), so a plugin that changed since
#              passes, and one NOTICE line names it: its package is the one last signed, or the one of `neither`
#   --check --release   checks them as a release needs them: every plugin signed, and what the sources give today
#   neither    a DEVELOPMENT bundle: a plugin that is signed and unchanged stays, a changed one is signed with the TEST ONLY
#              key and marked "placeholder": true. A development build accepts that key beside the owner's
#              (FirstPartyKeys.ofApp); a finished build neither lists such a plugin nor accepts its signature
# A bundle into a scratch folder (GOLPO_BUNDLE_OUT_DIR, tests) is signed with the TEST ONLY key as ever.
#
# What it does, per plugin (all offline; npm dependencies are the plugin's own `npm ci` setup step):
#   1. the release gate for that plugin, if it has one (only org.golpo.gutenberg: the owner's
#      POLICY.md sign-off, tools/guardrails/gutenberg-policy-signoff.sh). A gated plugin that is
#      not signed off is REFUSED before anything is built; the other plugins are not affected.
#   2. builds and validates the plugin in a scratch copy (the committed manifest keeps its hash),
#   3. signs it with the TEST ONLY first-party key from the host's fixture keys (see below),
#   4. packs it (the SDK writes a byte-reproducible archive) and verifies the archive with the SDK,
#   5. writes app/assets/plugins/<id>.golpo and app/assets/plugins/index.json. Each index entry carries the
#      name and description of the plugin's manifest, so the app can show a plugin that is not installed
#      (OSP-102; the consent screen shows the verified manifest, never the index).
# The seeding test (packages/golpo_plugin_host/test/install/bundled_seeding_test.dart) then installs
# the result through the real installer under the shipped first-party key, as the app does.
#
# THE KEY. The app seeds only packages that verify under its first-party key. That key is today the
# TEST ONLY placeholder (docs/first-party-key.md), whose private seed is PUBLIC in
# packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json. This script uses exactly that
# key, never prints it, and never reads or accepts any other key material. Because the package is
# signed with a public key, every index entry is marked "placeholder": true, so a product build
# never lists it (AssetBundledPluginCatalog) and FirstPartyKeys refuses the key there. Release
# packages are signed by the owner with `make sign-first-party` (task 2.11), not by this script.
#
# THE CONTACT (TXT-410, design D13). The Gutenberg entry is ALSO marked "placeholder": true while
# its contact (plugins/org.golpo.gutenberg/src/contact.ts) is the placeholder, whatever key signed
# the package; a real contact without a matching "Contact:" line in POLICY.md refuses the plugin
# (tools/guardrails/gutenberg-contact.sh). Test hooks (tests only; the committed files stay put):
#   GOLPO_BUNDLE_KEY_IS_PRODUCTION=1  treat the signing key as a production key, so only the
#                                     contact rule marks an entry as placeholder
#   GOLPO_BUNDLE_OUT_DIR=<dir>        write (or compare with) <dir> instead of app/assets/plugins
#   GOLPO_GUTENBERG_CONTACT_FILE / GOLPO_GUTENBERG_POLICY_FILE   fixture copies of contact.ts and
#                                     POLICY.md for the two Gutenberg guards
#
# COMMITTED. The packed .golpo and index.json are committed, so the seeding test and
# `make build-android-host` need no Node build. Drift is caught by `--check`.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
out_dir=${GOLPO_BUNDLE_OUT_DIR:-"$repo/app/assets/plugins"}
keys_json="$repo/packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json"
key_label="golpo TEST ONLY first-party key"
all_plugins="org.golpo.librivox org.golpo.openlibrary org.golpo.gutenberg"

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
[ -n "$ids" ] || ids=$all_plugins

if [ "$release" -eq 1 ]; then
  for id in $ids; do
    case " $dev_only_plugins " in
      *" $id "*) echo "bundle-plugins: a development-only plugin is refused in a release bundle; nothing was bundled" >&2; exit 1 ;;
    esac
  done
fi

# "signed": the result is for the app itself and the app holds a real key (see WITH THE OWNER'S KEY above).
signed=0
signed_dir="$repo/build/first-party"
if [ "$for_signing" -eq 1 ]; then
  [ -n "${GOLPO_BUNDLE_OUT_DIR:-}" ] || { echo "bundle-plugins: --for-signing needs the folder GOLPO_BUNDLE_OUT_DIR" >&2; exit 2; }
elif [ -z "${GOLPO_BUNDLE_OUT_DIR:-}" ]; then
  app_key=$(node "$here/release/first-party-packages.mjs" app-key --root "$repo") || exit 1
  [ "$app_key" = real ] && signed=1
fi
if [ "$signed" -eq 1 ] && [ "$check" -eq 0 ]; then
  if [ "$ids" != "$all_plugins" ]; then
    echo "bundle-plugins: with the owner's key in the app a bundle takes every plugin: leave PLUGINS out; nothing was bundled" >&2
    exit 1
  fi
  if [ "$release" -eq 1 ] && [ ! -f "$signed_dir/index.json" ]; then
    echo "bundle-plugins: there are no signed plugins in $signed_dir: the owner runs make sign-first-party KEY=<file> first (docs/first-party-key.md); nothing was bundled" >&2
    exit 1
  fi
fi
# Packages without a signature: to be signed, or to compare signed ones with.
unsigned=0
[ "$for_signing" -eq 1 ] || [ "$signed" -eq 1 ] && unsigned=1
leave_out=0
[ "$for_signing" -eq 1 ] || { [ "$signed" -eq 1 ] && [ "$check" -eq 0 ]; } && leave_out=1

# Per-plugin release gates. Only the Gutenberg plugin is gated on the owner's policy sign-off.
gate() {
  case $1 in
    org.golpo.gutenberg)
      "$repo/tools/guardrails/gutenberg-policy-signoff.sh" ${GOLPO_GUTENBERG_POLICY_FILE:+"$GOLPO_GUTENBERG_POLICY_FILE"} || return 1
      gutenberg_contact=$("$repo/tools/guardrails/gutenberg-contact.sh" \
        ${GOLPO_GUTENBERG_CONTACT_FILE:+"$GOLPO_GUTENBERG_CONTACT_FILE" ${GOLPO_GUTENBERG_POLICY_FILE:+"$GOLPO_GUTENBERG_POLICY_FILE"}}) || return 1
      ;;
    *) return 0 ;;
  esac
}
gutenberg_contact=

# Gate every requested plugin first, so a refusal builds and writes nothing.
released=""
for id in $ids; do
  if gate "$id"; then
    released="$released $id"
  elif [ "$leave_out" -eq 1 ]; then
    echo "bundle-plugins: left out: $id (its release gate refused it)" >&2
  else
    echo "bundle-plugins: $id is not released; nothing was bundled" >&2
    exit 1
  fi
done
ids=$released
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

# The signing key is the TEST ONLY key unless a test says otherwise (see THE CONTACT above).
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
  [ "$id" = org.golpo.gutenberg ] && [ "$gutenberg_contact" = placeholder ] && placeholder=true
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

if [ "$signed" -eq 1 ]; then
  packages() { node "$here/release/first-party-packages.mjs" "$@" --root "$repo" --fresh "$stage"; }
  if [ "$release" -eq 1 ] && [ "$check" -eq 0 ]; then
    packages compare --signed "$signed_dir" || {
      echo "bundle-plugins: the signed plugins in $signed_dir cannot be used; the owner runs make sign-first-party KEY=<file>, then make bundle-plugins RELEASE=1 (docs/first-party-key.md); nothing was bundled" >&2
      exit 1
    }
    from=$signed_dir
  elif [ "$check" -eq 0 ]; then
    packages develop --signed "$out_dir" || { echo "bundle-plugins: nothing was bundled" >&2; exit 1; }
    from=$stage
  else
    part=""
    [ "$(echo $ids)" = "$all_plugins" ] || part="--part"
    if [ "$release" -eq 1 ]; then
      packages compare --signed "$out_dir" $part || {
        echo "bundle-plugins: $out_dir is not ready for a release; the owner runs make sign-first-party KEY=<file>, then make bundle-plugins RELEASE=1 (docs/first-party-key.md)" >&2
        exit 1
      }
      notice=""
    else
      notice=$(packages compare --signed "$out_dir" --development $part) || {
        echo "bundle-plugins: $out_dir holds something that is neither what the sources give nor what the owner signed; run make bundle-plugins (docs/first-party-key.md)" >&2
        exit 1
      }
    fi
    if [ -n "$notice" ]; then
      echo "bundle-plugins: $notice"
    else
      echo "bundle-plugins: app/assets/plugins is up to date and signed with the app's key"
    fi
    exit 0
  fi
  # the packages of an earlier bundle go, so that one that is left out now does not stay behind
  mkdir -p "$out_dir"
  rm -f "$out_dir"/*.golpo
  for id in $ids; do cp "$from/$id.golpo" "$out_dir/$id.golpo"; done
  cp "$from/index.json" "$out_dir/index.json"
  if [ "$release" -eq 1 ]; then
    echo "bundle-plugins: took the signed plugins of $signed_dir into $out_dir (ids:$ids)"
  else
    echo "bundle-plugins: wrote $out_dir for development builds (ids:$ids)"
    notice=$(packages compare --signed "$out_dir" --development) || exit 1
    [ -z "$notice" ] || echo "bundle-plugins: $notice"
  fi
  exit 0
fi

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
