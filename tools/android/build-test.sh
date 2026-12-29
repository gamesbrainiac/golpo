#!/usr/bin/env bash
# `make build-android-open-test` (usage: build-test.sh <flavour>): the optimised TEST build (profile) of one edition, on the
# developer's Mac and in the GitHub job `apk` alike (bootstrap-foundation 7.31). tools/android/build.sh builds it,
# tools/build-check/test-apk.mjs checks the finished file, and only a file that passed is put into build/test-apk/ as
# golpo-<flavour>-test-<commit>.apk (`-changed` when tracked files differ from the commit). It is never a release: Gradle signs
# it with the debug key of the machine, which on GitHub is one made in that run. It installs and starts nothing.
# On GitHub (GITHUB_ACTIONS=true) it also writes build/test-apk/summary.md, the text of the job summary, and output.txt, the
# SHA-256 that the job `prerelease` compares its file with (7.32).
# GOLPO_TEST_APK_DIR overrides build/test-apk (tests only).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../lib/toolchain.sh"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/versions.env"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/lib/flavour.sh"

FLAVOUR="${1:-}"
flavour_require "$FLAVOUR" build-android
OUT="${GOLPO_TEST_APK_DIR:-$REPO_ROOT/build/test-apk}"
APK="${GOLPO_APK:-$REPO_ROOT/$(flavour_apk_path "$FLAVOUR" profile)}"

# The name says what was built, so it is read before the build.
commit="$(git -C "$REPO_ROOT" rev-parse --short=12 HEAD)"
changes="$(git -C "$REPO_ROOT" status --porcelain --untracked-files=no)"
name="golpo-$FLAVOUR-test-$commit"
[[ -z "$changes" ]] || name="$name-changed"

# Nothing of an earlier build may be taken for this one.
rm -rf "$OUT"
[[ "${GOLPO_SKIP_BUILD:-}" == "1" ]] || rm -f "$APK"
bash "$SCRIPT_DIR/build.sh" "$FLAVOUR" profile
node "$REPO_ROOT/tools/build-check/test-apk.mjs" "$APK" "$FLAVOUR"

mkdir -p "$OUT"
cp "$APK" "$OUT/$name.apk"
if command -v sha256sum >/dev/null 2>&1; then sum="$(sha256sum "$OUT/$name.apk")"; else sum="$(shasum -a 256 "$OUT/$name.apk")"; fi
sum="${sum%% *}"
size="$(wc -c < "$OUT/$name.apk" | tr -d ' ')"

if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
  edition="$FLAVOUR"
  [[ "$FLAVOUR" == open ]] && edition="Golpo Open"
  {
    echo "### $edition: a TEST build, not a release"
    echo
    echo "- File: \`$name.apk\`, $((size / 1000000)) MB, SHA-256 \`$sum\`"
    echo "- Where: under \"Artifacts\" on the page of this run. GitHub asks for a login, packs the file in a zip and deletes it after 14 days."
    echo "- After a push to \`main\`, when every job has passed, the same file is also on the releases page, without a login: a pre-release called \"Golpo Open test build\"."
    echo "- It is for trying out only. The app does not offer it as an update."
    echo "- No secret and no key of the owner was used. It is signed with a debug key that this run made and that is gone afterwards."
    echo "- So it **cannot be installed over another build**: Android refuses it until the installed Golpo Open is removed, and removing it deletes its library and settings. Make a backup in the app first."
    echo "- It is optimised like a release, but a computer connected with USB debugging can read its data."
    echo "- Checked in the finished file: the application id, the name, the bundled plugins, the icon, no development trust, not the test copy of the device tests."
    echo "- This job builds only. It ran no test."
  } > "$OUT/summary.md"
  echo "sha256=$sum" > "$OUT/output.txt"
fi
echo "SHA-256: $sum"
echo "test APK: $OUT/$name.apk"
