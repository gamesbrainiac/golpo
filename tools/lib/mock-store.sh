# Mock store helpers. Sourced by tools/analyze.sh and tools/test.sh (which set `set -euo pipefail`
# themselves and have already sourced toolchain.sh, so REPO_ROOT is set).

MOCK_STORE_DIR="$REPO_ROOT/tools/mock-store"

# Installs the mock store's exact dev dependencies with npm ci when node_modules is missing or older
# than package.json or package-lock.json (same rule as plugin_sdk_ensure_deps).
mock_store_ensure_deps() {
  local marker="$MOCK_STORE_DIR/node_modules/.package-lock.json"
  if [[ ! -f "$marker" ||
    "$MOCK_STORE_DIR/package-lock.json" -nt "$marker" ||
    "$MOCK_STORE_DIR/package.json" -nt "$marker" ]]; then
    npm --prefix "$MOCK_STORE_DIR" ci
  fi
}
