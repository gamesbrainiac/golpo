#!/bin/sh
# Builds, signs, packs and verifies the mock store plugin with the DEVELOPMENT publisher key.
#
# The private key is generated on first use into keys/dev-publisher.key (git-ignored, owner-only, made by
# `golpo-plugin keygen`), so no private key is ever committed. CI can instead set GOLPO_PLUGIN_KEY to the
# contents of a key file; then no file is created or read here. The plugin signed this way is attributed to
# the development key and is therefore unverified in the app, which is what the mock store package link needs.
#
# The manifest, src/ and the bundle are copied to build/work/ first, so signing (which writes keyId and the
# signature) never touches the committed manifest.json. Output: build/org.golpo.mockstore.golpo.
# Usage: sh scripts/sign-dev.sh   (after: npm --prefix plugins/org.golpo.mockstore install)
set -eu

PLUGIN_DIR=$(cd "$(dirname "$0")/.." && pwd)
CLI="$PLUGIN_DIR/node_modules/.bin/golpo-plugin"
KEY_DIR="$PLUGIN_DIR/keys"
KEY="$KEY_DIR/dev-publisher.key"
BUILD_DIR="$PLUGIN_DIR/build"
WORK="$BUILD_DIR/work"
PACKAGE="$BUILD_DIR/org.golpo.mockstore.golpo"

if [ ! -x "$CLI" ]; then
  echo "error: $CLI is missing; run: npm --prefix plugins/org.golpo.mockstore install" >&2
  exit 1
fi

rm -rf "$WORK"
mkdir -p "$WORK"
cp "$PLUGIN_DIR/manifest.json" "$WORK/"
cp -R "$PLUGIN_DIR/src" "$WORK/"

"$CLI" build "$WORK"

if [ -n "${GOLPO_PLUGIN_KEY:-}" ]; then
  "$CLI" sign "$WORK"
else
  if [ ! -f "$KEY" ]; then
    mkdir -p "$KEY_DIR"
    "$CLI" keygen --out "$KEY"
  fi
  "$CLI" sign "$WORK" --key "$KEY"
fi

rm -f "$PACKAGE"
"$CLI" pack "$WORK" --out "$PACKAGE"
"$CLI" verify "$PACKAGE"
rm -rf "$WORK"
echo "signed development package: $PACKAGE"
