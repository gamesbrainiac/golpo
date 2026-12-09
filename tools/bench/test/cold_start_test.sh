#!/usr/bin/env bash
# Tests tools/bench/cold-start.sh against a fake adb; no device or build needed.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BENCH="$HERE/../cold-start.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/sdk/platform-tools"
# FAKE_ADB_TIMES is a space separated list of TotalTime values, handed out one
# per `am start -W` call (the first is the discarded warm-up run).
cat > "$TMP/sdk/platform-tools/adb" <<'FAKE'
#!/usr/bin/env bash
echo "$*" >> "$FAKE_ADB_LOG"
args=("$@")
if [[ "${args[0]:-}" == "-s" ]]; then args=("${args[@]:2}"); fi
case "${args[0]:-}" in
  devices) printf 'List of devices attached\n%b' "${FAKE_ADB_DEVICES:-}" ;;
  install) echo "Success" ;;
  shell)
    case "${args[1]:-}" in
      am)
        if [[ "${args[2]:-}" == "start" ]]; then
          read -r -a times <<< "$FAKE_ADB_TIMES"
          n="$(cat "$FAKE_ADB_COUNT" 2>/dev/null || echo 0)"
          echo $((n + 1)) > "$FAKE_ADB_COUNT"
          printf 'Starting: Intent { cmp=me.nafiulis.golpo/.MainActivity }\r\nStatus: ok\r\nLaunchState: COLD\r\nTotalTime: %s\r\nWaitTime: %s\r\nComplete\r\n' "${times[n]}" "$((times[n] + 20))"
        fi ;;
      getprop) echo "SM-X700" ;;
    esac ;;
esac
FAKE
chmod +x "$TMP/sdk/platform-tools/adb"
: > "$TMP/app-profile.apk"

export ANDROID_HOME="$TMP/sdk" GOLPO_SKIP_BUILD=1 GOLPO_APK="$TMP/app-profile.apk" GOLPO_BENCH_SETTLE=0
export FAKE_ADB_LOG="$TMP/adb.log" FAKE_ADB_COUNT="$TMP/count"
unset ANDROID_SERIAL || true

fail=0
# run <name> <devices> <times> <expected-exit> <expected-output-substring> [bench args...]
run() {
  local name="$1" devices="$2" times="$3" want="$4" msg="$5" code=0 out
  shift 5
  : > "$FAKE_ADB_LOG"
  rm -f "$FAKE_ADB_COUNT"
  out="$(FAKE_ADB_DEVICES="$devices" FAKE_ADB_TIMES="$times" "$BENCH" "$@" 2>&1)" || code=$?
  if [[ "$code" -ne "$want" || "$out" != *"$msg"* ]]; then
    echo "FAIL $name: exit $code (want $want), output: $out"
    fail=1
  else
    echo "ok   $name"
  fi
  LAST_OUT="$out"
}

DEV="R52W\tdevice\n"

run "no device" "" "" 1 "no device attached"
[[ "$(grep -c install "$FAKE_ADB_LOG")" == 0 ]] || { echo "FAIL: installed with no device"; fail=1; }
run "unauthorised" "ABC123\tunauthorized\n" "" 1 "accept the 'Allow USB debugging' prompt on the tablet"
run "two devices" "AAA\tdevice\nBBB\tdevice\n" "" 1 "ANDROID_SERIAL"

# Warm-up 9000 is dropped; the five measured runs are 1500 1700 1600 1900 1800.
run "within budget" "$DEV" "9000 1500 1700 1600 1900 1800" 0 "median 1700 ms, max 1900 ms"
[[ "$LAST_OUT" == *"run 1: TotalTime 1500 ms, WaitTime 1520 ms"* ]] || { echo "FAIL: per-run line"; fail=1; }
[[ "$LAST_OUT" != *9000* ]] || { echo "FAIL: warm-up run was reported"; fail=1; }
grep -qx -- "-s R52W shell am start -W -n me.nafiulis.golpo/.MainActivity" "$FAKE_ADB_LOG" || { echo "FAIL: start args"; fail=1; }
grep -qx -- "-s R52W shell am force-stop me.nafiulis.golpo" "$FAKE_ADB_LOG" || { echo "FAIL: force-stop args"; fail=1; }
grep -qx -- "-s R52W install -r $TMP/app-profile.apk" "$FAKE_ADB_LOG" || { echo "FAIL: install args"; fail=1; }
[[ "$(grep -c 'am start' "$FAKE_ADB_LOG")" == 6 ]] || { echo "FAIL: expected 1 warm-up + 5 runs"; fail=1; }

run "over budget" "$DEV" "100 2500 2600 2700 2800 2900" 1 "exceeds the 2000 ms budget"
run "custom budget" "$DEV" "100 2500 2600 2700 2800 2900" 0 "within the 3000 ms budget" --budget-ms 3000
run "even run count uses the mean of the middle two" "$DEV" "0 1000 2000 3000 4000" 0 "median 2500 ms, max 4000 ms" --runs 4 --budget-ms 5000
run "bad --runs" "$DEV" "" 2 "--runs needs a positive integer" --runs zero

exit "$fail"
