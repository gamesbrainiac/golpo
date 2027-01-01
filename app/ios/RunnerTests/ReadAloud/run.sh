#!/usr/bin/env bash
# `make test-ios-rules`, fifth part: compiles the iPhone's voice for summaries (add-book-summaries 4.1)
# with the checks in main.swift for the Mac and runs them. Nothing is heard; no simulator, no Xcode
# project. macOS with swiftc only (exit 10 elsewhere).
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]] || ! command -v swiftc >/dev/null 2>&1; then
  echo "error: needs macOS with swiftc (Xcode or the command line tools); nothing was run" >&2
  exit 10
fi

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$HERE/../.." && pwd)/Runner"
OUT="$(mktemp -d "${TMPDIR:-/tmp}/golpo-read-aloud.XXXXXX")"
trap 'rm -rf "$OUT"' EXIT

swiftc -swift-version 5 -target "$(uname -m)-apple-macosx13.0" -o "$OUT/read-aloud" \
  "$SRC/ReadAloud/SummaryReader.swift" "$HERE/main.swift"
"$OUT/read-aloud"
