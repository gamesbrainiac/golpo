#!/usr/bin/env bash
# Runs every local gate in order: format, analyze, test, bdd, trace.
# Runs all steps even when one fails, prints one PASS/FAIL line per step and
# exits non-zero when any step failed. Works from any directory.
#
# Overrides (used by tests):
#   GOLPO_CHECK_STEPS  comma list of steps to run, in the order given
#                      (default: format,analyze,test,bdd,trace)
#   GOLPO_CHECK_ROOT   when set, the trace step runs
#                      node tools/trace/trace.mjs --root "$GOLPO_CHECK_ROOT"
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # sourced via SCRIPT_DIR, resolved at runtime
source "$SCRIPT_DIR/lib/toolchain.sh"
cd "$REPO_ROOT"
# Timing tests read this: strict budgets only when run alone, looser ones here.
export GOLPO_GATE=1

DEFAULT_STEPS="format,analyze,test,bdd,trace"
IFS=',' read -r -a steps <<< "${GOLPO_CHECK_STEPS:-$DEFAULT_STEPS}"

run_step() {
  case "$1" in
    format) tools/format.sh ;;
    analyze) tools/analyze.sh ;;
    test) tools/test.sh ;;
    bdd) node tools/bdd/run.mjs ;;
    trace)
      if [[ -n "${GOLPO_CHECK_ROOT:-}" ]]; then
        if [[ ! -d "$GOLPO_CHECK_ROOT" ]]; then
          echo "error: GOLPO_CHECK_ROOT is not a directory: $GOLPO_CHECK_ROOT" >&2
          return 2
        fi
        node tools/trace/trace.mjs --root "$GOLPO_CHECK_ROOT"
      else
        node tools/trace/trace.mjs
      fi
      ;;
    *)
      echo "error: unknown check step \"$1\"" >&2
      return 2
      ;;
  esac
}

results=()
status=0
for step in "${steps[@]}"; do
  if run_step "$step"; then
    results+=("PASS $step")
  else
    results+=("FAIL $step")
    status=1
  fi
done

echo
for line in "${results[@]}"; do
  echo "$line"
done
exit "$status"
