#!/bin/sh
# Runs the mock store in a podman container (task REF-403). Podman only: never docker.
#
#   sh tools/mock-store/container.sh up     podman run, detached, https://127.0.0.1:8443 (make mock-store-up)
#   sh tools/mock-store/container.sh kube   podman kube play --replace, same address (make mock-store-kube)
#   sh tools/mock-store/container.sh down   removes the container or pod that is running (make mock-store-down)
#
# Both start modes build the image first (podman build -f tools/mock-store/Containerfile) and publish
# 127.0.0.1:8443 only. The development PKI (tools/mock-store/pki) is generated when needed, and its
# server certificate and key are mounted read-only; no key is baked into the image.
# The health wait is MOCK_STORE_WAIT_SECONDS (default 10, the spec's bound). Never starts a podman machine.
set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/../.." && pwd)
PKI_DIR=$SCRIPT_DIR/pki
NAME=golpo-mock-store          # container name (run) and pod name (kube)
IMAGE=localhost/golpo-mock-store:latest
CONTROL_TOKEN=golpo-mock-store-control   # the BDD suite's default admin token (tools/test/support/mock-store.js)
HEALTH_URL=https://localhost:8443/healthz   # by name: the certificate holds no IP addresses
CA_FILE=$PKI_DIR/ca.pem
KUBE_FILE=$SCRIPT_DIR/mock-store.kube.yaml
WAIT_SECONDS=${MOCK_STORE_WAIT_SECONDS:-10}

die() {
  echo "mock-store: $*" >&2
  exit 1
}

# Fails with a clear message when podman is missing or its machine is not running. Does not start one.
need_podman() {
  command -v podman >/dev/null 2>&1 ||
    die "podman is not installed. Install it (on macOS: brew install podman), then run: podman machine init && podman machine start. This project runs containers with podman only."
  if ! podman info >/dev/null 2>&1; then
    die "podman cannot reach its machine. On macOS start it with: podman machine start (this target does not start or create one)."
  fi
}

# Removes whatever a previous start left (container or pod), so starting again never collides on port 8443.
remove_running() {
  if podman container exists "$NAME" 2>/dev/null; then
    echo "mock-store: removing the container $NAME from an earlier start"
    podman rm -f "$NAME" >/dev/null
  fi
  if podman pod exists "$NAME" 2>/dev/null; then
    echo "mock-store: removing the pod $NAME from an earlier start"
    podman pod rm -f "$NAME" >/dev/null
  fi
}

ensure_pki() {
  sh "$PKI_DIR/gen.sh"
  for f in ca.pem server.pem server.key; do
    [ -f "$PKI_DIR/$f" ] || die "$PKI_DIR/$f is missing after pki/gen.sh"
  done
}

build_image() {
  # The image carries the development-signed reference plugin package, rebuilt from the plugin source every time.
  sh "$SCRIPT_DIR/scripts/build-plugin.sh" || die "building the reference plugin package failed (npm --prefix plugins/org.golpo.mockstore ci first?)"
  (cd "$REPO_ROOT" && podman build -f tools/mock-store/Containerfile -t "$IMAGE" tools/mock-store) ||
    die "podman build failed (see the output above)"
}

# Polls the health endpoint over TLS with the development CA until it answers or the wait runs out.
wait_healthy() {
  i=0
  while [ "$i" -lt $((WAIT_SECONDS * 2)) ]; do
    if curl -fsS --max-time 2 --cacert "$CA_FILE" "$HEALTH_URL" >/dev/null 2>&1; then
      echo "mock-store: healthy at $HEALTH_URL"
      return 0
    fi
    sleep 0.5
    i=$((i + 1))
  done
  echo "mock-store: not healthy at $HEALTH_URL after ${WAIT_SECONDS}s. podman logs of the service:" >&2
  if podman container exists "$NAME" 2>/dev/null; then
    podman logs "$NAME" >&2 2>&1 || true
  else
    podman logs "$NAME-$NAME" >&2 2>&1 || true
  fi
  die "the service did not answer; it is left running for inspection, stop it with make mock-store-down"
}

up() {
  need_podman
  ensure_pki
  build_image
  remove_running
  echo "mock-store: starting the container $NAME (127.0.0.1:8443 only)"
  podman run -d --pull=never --name "$NAME" \
    -p 127.0.0.1:8443:8443 \
    -v "$PKI_DIR/server.pem:/etc/golpo-mock-store/tls/server.pem:ro" \
    -v "$PKI_DIR/server.key:/etc/golpo-mock-store/tls/server.key:ro" \
    -e MOCK_STORE_TLS_CERT=/etc/golpo-mock-store/tls/server.pem \
    -e MOCK_STORE_TLS_KEY=/etc/golpo-mock-store/tls/server.key \
    -e "MOCK_STORE_CONTROL_TOKEN=$CONTROL_TOKEN" \
    --read-only --cap-drop=ALL --security-opt no-new-privileges \
    "$IMAGE" >/dev/null || die "podman run failed (see the output above)"
  wait_healthy
}

kube() {
  need_podman
  ensure_pki
  build_image
  remove_running
  echo "mock-store: podman kube play $KUBE_FILE (127.0.0.1:8443 only)"
  # podman kube play resolves hostPath relative to the filesystem root, so the template's relative
  # PKI paths are made absolute on the way in (from stdin; nothing rendered to disk).
  sed "s#\./tools/mock-store/pki/#$REPO_ROOT/tools/mock-store/pki/#" "$KUBE_FILE" |
    podman kube play --replace - || die "podman kube play failed (see the output above)"
  wait_healthy
}

down() {
  need_podman
  stopped=0
  if podman container exists "$NAME" 2>/dev/null; then
    podman rm -f "$NAME" >/dev/null
    echo "mock-store: stopped and removed the container $NAME"
    stopped=1
  fi
  if podman pod exists "$NAME" 2>/dev/null; then
    podman pod rm -f "$NAME" >/dev/null
    echo "mock-store: stopped and removed the pod $NAME"
    stopped=1
  fi
  [ "$stopped" -eq 1 ] || echo "mock-store: nothing to stop"
}

case ${1:-} in
  up) up ;;
  kube) kube ;;
  down) down ;;
  *) die "usage: $0 up|kube|down" ;;
esac
