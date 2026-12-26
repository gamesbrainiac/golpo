#!/usr/bin/env bash
# Usage: without-extension.sh <built Runner.app> <output dir>
# Copies a built (simulator) app into <output dir> and removes the Live Activity extension from the
# copy, as a sideloading tool does. The original is not changed. Prints the copy's path and what is left
# in its PlugIns folder. For the extension-absent journey of docs/downloads-device-checklist.md
# (add-open-distribution task 3.7). macOS only; nothing is installed or run.
set -euo pipefail

APP="${1:-}"
OUT="${2:-}"
if [[ -z "$APP" || -z "$OUT" || ! -d "$APP" ]]; then
  echo "usage: without-extension.sh <built Runner.app> <output dir>" >&2
  exit 2
fi
if [[ ! -d "$APP/PlugIns/GolpoDownloadsActivity.appex" ]]; then
  echo "error: $APP has no PlugIns/GolpoDownloadsActivity.appex to remove" >&2
  exit 3
fi
mkdir -p "$OUT"
COPY="$OUT/$(basename "$APP")"
rm -rf "$COPY"
cp -R "$APP" "$COPY"
rm -rf "$COPY/PlugIns/GolpoDownloadsActivity.appex"
# An empty PlugIns folder is what some tools leave; a missing one is what others leave. Keep what they left.
if [[ -d "$COPY/PlugIns" && -z "$(ls -A "$COPY/PlugIns")" ]]; then rmdir "$COPY/PlugIns"; fi
if [[ -e "$COPY/PlugIns/GolpoDownloadsActivity.appex" ]]; then
  echo "error: the extension is still in the copy" >&2
  exit 4
fi
echo "$COPY"
echo "PlugIns: $(ls "$COPY/PlugIns" 2>/dev/null | tr '\n' ' ')(the extension is gone)"
