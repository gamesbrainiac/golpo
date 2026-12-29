#!/usr/bin/env bash
# FLAVOUR_DEFINES is set here and read by the sourcing script.
# shellcheck disable=SC2034
# Build flavours (add-open-distribution design D1, task 1.3). Sourced by every build script; the one
# place that knows the two flavours and the defines each one passes, so no build can name a flavour
# without its agreeing defines (app/lib/flavour/flavour.dart refuses a mismatch at compile time).
#
#   flavour_require <name> <make target prefix>   exits 2 with the list of valid flavours when <name>
#                                                 is empty or unknown
#   flavour_defines <name>                        fills the array FLAVOUR_DEFINES
#
# Needs tools/versions.env sourced first (RELEASES_REPO).

GOLPO_FLAVOURS=(store open)

flavour_require() {
  local name="${1:-}" target="${2:-build-<platform>}" f
  if [[ -z "$name" ]]; then
    echo "error: no build flavour named; valid flavours: store, open (for example: make ${target}-store or make ${target}-open)" >&2
    exit 2
  fi
  for f in "${GOLPO_FLAVOURS[@]}"; do
    [[ "$name" == "$f" ]] && return 0
  done
  echo "error: unknown build flavour \"$name\"; valid flavours: store, open (make ${target}-store or make ${target}-open)" >&2
  exit 2
}

flavour_defines() {
  case "$1" in
    store)
      FLAVOUR_DEFINES=(
        "--dart-define=GOLPO_FLAVOUR=store"
      )
      ;;
    open)
      if [[ -z "${RELEASES_REPO:-}" ]]; then
        echo "error: RELEASES_REPO missing from tools/versions.env" >&2
        exit 1
      fi
      FLAVOUR_DEFINES=(
        "--dart-define=GOLPO_FLAVOUR=open"
        "--dart-define=GOLPO_RELEASES_REPO=$RELEASES_REPO"
      )
      ;;
    *)
      flavour_require "$1"
      ;;
  esac
}

# The debug APK path (relative to the repository) and the application id of a flavour.
flavour_apk_debug_path() {
  case "$1" in store) echo "$APK_DEBUG_PATH_STORE" ;; open) echo "$APK_DEBUG_PATH_OPEN" ;; esac
}
# The same file of another build mode: Flutter names it after the mode (app-open-debug.apk, app-open-profile.apk).
flavour_apk_path() {
  local debug
  debug="$(flavour_apk_debug_path "$1")"
  echo "${debug%-debug.apk}-$2.apk"
}
flavour_app_id() {
  case "$1" in store) echo "$APP_ID" ;; open) echo "$APP_ID_OPEN" ;; esac
}
# The iOS display name of a flavour (CFBundleDisplayName; app/ios/Flutter/Store.xcconfig and Open.xcconfig).
flavour_ios_display_name() {
  case "$1" in store) echo "Golpo" ;; open) echo "Golpo Open" ;; esac
}
