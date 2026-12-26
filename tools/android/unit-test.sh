#!/usr/bin/env bash
# Kotlin unit tests of the Android app for BOTH build flavours (`gradlew :app:testStoreDebugUnitTest
# :app:testOpenDebugUnitTest`, add-open-distribution task 1.3), one suite of `make check`
# (tools/test.sh). Owner decision 2026-12-23: they run when an Android SDK and a JDK are present and
# are skipped with ONE printed notice otherwise (exit 0; the hosted CI container has neither).
# Present: runs Gradle once for both flavours (--continue, so a failure in one still runs the other),
# reads each flavour's JUnit XML reports, prints the count per flavour, the failures and the names of
# failed tests; exits non-zero on any failure, on a Gradle failure and when ZERO tests ran in either.
# Gradle choices (gates run several at once on one machine):
#  - --no-daemon: no daemon (8 GB heap, project jvmargs) is left behind to outlive the gate.
#  - --offline only when the dependency cache is warm (~/.gradle/caches/modules-2); if that run
#    fails before any test report exists, one retry online, so a first run never fails for lack of it.
#  - the project's .gradle and build/ are per worktree; the shared ~/.gradle is Gradle's own
#    lock-protected cache.
# Overrides (tests): GOLPO_ANDROID_DIR (the Gradle project), GOLPO_TEST_RESULTS (the test-results
# directory holding one folder per Gradle test task), GOLPO_GRADLE_HOME (default ~/.gradle).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../lib/toolchain.sh"

ANDROID_DIR="${GOLPO_ANDROID_DIR:-$REPO_ROOT/app/android}"
GRADLE_HOME_DIR="${GOLPO_GRADLE_HOME:-$HOME/.gradle}"
# The project redirects build output to app/build (app/android/build.gradle.kts).
RESULTS_ROOT="${GOLPO_TEST_RESULTS:-$ANDROID_DIR/../build/app/test-results}"
FLAVOURS=(store open)
task_of() { case "$1" in store) echo testStoreDebugUnitTest ;; open) echo testOpenDebugUnitTest ;; esac; }
TASKS=()
for f in "${FLAVOURS[@]}"; do TASKS+=(":app:$(task_of "$f")"); done
any_report() {
  local f
  for f in "${FLAVOURS[@]}"; do compgen -G "$RESULTS_ROOT/$(task_of "$f")/*.xml" >/dev/null && return 0; done
  return 1
}
LABEL="android unit tests (gradle)"

skip() { echo "$LABEL: SKIPPED ($1)"; exit 0; }

# SDK: the same lookup as the build (tools/android/env.sh, SDK-only mode), in a subshell because
# env.sh exits when the SDK is missing.
# shellcheck disable=SC1091 # resolved at runtime
if ! (GOLPO_ANDROID_SDK_ONLY=1 source "$SCRIPT_DIR/env.sh") >/dev/null 2>&1; then
  skip "no Android SDK found; set ANDROID_HOME or install it at ~/Library/Android/sdk or ~/Android/Sdk to run the Kotlin tests"
fi
if [[ -z "${JAVA_HOME:-}" ]] && ! command -v java >/dev/null 2>&1; then
  skip "no JDK found; install JDK 17 or set JAVA_HOME to run the Kotlin tests"
fi
# shellcheck disable=SC1091 # resolved at runtime
GOLPO_ANDROID_SDK_ONLY=1 source "$SCRIPT_DIR/env.sh"

# What a clean worktree lacks: local.properties (flutter.sdk, from pub get) and gradlew (git-ignored;
# and gradle-wrapper.jar (both git-ignored; Flutter injects them from its cache). Do the minimum for each.
if ! grep -qs '^flutter\.sdk=' "$ANDROID_DIR/local.properties"; then
  echo "$LABEL: generating local.properties (flutter pub get)"
  (cd "$REPO_ROOT/app" && flutter_cmd pub get >/dev/null)
