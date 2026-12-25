#!/usr/bin/env bash
# Checks that an APK has no HARD dependency on Google Play services (add-open-distribution task 2.11):
#   usage: check-play-services.sh <apk>       (aapt from the Android SDK build-tools reads the manifest)
# 1. every Play services library declared in app/android/app/build.gradle.kts (com.google.android.gms:,
#    com.google.firebase:, com.google.android.play:) is listed with its feature in
#    tools/android/play-services-dependencies.txt, and every listed one is declared;
# 2. the merged manifest has no <uses-library> of Google's shared libraries (com.google.android.gms,
#    com.google.android.maps) with required="true" (a required library stops the install on devices
#    without it) and no content provider of a Play services or Firebase class (providers run at
#    process start, before any check could say the services are missing);
# 3. it prints each Play services component the manifest does carry with the reason it is optional.
# Exit 0 = no hard dependency. Tests: GOLPO_MANIFEST_DUMP=<file> reads an `aapt dump xmltree` text
# instead of running aapt; GOLPO_GRADLE_FILE and GOLPO_DEPENDENCY_LIST override the two inputs.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
GRADLE_FILE="${GOLPO_GRADLE_FILE:-$ROOT/app/android/app/build.gradle.kts}"
LIST="${GOLPO_DEPENDENCY_LIST:-$HERE/play-services-dependencies.txt}"
fail=0
bad() { echo "check-play-services: FAIL: $*" >&2; fail=1; }

# 1. declared libraries against the list
declared="$(grep -vE '^[[:space:]]*//' "$GRADLE_FILE" | grep -oE '"(com\.google\.android\.gms|com\.google\.firebase|com\.google\.android\.play):[^:"]+' | tr -d '"' | sort -u || true)"
listed="$(grep -vE '^[[:space:]]*(#|$)' "$LIST" | sed -E 's/[[:space:]]*\|.*$//' | sort -u)"
while IFS= read -r lib; do
  [[ -z "$lib" ]] && continue
  grep -qx "$lib" <<<"$listed" || bad "$lib is declared in $GRADLE_FILE but not listed with its feature in $LIST"
done <<<"$declared"
while IFS= read -r lib; do
  [[ -z "$lib" ]] && continue
  grep -qx "$lib" <<<"$declared" || bad "$lib is listed in $LIST but not declared in $GRADLE_FILE"
done <<<"$listed"
while IFS= read -r line; do
  [[ "$line" =~ ^[^#|]+\|[[:space:]]*$ ]] && bad "listed library without a feature: $line"
done <"$LIST"

# 2. the manifest
if [[ -n "${GOLPO_MANIFEST_DUMP:-}" ]]; then
  dump="$(cat "$GOLPO_MANIFEST_DUMP")"
else
  APK="${1:-}"
  [[ -f "$APK" ]] || { echo "usage: check-play-services.sh <apk>" >&2; exit 2; }
  # shellcheck disable=SC1091 # resolved at runtime
  GOLPO_ANDROID_SDK_ONLY=1 source "$HERE/env.sh" || exit 1
  aapt="$(find "$ANDROID_HOME/build-tools" -name aapt -type f 2>/dev/null | sort | tail -1 || true)"
  [[ -n "$aapt" ]] || { echo "check-play-services: aapt not found in $ANDROID_HOME/build-tools" >&2; exit 1; }
  dump="$("$aapt" dump xmltree "$APK" AndroidManifest.xml)"
fi

report="$(awk '
  function flush() {
    if (elem == "uses-library" && (name ~ /^com\.google\.android\.(gms|maps)/)) {
      print "LIBRARY " name " " (required == "0" ? "optional" : "REQUIRED")
    }
    if (elem == "provider" && name ~ /^(com\.google\.android\.gms|com\.google\.firebase|com\.google\.android\.play)\./) print "PROVIDER " name
    if ((elem == "service" || elem == "receiver" || elem == "activity" || elem == "meta-data") && name ~ /^(com\.google\.android\.gms|com\.google\.firebase)\./) print "COMPONENT " elem " " name
    elem = ""; name = ""; required = "1"
  }
  /^ *E: / { flush(); elem = $2; required = "1"; next }
  /^ *A: / && elem != "" {
    if ($0 ~ /:name\(0x01010003\)=/) { v = $0; sub(/^[^=]*="/, "", v); sub(/".*$/, "", v); name = v }
    if ($0 ~ /:required\(0x0101028e\)=/) { v = $0; sub(/^.*=\(type 0x[0-9a-f]+\)0x/, "", v); sub(/[^0-9a-f].*$/, "", v); required = (v == "0") ? "0" : "1" }
  }
  END { flush() }
' <<<"$dump")"

while IFS= read -r row; do
  case "$row" in
    "LIBRARY "*REQUIRED) bad "the manifest requires ${row#LIBRARY }: devices without it cannot install the app" ;;
    "PROVIDER "*) bad "content provider ${row#PROVIDER } starts with the process, before any check for the services" ;;
    "") ;;
    *) echo "optional Play services entry: $row (Cast only: nothing reads it until CastAvailability said the services are usable)" ;;
  esac
done <<<"$report"

if [[ "$fail" -eq 0 ]]; then echo "check-play-services: OK, no hard dependency on Google Play services"; fi
exit "$fail"
