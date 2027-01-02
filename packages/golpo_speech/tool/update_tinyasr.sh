#!/usr/bin/env bash
# Fetches TinyASR at one commit and writes the vendored tree in packages/golpo_speech/native/tinyasr/. Run by hand only:
# never from a build, a test or CI. Git itself proves that the files belong to the commit (the id is a hash over them).
# usage: packages/golpo_speech/tool/update_tinyasr.sh <full commit id>
# Read the whole difference before it is committed (it is native code that runs in the app), never take a commit before
# ded454fb88 (GPL until then), and change `commit:` and the date in VERSION by hand.
set -euo pipefail

COMMIT="${1:?usage: update_tinyasr.sh <full commit id>}"
[[ "$COMMIT" =~ ^[0-9a-f]{40}$ ]] || { echo "error: give the full commit id (40 characters)" >&2; exit 2; }
DEST="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/native/tinyasr"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

git init -q "$WORK"
git -C "$WORK" remote add origin https://github.com/dkaraush/tinyasr
# Without the blobs: the repository also holds model files of hundreds of megabytes.
git -C "$WORK" fetch -q --depth 1 --filter=blob:none origin "$COMMIT"
# What the build needs and nothing else. Cargo.toml is kept for the reader: the build calls rustc itself.
git -C "$WORK" checkout -q "$COMMIT" -- src Cargo.toml LICENSE

rm -rf "$DEST/src"
mkdir -p "$DEST"
cp -R "$WORK/src" "$WORK/Cargo.toml" "$WORK/LICENSE" "$DEST/"
(cd "$DEST" && LC_ALL=C find src Cargo.toml LICENSE -type f | LC_ALL=C sort | xargs shasum -a 256 > SHA256SUMS)
echo "vendored $COMMIT: $(wc -l < "$DEST/SHA256SUMS" | tr -d ' ') files. Now read the difference and update VERSION."
