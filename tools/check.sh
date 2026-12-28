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
#
# Gate queue (owner decision of 2026-12-25): on a developer machine at most
# GOLPO_GATE_SLOTS (default 2) full gates run at once; further ones wait their
# turn, printing a line a minute, because four or five overlapping gates each
# took twice as long as two. A slot is a lock directory holding the gate's pid;
# a slot whose owner is gone is taken over. Waiters hold a ticket and a freed
# slot goes to the longest waiter. The queue applies to the default
# steps only, never on CI (CI set).
#   GOLPO_GATE_PRIORITY=1  start at once without a slot (the lead gate)
#   GOLPO_GATE_QUEUE=0     never queue; =1 queue even with GOLPO_CHECK_STEPS set (tests)
#   GOLPO_GATE_QUEUE_DIR   where the slot directories live (default /tmp)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # sourced via SCRIPT_DIR, resolved at runtime
source "$SCRIPT_DIR/lib/toolchain.sh"
cd "$REPO_ROOT"
# Timing tests read this: strict budgets only when run alone, looser ones here.
export GOLPO_GATE=1

gate_slot=""
# shellcheck disable=SC2329 # invoked through the EXIT trap set in acquire_gate_slot
release_gate_slot() {
  if [[ -n "$gate_slot" ]]; then rm -rf "$gate_slot"; fi
  if [[ -n "${gate_ticket:-}" ]]; then rm -f "$gate_ticket"; fi
  gate_slot=""
}
gate_ticket=""
# True when an earlier waiter that is still alive is ahead of this gate, so a
# freed slot goes to whoever has waited longest (first come, first served).
earlier_waiter_exists() {
  local t tp
  for t in "$1"/*; do
    [[ -e "$t" ]] || continue
    [[ "$t" == "$gate_ticket" ]] && return 1
    tp="${t##*-}"
    if kill -0 "$tp" 2>/dev/null; then return 0; fi
    rm -f "$t"
  done
  return 1
}
acquire_gate_slot() {
  local slots="${GOLPO_GATE_SLOTS:-2}" dir="${GOLPO_GATE_QUEUE_DIR:-/tmp}" waited=0 i slot pid
  local tickets="$dir/golpo-gate-queue"
  mkdir -p "$tickets"
  # Tickets sort by arrival time (seconds, then nanoseconds where available), then pid.
  gate_ticket="$tickets/$(date +%s)-$(printf '%010d' "$(( $(date +%N 2>/dev/null | tr -dc 0-9 | cut -c1-9 | sed 's/^0*//;s/^$/0/') ))")-$$"
  : > "$gate_ticket"
  trap release_gate_slot EXIT
  while :; do
    if earlier_waiter_exists "$tickets"; then slots_to_try=0; else slots_to_try=$slots; fi
    for ((i = 1; i <= slots_to_try; i++)); do
      slot="$dir/golpo-gate-slot-$i.lock"
      if mkdir "$slot" 2>/dev/null; then
        echo "$$" > "$slot/pid"
        gate_slot="$slot"
        rm -f "$gate_ticket"
        gate_ticket=""
        if ((waited > 0)); then echo "gate queue: started after waiting ${waited}s"; fi
        return 0
      fi
      pid="$(cat "$slot/pid" 2>/dev/null || true)"
      if [[ -n "$pid" ]]; then
        if ! kill -0 "$pid" 2>/dev/null; then
          rm -rf "$slot"
          i=$((i - 1)) # try this slot again at once
        fi
      elif [[ -n "$(find "$slot" -maxdepth 0 -mmin +1 2>/dev/null)" ]]; then
        # A slot left without a pid for over a minute: its owner died while taking it.
        rm -rf "$slot"
        i=$((i - 1))
      fi
    done
    if ((waited % 60 == 0)); then echo "gate queue: waiting for one of $slots slots (${waited}s so far)"; fi
    sleep 5
    waited=$((waited + 5))
  done
}
queue_gate="${GOLPO_GATE_QUEUE:-}"
if [[ -z "$queue_gate" ]]; then
  if [[ -z "${GOLPO_CHECK_STEPS:-}" && -z "${CI:-}" ]]; then queue_gate=1; else queue_gate=0; fi
fi
if [[ "$queue_gate" == "1" && "${GOLPO_GATE_PRIORITY:-}" != "1" ]]; then acquire_gate_slot; fi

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
        node tools/trace/trace.mjs --root "$GOLPO_CHECK_ROOT" && node tools/trace/threat-trace.mjs --root "$GOLPO_CHECK_ROOT"
      else
        node tools/trace/trace.mjs && node tools/trace/threat-trace.mjs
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