fi
if [[ ! -x "$ANDROID_DIR/gradlew" || ! -f "$ANDROID_DIR/gradle/wrapper/gradle-wrapper.jar" ]]; then
  flutter_sdk="$(sed -n 's/^flutter\.sdk=//p' "$ANDROID_DIR/local.properties" | head -1)"
  wrapper="$flutter_sdk/bin/cache/artifacts/gradle_wrapper"
  if [[ -n "$flutter_sdk" && -f "$wrapper/gradlew" && -f "$wrapper/gradle/wrapper/gradle-wrapper.jar" ]]; then
    mkdir -p "$ANDROID_DIR/gradle/wrapper"
    cp "$wrapper/gradlew" "$ANDROID_DIR/gradlew"
    cp "$wrapper/gradle/wrapper/gradle-wrapper.jar" "$ANDROID_DIR/gradle/wrapper/gradle-wrapper.jar"
    chmod +x "$ANDROID_DIR/gradlew"
  else
    echo "$LABEL: FAIL (no gradlew in $ANDROID_DIR and none in the Flutter cache; run 'flutter precache --android')" >&2
    exit 1
  fi
fi

run_gradle() {
  local f
  for f in "${FLAVOURS[@]}"; do rm -rf "${RESULTS_ROOT:?}/$(task_of "$f")"; done
  (cd "$ANDROID_DIR" && ./gradlew --no-daemon --console=plain -q --continue "$@" "${TASKS[@]}")
}

gradle_status=0
if [[ -d "$GRADLE_HOME_DIR/caches/modules-2" ]]; then
  run_gradle --offline || gradle_status=$?
  if [[ "$gradle_status" -ne 0 ]] && ! any_report; then
    echo "$LABEL: offline run failed before any test ran; retrying online"
    gradle_status=0
    run_gradle || gradle_status=$?
  fi
else
  run_gradle || gradle_status=$?
fi

shopt -s nullglob
total=0 bad=0
for flavour in "${FLAVOURS[@]}"; do
  results="$RESULTS_ROOT/$(task_of "$flavour")"
  reports=("$results"/*.xml)
  if [[ "${#reports[@]}" -eq 0 ]]; then
    echo "$LABEL [$flavour]: FAIL (gradle exit $gradle_status and no JUnit reports under $results)"
    bad=1
    continue
  fi
  tests=0 failures=0 errors=0 skipped=0
  for report in "${reports[@]}"; do
    line="$(grep -m1 '<testsuite ' "$report")"
    attr() { sed -n "s/.* $1=\"\([0-9]*\)\".*/\1/p" <<<"$line"; }
    tests=$((tests + $(attr tests)))
    failures=$((failures + $(attr failures)))
    errors=$((errors + $(attr errors)))
    skipped=$((skipped + $(attr skipped)))
  done
  failed_names="$(awk '
    /<testcase / { match($0, /classname="[^"]*"/); c = substr($0, RSTART + 11, RLENGTH - 12)
                   match($0, / name="[^"]*"/); n = substr($0, RSTART + 7, RLENGTH - 8) }
    /<failure|<error/ { print "  FAILED: " c "." n }' "${reports[@]}")"
  echo "$LABEL [$flavour]: $tests tests, $failures failures, $errors errors, $skipped skipped"
  [[ -n "$failed_names" ]] && echo "$failed_names"
  if [[ "$tests" -eq 0 ]]; then
    echo "$LABEL [$flavour]: FAIL (zero tests ran)"
    bad=1
  elif [[ "$failures" -gt 0 || "$errors" -gt 0 ]]; then
    echo "$LABEL [$flavour]: FAIL"
    bad=1
  fi
  total=$((total + tests))
done
if [[ "$bad" -ne 0 || "$gradle_status" -ne 0 ]]; then
  echo "$LABEL: FAIL"
  exit 1
fi
echo "$LABEL: PASS ($total tests: ${FLAVOURS[*]})"
