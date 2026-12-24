#!/usr/bin/env bash
# `make test-ios-rules`: compiles the iOS transfer engine's Foundation-only rules
# (app/ios/Runner/Downloads: TransferRules, TransferSpec, TransferJournal, TransferLog,
# PreResolution, HopAudit, ResponseRules, AddressExemption, DevHostExemption) with this check for
# the Mac and runs it against the shared security vectors. No simulator, no Xcode project, no
# signing. macOS with swiftc only (exit 10 elsewhere).
#
# Two compiles (add-reference-plugins task 4.20): with `-D DEBUG`, as the Runner target's Debug
# configuration, which runs the development-host case table; and without it, optimised, as Release
# and Profile, which checks the same start map gives no exemption. The release binary must not
# contain the development-host marker: the exemption code is not compiled into it at all.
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
VECTORS="$APP/test/platform/downloads/fixtures/transfer_security_vectors.json"
MARKER="golpo-dev-hosts-enabled-d9-4f2c81"

sources=(
  "$SRC/TransferRules.swift" "$SRC/TransferSpec.swift" "$SRC/TransferJournal.swift"
  "$SRC/TransferLog.swift" "$SRC/PreResolution.swift" "$SRC/HopAudit.swift" "$SRC/ResponseRules.swift"
  "$SRC/AddressExemption.swift" "$SRC/DevHostExemption.swift"
  "$HERE/JournalNeverUrl.swift" "$HERE/TransferLogNeverUrl.swift" "$HERE/DevHostChecks.swift" "$HERE/main.swift"
)

swiftc -swift-version 5 -D DEBUG -o "$OUT/transfer-rules-debug" "${sources[@]}"
swiftc -swift-version 5 -O -o "$OUT/transfer-rules-release" "${sources[@]}"

"$OUT/transfer-rules-debug" "$VECTORS"
"$OUT/transfer-rules-release" "$VECTORS"

# Negative control first: the detector finds the marker in the DEBUG binary.
if ! LC_ALL=C grep -aq "$MARKER" "$OUT/transfer-rules-debug"; then
  echo "transfer rules: FAIL (control: the DEBUG binary should hold the development-host marker)"
  exit 1
fi
if LC_ALL=C grep -aq "$MARKER" "$OUT/transfer-rules-release"; then
  echo "transfer rules: FAIL (the release compile holds the development-host marker)"
  exit 1
fi
echo "release compile holds no development-host code: PASS"
