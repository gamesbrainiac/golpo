#!/usr/bin/env bash
# Prints the iOS bundle ids and display names of both editions as Xcode resolves them from
# app/ios/Runner.xcodeproj (add-open-distribution task 1.5), one line per edition and target:
#   store app me.nafiulis.golpo Golpo
#   store extension me.nafiulis.golpo.LiveActivity Golpo
#   open app me.nafiulis.golpo.open Golpo Open
#   open extension me.nafiulis.golpo.open.LiveActivity Golpo Open
# macOS with Xcode only; it reads build settings and builds nothing. Exit 10 off macOS, 11 without Xcode,
# 1 when a setting is missing.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "error: needs macOS with Xcode (this host is $(uname -s))" >&2
  exit 10
fi
if ! command -v xcodebuild >/dev/null 2>&1 || ! xcodebuild -version >/dev/null 2>&1; then
  echo "error: Xcode is not installed or not selected" >&2
  exit 11
fi
setting() { # <target> <configuration> <setting>
  xcodebuild -project "$ROOT/app/ios/Runner.xcodeproj" -target "$1" -configuration "$2" -showBuildSettings 2>/dev/null |
    sed -n "s/^[[:space:]]*$3 = //p"
}
for edition in store open; do
  for pair in app:Runner extension:GolpoDownloadsActivity; do
    kind="${pair%%:*}" target="${pair#*:}"
    id="$(setting "$target" "Debug-$edition" PRODUCT_BUNDLE_IDENTIFIER)"
    name="$(setting "$target" "Debug-$edition" GOLPO_DISPLAY_NAME)"
    if [[ -z "$id" || -z "$name" ]]; then
      echo "error: no bundle id or display name for $edition $kind (configuration Debug-$edition)" >&2
      exit 1
    fi
    echo "$edition $kind $id $name"
  done
done
