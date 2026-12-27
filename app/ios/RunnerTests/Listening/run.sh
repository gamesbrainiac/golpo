#!/usr/bin/env bash
# `make test-ios-rules`, fourth part: compiles the iPhone's listening code (locate-by-listening 3.2
# and 3.3) with the checks next to this file for the Mac and runs them. Audio files are made on the
# way; no recognition, no permission, no simulator, no Xcode project. macOS with swiftc only (exit 10
# elsewhere).
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]] || ! command -v swiftc >/dev/null 2>&1; then
  echo "error: needs macOS with swiftc (Xcode or the command line tools); nothing was run" >&2
  exit 10
fi

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$HERE/../.." && pwd)/Runner"
OUT="$(mktemp -d "${TMPDIR:-/tmp}/golpo-listening.XXXXXX")"
trap 'rm -rf "$OUT"' EXIT

# An older target than this Mac, like the app's: a class of iOS 26 without `if #available` does not
# compile.
sources=()
for file in "$SRC"/Listening/*.swift; do
  [[ "$file" == */ListeningChannel.swift ]] || sources+=("$file")
done
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macosx13.0" -o "$OUT/listening" \
  "$SRC/Documents/BookmarkAddress.swift" "$SRC/Documents/BookmarkStore.swift" \
  "$SRC/Documents/LinkedDocuments.swift" "${sources[@]}" "$HERE"/*.swift
mkdir "$OUT/work"
"$OUT/listening" "$OUT/work"
