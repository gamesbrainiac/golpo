#!/usr/bin/env bash
# `make test-ios-rules`, second part: compiles the Foundation-only files of the download Live
# Activity (state, words, availability decision) with the checks in main.swift for the Mac and runs
# them. No simulator, no Xcode project, no signing. macOS with swiftc only (exit 10 elsewhere).
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]] || ! command -v swiftc >/dev/null 2>&1; then
  echo "error: needs macOS with swiftc (Xcode or the command line tools); nothing was run" >&2
  exit 10
fi

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS="$(cd "$HERE/../.." && pwd)"
OUT="$(mktemp -d "${TMPDIR:-/tmp}/golpo-live-activity.XXXXXX")"
trap 'rm -rf "$OUT"' EXIT

swiftc -swift-version 5 -o "$OUT/live-activity" \
  "$IOS/GolpoDownloadsActivity/Shared/DownloadActivityState.swift" \
  "$IOS/GolpoDownloadsActivity/Shared/DownloadActivityCommand.swift" \
  "$IOS/GolpoDownloadsActivity/DownloadActivityText.swift" \
  "$IOS/GolpoDownloadsActivity/DownloadActivityPresentation.swift" \
  "$IOS/Runner/Downloads/LiveActivityAvailability.swift" \
  "$IOS/Runner/Downloads/LiveActivityCall.swift" \
  "$HERE/main.swift"
"$OUT/live-activity"
