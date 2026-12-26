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

# Rebuilds packages/plugin_sdk/dist when it is missing or older than any source it is made from. dist is not in Git, so
# after a merge or a checkout it can be from an earlier version; golpo_plugin_host's sdk_interop_test runs it and then
# fails for a reason that has nothing to do with the change (bootstrap-foundation 7.29). tsc writes every file on each
# build, so dist/cli.js is as new as the last build. A current dist costs nothing.
plugin_sdk_ensure_built() {
  plugin_sdk_ensure_deps
  local built="$PLUGIN_SDK_DIR/dist/cli.js"
  if [[ ! -f "$built" ||
    -n "$(find "$PLUGIN_SDK_DIR/src" "$PLUGIN_SDK_DIR"/tsconfig*.json "$PLUGIN_SDK_DIR/package.json" -newer "$built" -print | head -n 1)" ]]; then
    echo "plugin_sdk: dist is missing or older than its sources; building it"
    npm --prefix "$PLUGIN_SDK_DIR" run build
  fi
}
