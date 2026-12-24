#!/bin/sh
# Conformance of the reference plugin against the LIVE mock store (task REF-514): starts the store as plain Node
# (make mock-store-node), runs `golpo-plugin test --conformance --live` for the search, source and account
# capabilities, and stops the store again, also when the run fails. The store log stays in
# build/mock-store-node.log and is printed when the run fails (CI stores it with store_artifacts).
#
#   sh tools/mock-store/conformance.sh        make mock-store-conformance
#
# Needs what `make mock-store-node` needs plus `npm --prefix plugins/org.golpo.mockstore ci` and
# `npm --prefix packages/plugin_sdk ci` (the SDK's dist is rebuilt here on every run). The plugin's
# requests keep the app's rules (https, allowlist, port 443 in the URL); the harness only connects the name
# mock-store.golpo.test to 127.0.0.1:8443 and trusts the development CA (plugins/org.golpo.mockstore/conformance/live.json):
# no /etc/hosts entry, no sudo, nothing in the app.
set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/../.." && pwd)
PLUGIN_DIR=$REPO_ROOT/plugins/org.golpo.mockstore
LOG_FILE=$REPO_ROOT/build/mock-store-node.log
PORT=${MOCK_STORE_PORT:-8443}

if [ "$PORT" != 8443 ]; then
  echo "mock-store-conformance: conformance/live.json maps the store to port 8443; unset MOCK_STORE_PORT" >&2
  exit 2
fi
if curl -sS --max-time 2 -k "https://127.0.0.1:$PORT/healthz" >/dev/null 2>&1; then
  echo "mock-store-conformance: something already answers on 127.0.0.1:$PORT; stop it first (make mock-store-node-stop)" >&2
  exit 2
fi

stopped=0
stop_store() {
  [ "$stopped" = 1 ] && return 0
  stopped=1
  sh "$SCRIPT_DIR/node.sh" stop || true
}
trap stop_store EXIT
trap 'stop_store; exit 130' INT TERM

# Always rebuilt: an older dist that predates `--live` makes the run fail with exit 2 (seen on a developer machine).
npm --prefix "$REPO_ROOT/packages/plugin_sdk" run build

sh "$SCRIPT_DIR/node.sh" start

status=0
(cd "$PLUGIN_DIR" && npx golpo-plugin test --conformance --config conformance/live-samples.json --live conformance/live.json) || status=$?

stop_store
if [ "$status" -ne 0 ]; then
  echo "mock-store-conformance: FAILED (exit $status); the store log follows ($LOG_FILE)" >&2
  cat "$LOG_FILE" >&2 || true
  exit "$status"
fi
echo "mock-store-conformance: PASS"
