#!/usr/bin/env bash
# `make test-ios-rules`, third part: compiles the Foundation-only files of linked documents (address,
# bookmark store, reading; add-library task 2.30) with the checks in main.swift for the Mac and runs
# them, once with the Mac's real bookmarks and once with a stand-in that counts every access. No
# simulator, no Xcode project, no signing. macOS with swiftc only (exit 10 elsewhere).
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]] || ! command -v swiftc >/dev/null 2>&1; then
  echo "error: needs macOS with swiftc (Xcode or the command line tools); nothing was run" >&2
  exit 10
fi

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$HERE/../.." && pwd)/Runner/Documents"
OUT="$(mktemp -d "${TMPDIR:-/tmp}/golpo-linked-documents.XXXXXX")"
trap 'rm -rf "$OUT"' EXIT

swiftc -swift-version 5 -o "$OUT/linked-documents" \
  "$SRC/BookmarkAddress.swift" "$SRC/BookmarkStore.swift" "$SRC/LinkedDocuments.swift" "$HERE/main.swift"
mkdir "$OUT/work"
"$OUT/linked-documents" "$OUT/work"
