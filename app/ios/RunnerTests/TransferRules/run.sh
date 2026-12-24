#!/usr/bin/env bash
# `make test-ios-rules`: compiles the iOS transfer engine's Foundation-only rules
# (app/ios/Runner/Downloads: TransferRules, TransferSpec, TransferJournal, TransferLog,
# PreResolution, HopAudit, ResponseRules) with this check for the Mac and runs it against the shared security
# vectors. No simulator, no Xcode project, no signing. macOS with swiftc only (exit 10 elsewhere).
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]] || ! command -v swiftc >/dev/null 2>&1; then
  echo "error: needs macOS with swiftc (Xcode or the command line tools); nothing was run" >&2
  exit 10
fi

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="$(cd "$HERE/../../.." && pwd)"
SRC="$APP/ios/Runner/Downloads"
OUT="$(mktemp -d "${TMPDIR:-/tmp}/golpo-transfer-rules.XXXXXX")"
trap 'rm -rf "$OUT"' EXIT

swiftc -swift-version 5 -o "$OUT/transfer-rules" \
  "$SRC/TransferRules.swift" "$SRC/TransferSpec.swift" "$SRC/TransferJournal.swift" \
  "$SRC/TransferLog.swift" "$SRC/PreResolution.swift" "$SRC/HopAudit.swift" "$SRC/ResponseRules.swift" \
  "$HERE/JournalNeverUrl.swift" "$HERE/TransferLogNeverUrl.swift" "$HERE/main.swift"
"$OUT/transfer-rules" "$APP/test/platform/downloads/fixtures/transfer_security_vectors.json"
