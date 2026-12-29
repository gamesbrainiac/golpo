#!/bin/sh
# Runs the development DNS responder (task REF-421): plain Node, no podman, no dependency.
#
#   sh tools/mock-store/dns/dns.sh start   make mock-store-dns       start in the background, wait until it answers
#   sh tools/mock-store/dns/dns.sh stop    make mock-store-dns-stop  stop the process this script started
#
# Options (environment): MOCK_STORE_DNS_ADDRESS (default 10.0.2.2; loopback or private IPv4 only),
# MOCK_STORE_DNS_BIND (default 0.0.0.0: on macOS an ordinary process may bind port 53 only on every interface),
# MOCK_STORE_DNS_PORT (default 53), MOCK_STORE_WAIT_SECONDS (default 10), MOCK_STORE_ALLOW_NETWORK=1 (answer other
# computers too; without it only this one), MOCK_STORE_RUN_DIR (default build/).
# Pid in build/mock-store-dns.pid, log in build/mock-store-dns.log. Stop signals only that pid, and only while
# it still runs dns/main.ts. Never uses sudo and never kills by name.
set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/../../.." && pwd)
BUILD_DIR=${MOCK_STORE_RUN_DIR:-$REPO_ROOT/build}
PID_FILE=$BUILD_DIR/mock-store-dns.pid
LOG_FILE=$BUILD_DIR/mock-store-dns.log
BIND=${MOCK_STORE_DNS_BIND:-0.0.0.0}
PORT=${MOCK_STORE_DNS_PORT:-53}
WAIT_SECONDS=${MOCK_STORE_WAIT_SECONDS:-10}

die() {
  echo "mock-store-dns: $*" >&2
  exit 1
}

is_ours() {
  [ -n "$1" ] && cmd=$(ps -p "$1" -o command= 2>/dev/null) && case $cmd in *mock-store/dns/main.ts*) true ;; *) false ;; esac
}

stop() {
  [ -f "$PID_FILE" ] || { echo "mock-store-dns: nothing to stop (no $PID_FILE)"; return 0; }
  pid=$(cat "$PID_FILE")
  if is_ours "$pid"; then
    kill "$pid"
    i=0
    while is_ours "$pid" && [ "$i" -lt 50 ]; do
      sleep 0.1
      i=$((i + 1))
    done
    is_ours "$pid" && die "process $pid did not stop within 5 seconds"
    echo "mock-store-dns: stopped process $pid"
  else
    echo "mock-store-dns: process $pid is not the responder (already stopped); not touching it"
  fi
  rm -f "$PID_FILE"
}

start() {
  command -v node >/dev/null 2>&1 || die "node is not on PATH (Node 22.18 or newer is needed)"
  if [ -f "$PID_FILE" ] && is_ours "$(cat "$PID_FILE")"; then
    die "already running as process $(cat "$PID_FILE"); stop it with make mock-store-dns-stop"
  fi
  mkdir -p "$BUILD_DIR"
  echo "mock-store-dns: starting on udp $BIND:$PORT (log: $LOG_FILE)"
  MOCK_STORE_DNS_BIND=$BIND MOCK_STORE_DNS_PORT=$PORT \
    node "$SCRIPT_DIR/main.ts" >"$LOG_FILE" 2>&1 </dev/null &
  echo $! >"$PID_FILE"
  pid=$(cat "$PID_FILE")
  probe_host=$BIND
  [ "$BIND" = 0.0.0.0 ] && probe_host=127.0.0.1
  i=0
  while [ "$i" -lt $((WAIT_SECONDS * 2)) ]; do
    if node "$SCRIPT_DIR/probe.ts" "$probe_host" "$PORT" >/dev/null 2>&1; then
      echo "mock-store-dns: answering (process $pid); stop it with make mock-store-dns-stop"
      return 0
    fi
    is_ours "$pid" || break
    sleep 0.5
    i=$((i + 1))
  done
  echo "mock-store-dns: not answering after ${WAIT_SECONDS}s; log follows" >&2
  cat "$LOG_FILE" >&2 || true
  is_ours "$pid" && kill "$pid" 2>/dev/null || true
  rm -f "$PID_FILE"
  die "the responder did not answer"
}

case ${1:-} in
  start) start ;;
  stop) stop ;;
  *) die "usage: $0 start|stop" ;;
esac
