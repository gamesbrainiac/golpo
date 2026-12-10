# Plugin SDK helpers. Sourced by tools/analyze.sh and tools/test.sh (which set `set -euo pipefail`
# themselves and have already sourced toolchain.sh, so REPO_ROOT is set).

PLUGIN_SDK_DIR="$REPO_ROOT/packages/plugin_sdk"

# Installs the SDK's exact dev dependencies with npm ci when node_modules is missing or older
# than package.json or package-lock.json. npm writes node_modules/.package-lock.json on install,
# so a fresh clone and a changed lockfile both get installed, and a current tree costs nothing.
plugin_sdk_ensure_deps() {
  local marker="$PLUGIN_SDK_DIR/node_modules/.package-lock.json"
  if [[ ! -f "$marker" ||
    "$PLUGIN_SDK_DIR/package-lock.json" -nt "$marker" ||
    "$PLUGIN_SDK_DIR/package.json" -nt "$marker" ]]; then
    npm --prefix "$PLUGIN_SDK_DIR" ci
  fi
}
