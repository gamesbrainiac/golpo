#!/bin/sh
# Runs the fake range server in a podman container (task SRD-301). Podman only.
#
#   sh tools/fake-range-server/container.sh up     build, then podman run detached on http://127.0.0.1:8080
#   sh tools/fake-range-server/container.sh down   remove the container; succeeds when none runs
#
# The port is published on 127.0.0.1 only (FAKE_RANGE_PORT, default 8080). Never starts a podman machine.
# Not part of `make check`: it needs podman and a running machine, which CI and some laptops lack.
set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/../.." && pwd)
NAME=golpo-fake-range-server
IMAGE=localhost/golpo-fake-range-server:latest
PORT=${FAKE_RANGE_PORT:-8080}
HEALTH_URL=http://127.0.0.1:$PORT/healthz
WAIT_SECONDS=${FAKE_RANGE_WAIT_SECONDS:-10}

die() {
  echo "fake-range-server: $*" >&2
  exit 1
}

need_podman() {
  command -v podman >/dev/null 2>&1 ||
    die "podman is not installed. Install it (on macOS: brew install podman), then run: podman machine init && podman machine start. This project runs containers with podman only."
  if ! podman info >/dev/null 2>&1; then
    die "podman cannot reach its machine. On macOS start it with: podman machine start (this target does not start or create one)."
  fi
}

up() {
  need_podman
  (cd "$REPO_ROOT" && podman build -f tools/fake-range-server/Containerfile -t "$IMAGE" tools/fake-range-server) ||
    die "podman build failed (see the output above)"
  if podman container exists "$NAME" 2>/dev/null; then
    echo "fake-range-server: removing the container $NAME from an earlier start"
    podman rm -f "$NAME" >/dev/null
  fi
  echo "fake-range-server: starting the container $NAME (127.0.0.1:$PORT only)"
  podman run -d --pull=never --name "$NAME" \
    -p "127.0.0.1:$PORT:8080" \
    --read-only --cap-drop=ALL --security-opt no-new-privileges \
    "$IMAGE" >/dev/null || die "podman run failed (see the output above)"
  i=0
  while [ "$i" -lt $((WAIT_SECONDS * 2)) ]; do
    if curl -fsS --max-time 2 "$HEALTH_URL" >/dev/null 2>&1; then
      echo "fake-range-server: healthy at $HEALTH_URL"
      return 0
    fi
    sleep 0.5
    i=$((i + 1))
  done
  podman logs "$NAME" >&2 2>&1 || true
  die "the server did not answer at $HEALTH_URL within ${WAIT_SECONDS}s; it is left running for inspection, stop it with make fake-range-server-down"
}

down() {
  need_podman
  if podman container exists "$NAME" 2>/dev/null; then
    podman rm -f "$NAME" >/dev/null
    echo "fake-range-server: removed the container $NAME"
  else
    echo "fake-range-server: nothing was running"
  fi
}

case "${1:-}" in
  up) up ;;
  down) down ;;
  *)
    echo "usage: container.sh up|down" >&2
    exit 2
    ;;
esac
