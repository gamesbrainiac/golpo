#!/usr/bin/env bash
# Tests tools/android/unit-test.sh (the Kotlin unit-test suite of `make check`) with a fake gradlew:
# no SDK -> one SKIPPED line and exit 0; no JDK -> same; reports with failures -> non-zero and the
# failed test names; zero tests -> non-zero; success -> the count per flavour; a failure in the open
# flavour only -> non-zero and named; the Gradle flags and the two flavoured tasks.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail=0
bad() { echo "unit test script test: FAIL: $*" >&2; fail=1; }

# A PATH with the tools the script needs and (optionally) a fake java.
mkdir -p "$TMP/bin-nojava" "$TMP/bin"
for t in bash sed grep awk dirname rm cp mkdir chmod head cat; do
  p="$(command -v "$t")"; ln -s "$p" "$TMP/bin-nojava/$t"; ln -s "$p" "$TMP/bin/$t"
done
printf '#!/bin/sh\nexit 0\n' > "$TMP/bin/java"; chmod +x "$TMP/bin/java"

ANDROID="$TMP/android"; RESULTS="$TMP/results"; SDK="$TMP/sdk"; GH="$TMP/gradle-home"
mkdir -p "$ANDROID" "$SDK" "$GH/caches/modules-2"
echo "flutter.sdk=$TMP/flutter" > "$ANDROID/local.properties"
cat > "$ANDROID/gradlew" <<'FAKE'
#!/usr/bin/env bash
# One folder of reports per test task named on the command line (store and open flavour).
echo "$*" >> "$FAKE_LOG"
status=0
for arg in "$@"; do
  case "$arg" in :app:test*UnitTest) ;; *) continue ;; esac
  task="${arg#:app:}"; dir="$GOLPO_TEST_RESULTS/$task"; mode="$FAKE_MODE"
  # FAKE_MODE_OPEN overrides the mode for the open flavour only
  [[ "$task" == testOpenDebugUnitTest && -n "${FAKE_MODE_OPEN:-}" ]] && mode="$FAKE_MODE_OPEN"
  mkdir -p "$dir"
  case "$mode" in
    ok) echo '<testsuite name="a.B" tests="3" skipped="0" failures="0" errors="0"><testcase name="x" classname="a.B"/></testsuite>' > "$dir/TEST-a.B.xml"
        echo '<testsuite name="a.C" tests="2" skipped="1" failures="0" errors="0"></testsuite>' > "$dir/TEST-a.C.xml" ;;
    fail) printf '%s\n' '<testsuite name="a.B" tests="2" skipped="0" failures="1" errors="1">' \
        '<testcase name="good" classname="a.B"/>' \
        '<testcase name="bad one" classname="a.B"><failure message="m">trace</failure></testcase>' \
        '<testcase name="boom" classname="a.B"><error message="m">trace</error></testcase></testsuite>' > "$dir/TEST-a.B.xml"; status=1 ;;
    zero) echo '<testsuite name="a.B" tests="0" skipped="0" failures="0" errors="0"></testsuite>' > "$dir/TEST-a.B.xml" ;;
    nothing) rm -rf "$dir" ;;
  esac
done
exit "$status"
FAKE
chmod +x "$ANDROID/gradlew"; mkdir -p "$ANDROID/gradle/wrapper"; : > "$ANDROID/gradle/wrapper/gradle-wrapper.jar"
export FAKE_LOG="$TMP/log"

run() { # <expected-exit> <substring> <PATH> <mode> [extra env...]
  local want="$1" msg="$2" path="$3" mode="$4" code=0; shift 4
  : > "$FAKE_LOG"
  RUN_OUT="$(env -i PATH="$path" HOME="$TMP/nohome" GOLPO_ANDROID_DIR="$ANDROID" GOLPO_TEST_RESULTS="$RESULTS" \
    GOLPO_GRADLE_HOME="$GH" FAKE_LOG="$FAKE_LOG" FAKE_MODE="$mode" "$@" \
    bash "$ROOT/tools/android/unit-test.sh" 2>&1)" || code=$?
  [[ "$code" -eq "$want" ]] || bad "exit $code, wanted $want ($mode): $RUN_OUT"
  [[ "$RUN_OUT" == *"$msg"* ]] || bad "output lacks '$msg': $RUN_OUT"
}

# SDK absent: exactly one SKIPPED line, exit 0, Gradle never called.
run 0 "SKIPPED (no Android SDK found" "$TMP/bin" ok ANDROID_HOME="$TMP/nope"
[[ "$(grep -c SKIPPED <<<"$RUN_OUT")" -eq 1 && "$(wc -l <<<"$RUN_OUT" | tr -d ' ')" -eq 1 ]] || bad "skip is not exactly one line: $RUN_OUT"
[[ ! -s "$FAKE_LOG" ]] || bad "gradle ran with no SDK"
# JDK absent
run 0 "SKIPPED (no JDK found" "$TMP/bin-nojava" ok ANDROID_HOME="$SDK"
[[ ! -s "$FAKE_LOG" ]] || bad "gradle ran with no JDK"
# success: count printed per flavour, flags
run 0 "[store]: 5 tests, 0 failures, 0 errors, 1 skipped" "$TMP/bin" ok ANDROID_HOME="$SDK"
[[ "$RUN_OUT" == *"[open]: 5 tests, 0 failures, 0 errors, 1 skipped"* ]] || bad "no open count: $RUN_OUT"
[[ "$RUN_OUT" == *"PASS (10 tests: store open)"* ]] || bad "no PASS line: $RUN_OUT"
grep -q -- "--no-daemon" "$FAKE_LOG" || bad "daemon not disabled"
grep -q -- "--offline" "$FAKE_LOG" || bad "warm cache but not offline"
grep -q -- ":app:testStoreDebugUnitTest :app:testOpenDebugUnitTest" "$FAKE_LOG" || bad "wrong tasks: $(cat "$FAKE_LOG")"
grep -q -- "--continue" "$FAKE_LOG" || bad "no --continue: a store failure would hide the open run"
grep -q -- ":app:testDebugUnitTest" "$FAKE_LOG" && bad "unflavoured task named"
# cold dependency cache: no --offline
rm -rf "$GH/caches/modules-2"
run 0 "PASS (10 tests: store open)" "$TMP/bin" ok ANDROID_HOME="$SDK"
grep -q -- "--offline" "$FAKE_LOG" && bad "offline with a cold cache"
mkdir -p "$GH/caches/modules-2"
# failures: non-zero and the names
run 1 "FAILED: a.B.bad one" "$TMP/bin" fail ANDROID_HOME="$SDK"
[[ "$RUN_OUT" == *"FAILED: a.B.boom"* ]] || bad "error test not named"
[[ "$RUN_OUT" == *"FAILED: a.B.good"* ]] && bad "passing test named as failed"
# a failure in the open flavour only: non-zero and named
run 1 "[open]: FAIL" "$TMP/bin" ok ANDROID_HOME="$SDK" FAKE_MODE_OPEN=fail
[[ "$RUN_OUT" == *"[store]: FAIL"* ]] && bad "store named as failing: $RUN_OUT"
# zero tests, also in one flavour only
run 1 "zero tests ran" "$TMP/bin" zero ANDROID_HOME="$SDK"
run 1 "[open]: FAIL (zero tests ran)" "$TMP/bin" ok ANDROID_HOME="$SDK" FAKE_MODE_OPEN=zero
# no reports at all
run 1 "no JUnit reports" "$TMP/bin" nothing ANDROID_HOME="$SDK"

[[ "$fail" -eq 0 ]] || exit 1
echo "unit test script test: PASS"
