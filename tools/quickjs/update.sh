#!/usr/bin/env bash
# Re-downloads one quickjs-ng release and reproduces the vendored tree in
# packages/golpo_plugin_host/native/quickjs/. Run by hand only: never from a
# build, a test or CI. Usage: tools/quickjs/update.sh <tag> [expected-sha256]
# Without an expected hash the script prints the hash of the downloaded
# archive; review it, then record it in VERSION and pass it next time.
set -euo pipefail

TAG="${1:?usage: update.sh <tag, e.g. v0.18.0> [expected sha256 of quickjs-amalgam.zip]}"
EXPECTED="${2:-}"
REPO="quickjs-ng/quickjs"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DEST="$ROOT/packages/golpo_plugin_host/native/quickjs"
URL="https://github.com/$REPO/releases/download/$TAG/quickjs-amalgam.zip"
LICENSE_URL="https://raw.githubusercontent.com/$REPO/$TAG/LICENSE"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

curl -fsSL "$URL" -o "$WORK/quickjs-amalgam.zip"
SHA="$(shasum -a 256 "$WORK/quickjs-amalgam.zip" | cut -d' ' -f1)"
echo "sha256 $SHA  $URL"
if [[ -n "$EXPECTED" && "$EXPECTED" != "$SHA" ]]; then
  echo "error: sha256 mismatch (expected $EXPECTED)" >&2
  exit 1
fi

unzip -q "$WORK/quickjs-amalgam.zip" -d "$WORK/x"
curl -fsSL "$LICENSE_URL" -o "$WORK/LICENSE"

# Keep only what the engine build needs. quickjs-libc.h is dropped: the std
# and os modules are never compiled (QJS_BUILD_LIBC stays undefined).
mkdir -p "$DEST"
cp "$WORK/x/quickjs-amalgam.c" "$WORK/x/quickjs.h" "$WORK/LICENSE" "$DEST/"

# Local patches (see docs/third-party-native.md), in file-name order. A patch
# that no longer applies stops the update: port it by hand, regenerate it
# with git diff and rerun test/native/{stack_overflow,oom_shape,builtin_sweep}_test.dart.
for p in "$ROOT"/tools/quickjs/patches/*.patch; do
  [[ -e "$p" ]] || continue
  git -C "$ROOT" apply "$p"
  echo "applied $(basename "$p")"
done

COMMIT="$(git ls-remote "https://github.com/$REPO" "refs/tags/$TAG^{}" "refs/tags/$TAG" | tail -1 | cut -f1)"
echo "tag $TAG commit $COMMIT"
echo "Now update $DEST/VERSION (tag, commit, sha256, date, file list)."
