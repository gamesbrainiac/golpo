#!/bin/sh
# Runs the mock store as plain Node (task REF-422): same sources and seed as the container, no podman, no
# image. Used by the GitHub Actions `mock-store` job and by
# developers without podman.
#
#   sh tools/mock-store/node.sh start   make mock-store-node       start in the background, wait for health
#   sh tools/mock-store/node.sh stop    make mock-store-node-stop  stop the process this script started
#   sh tools/mock-store/node.sh health                             does it still answer? if not, print its log and fail
#
# Start: makes sure the development PKI exists (pki/gen.sh, git-ignored output, an existing CA is kept),
# builds the plugin package (make mock-store-plugin), and runs the sources as they are (Node type stripping,
# no build step). Listens on https://127.0.0.1:8443; MOCK_STORE_BIND=0.0.0.0 listens on every
# interface instead, and still drops connections from other computers unless MOCK_STORE_ALLOW_NETWORK=1 (see the README:
# that exposes seed credentials to the local network).
# The process id is kept in build/mock-store-node.pid and the log in build/mock-store-node.log (git-ignored).
# Stop only signals the pid in that file, and only while that process still runs src/main.ts; never by name.
# Options (environment): MOCK_STORE_BIND (default 127.0.0.1), MOCK_STORE_PORT (default 8443),
# MOCK_STORE_WAIT_SECONDS (default 10), MOCK_STORE_SKIP_PLUGIN=1 (do not build the plugin package),
# MOCK_STORE_CONTROL_TOKEN (default: on 127.0.0.1 the BDD suite's development token, on any other address a random one
# that is neither printed nor logged), MOCK_STORE_RUN_DIR (default build/: where
# the process id and the log are kept).
set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/../.." && pwd)
PKI_DIR=$SCRIPT_DIR/pki
BUILD_DIR=${MOCK_STORE_RUN_DIR:-$REPO_ROOT/build}
PID_FILE=$BUILD_DIR/mock-store-node.pid
LOG_FILE=$BUILD_DIR/mock-store-node.log
BIND=${MOCK_STORE_BIND:-127.0.0.1}
PORT=${MOCK_STORE_PORT:-8443}
WAIT_SECONDS=${MOCK_STORE_WAIT_SECONDS:-10}
DEV_TOKEN=golpo-mock-store-control   # same development default as container.sh; override with MOCK_STORE_CONTROL_TOKEN

die() {
  echo "mock-store-node: $*" >&2
  exit 1
}

# True when $1 is a running process whose command line runs the mock store's src/main.ts. Reads /proc where it
# exists, because a slim Linux image (the hosted CI container) has no ps; falls back to ps (macOS).
is_ours() {
  [ -n "$1" ] || return 1
  if [ -r "/proc/$1/cmdline" ]; then
    cmd=$(tr '\0' ' ' <"/proc/$1/cmdline" 2>/dev/null) || return 1
  elif command -v ps >/dev/null 2>&1; then
    cmd=$(ps -p "$1" -o command= 2>/dev/null) || return 1
  else
    return 1
  fi
  case $cmd in *mock-store/src/main.ts*) true ;; *) false ;; esac
}

answers() {
  curl -fsS --max-time 2 --cacert "$PKI_DIR/ca.pem" --resolve "mock-store.golpo.test:$PORT:127.0.0.1" \
    "https://mock-store.golpo.test:$PORT/healthz" >/dev/null 2>&1
}

health() {
  if [ -f "$PID_FILE" ] && is_ours "$(cat "$PID_FILE")" && answers; then
    echo "mock-store-node: healthy"
    return 0
  fi
  echo "mock-store-node: not healthy; log follows" >&2
  cat "$LOG_FILE" >&2 || true
  die "the service did not answer"
}

stop() {
  [ -f "$PID_FILE" ] || { echo "mock-store-node: nothing to stop (no $PID_FILE)"; return 0; }
  pid=$(cat "$PID_FILE")
  if is_ours "$pid"; then
    kill "$pid"
    i=0
    while is_ours "$pid" && [ "$i" -lt 50 ]; do
      sleep 0.1
      i=$((i + 1))
    done
    is_ours "$pid" && die "process $pid did not stop within 5 seconds"
    echo "mock-store-node: stopped process $pid"
  else
    echo "mock-store-node: process $pid is not the mock store (already stopped); not touching it"
  fi
  rm -f "$PID_FILE"
}

start() {
  command -v node >/dev/null 2>&1 || die "node is not on PATH (Node 22.18 or newer is needed)"
  command -v openssl >/dev/null 2>&1 || die "openssl is not on PATH (pki/gen.sh needs it)"
  command -v curl >/dev/null 2>&1 || die "curl is not on PATH (the health check needs it)"
  [ -d /proc/self ] || command -v ps >/dev/null 2>&1 || die "neither /proc nor ps is available (needed to track the process)"
  if [ -f "$PID_FILE" ] && is_ours "$(cat "$PID_FILE")"; then
    die "already running as process $(cat "$PID_FILE"); stop it with make mock-store-node-stop"
  fi
  sh "$PKI_DIR/gen.sh" >/dev/null
  if [ "${MOCK_STORE_SKIP_PLUGIN:-}" != 1 ]; then
    sh "$SCRIPT_DIR/scripts/build-plugin.sh"
  fi
  mkdir -p "$BUILD_DIR"
  token=${MOCK_STORE_CONTROL_TOKEN:-}
  if [ -z "$token" ]; then
    case $BIND in
      127.0.0.1) token=$DEV_TOKEN ;;
      *) token=$(openssl rand -hex 32) || die "openssl made no control token" ;;
    esac
  fi
  echo "mock-store-node: starting on https://$BIND:$PORT (log: $LOG_FILE)"
  MOCK_STORE_HOST=$BIND MOCK_STORE_PORT=$PORT \
    MOCK_STORE_CONTROL_TOKEN=$token \
    node "$SCRIPT_DIR/src/main.ts" >"$LOG_FILE" 2>&1 </dev/null &
  echo $! >"$PID_FILE"
  pid=$(cat "$PID_FILE")
  i=0
  while [ "$i" -lt $((WAIT_SECONDS * 2)) ]; do
    if answers; then
      echo "mock-store-node: healthy (process $pid); stop it with make mock-store-node-stop"
      return 0
    fi
    is_ours "$pid" || break
    sleep 0.5
    i=$((i + 1))
  done
  echo "mock-store-node: not healthy after ${WAIT_SECONDS}s; log follows" >&2
  cat "$LOG_FILE" >&2 || true
  is_ours "$pid" && kill "$pid" 2>/dev/null || true
  rm -f "$PID_FILE"
  die "the service did not answer"
}

case ${1:-} in
  start) start ;;
  stop) stop ;;
  health) health ;;
  *) die "usage: $0 start|stop|health" ;;
esac
