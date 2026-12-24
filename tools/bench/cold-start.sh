#!/usr/bin/env bash
# Cold-start benchmark: builds and installs the PROFILE APK on the one attached
# Android device, then cold starts the app repeatedly and reports the
# `am start -W` TotalTime (ms, launch to first frame drawn). Exits non-zero when
# the median exceeds the budget.
#
#   cold-start.sh [--runs N] [--budget-ms MS]
#
#   --runs N        measured runs after one discarded warm-up run (default 5)
#   --budget-ms MS  fail when the median TotalTime is above MS (default 2000)
#
# Why PROFILE mode and not debug: a debug build runs the Dart code in a JIT
# with assertions and no AOT, so its start is several times slower and says
# nothing about what users get. Profile is AOT-compiled like release but keeps
# the tooling hooks, so it is the closest measurable build to release.
#
# Test overrides: GOLPO_SKIP_BUILD=1 skips the build, GOLPO_APK sets the APK
# path, GOLPO_BENCH_SETTLE sets the seconds to wait after each force-stop
# (default 1).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../lib/toolchain.sh"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/versions.env"

RUNS=5
BUDGET_MS=2000

usage() {
  echo "usage: cold-start.sh [--runs N] [--budget-ms MS]" >&2
}

is_positive_int() {
  [[ "$1" =~ ^[1-9][0-9]*$ ]]
}

while (($# > 0)); do
  case "$1" in
    --runs)
      if [[ $# -lt 2 ]] || ! is_positive_int "$2"; then
        echo "error: --runs needs a positive integer" >&2
        usage
        exit 2
      fi
      RUNS="$2"
      shift 2
      ;;
    --budget-ms)
      if [[ $# -lt 2 ]] || ! is_positive_int "$2"; then
        echo "error: --budget-ms needs a positive integer" >&2
        usage
        exit 2
      fi
      BUDGET_MS="$2"
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown argument: $1" >&2
      usage
      exit 2
      ;;
  esac
done

# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../android/env.sh" || exit 1
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../android/device.sh"

require_one_device || exit 1

# The store flavour (the base application id $APP_ID; add-open-distribution D1): every build names
# its flavour, and the benchmark measures the one the stores ship.
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/lib/flavour.sh"
flavour_defines store
APK="${GOLPO_APK:-$REPO_ROOT/app/build/app/outputs/flutter-apk/app-store-profile.apk}"
if [[ "${GOLPO_SKIP_BUILD:-}" != "1" ]]; then
  echo "Building the profile APK (the first build can take several minutes)"
  (cd "$REPO_ROOT/app" && flutter_cmd build apk --profile --flavor store "${FLAVOUR_DEFINES[@]}")
fi
if [[ ! -f "$APK" ]]; then
  echo "error: profile APK not found at $APK" >&2
  exit 1
fi

echo "Installing on $DEVICE_SERIAL"
adb_cmd -s "$DEVICE_SERIAL" install -r "$APK" >/dev/null || {
  echo "error: adb install failed" >&2
  exit 1
}

ACTIVITY="$APP_ID/.MainActivity"
SETTLE="${GOLPO_BENCH_SETTLE:-1}"

# Prints "TotalTime WaitTime" for one cold start.
measure_once() {
  local out total wait_time
  adb_cmd -s "$DEVICE_SERIAL" shell am force-stop "$APP_ID" >/dev/null
  sleep "$SETTLE"
  out="$(adb_cmd -s "$DEVICE_SERIAL" shell am start -W -n "$ACTIVITY" | tr -d '\r')" || {
    echo "error: 'am start -W' failed for $ACTIVITY" >&2
    return 1
  }
  total="$(sed -n 's/^TotalTime:[[:space:]]*\([0-9][0-9]*\).*/\1/p' <<<"$out" | head -n 1)"
  wait_time="$(sed -n 's/^WaitTime:[[:space:]]*\([0-9][0-9]*\).*/\1/p' <<<"$out" | head -n 1)"
  if [[ -z "$total" ]]; then
    echo "error: no TotalTime in 'am start -W' output: $out" >&2
    return 1
  fi
  echo "$total ${wait_time:-?}"
}

echo "Warm-up run (discarded)"
measure_once >/dev/null || exit 1

totals=()
for ((i = 1; i <= RUNS; i++)); do
  read -r total wait_time < <(measure_once) || exit 1
  printf 'run %d: TotalTime %d ms, WaitTime %s ms\n' "$i" "$total" "$wait_time"
  totals+=("$total")
done

sorted=()
while IFS= read -r value; do sorted+=("$value"); done < <(printf '%s\n' "${totals[@]}" | sort -n)
count=${#sorted[@]}
if ((count % 2 == 1)); then
  median="${sorted[count / 2]}"
else
  median=$(((sorted[count / 2 - 1] + sorted[count / 2]) / 2))
fi
max="${sorted[count - 1]}"

model="$(adb_cmd -s "$DEVICE_SERIAL" shell getprop ro.product.model | tr -d '\r')"
echo "Device $model ($DEVICE_SERIAL), profile build, $RUNS runs"
echo "median ${median} ms, max ${max} ms, budget ${BUDGET_MS} ms"
if ((median > BUDGET_MS)); then
  echo "FAIL: median cold start ${median} ms exceeds the ${BUDGET_MS} ms budget" >&2
  exit 1
fi
echo "OK: median cold start ${median} ms is within the ${BUDGET_MS} ms budget"
