#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # sourced via SCRIPT_DIR, resolved at runtime
source "$SCRIPT_DIR/lib/toolchain.sh"
cd "$REPO_ROOT"

# Toolchain doctor: read-only; a wrong or missing required tool stops setup here, before anything is resolved.
bash "$SCRIPT_DIR/doctor/doctor.sh"
echo "Using $(toolchain_label)"
flutter_cmd pub get

# Plugin SDK dev dependencies (exact versions from packages/plugin_sdk/package-lock.json).
npm --prefix packages/plugin_sdk ci

# Warm the npm cache for the offline Plugin SDK scaffold and tutorial scenarios (make bdd).
sh "$SCRIPT_DIR/ci/warm-npm-cache.sh"

# Android SDK (warn only: the container path has its own SDK).
# shellcheck disable=SC1091 # resolved at runtime
if (source "$SCRIPT_DIR/android/env.sh") 2>/dev/null; then
  echo "Android SDK: $(source "$SCRIPT_DIR/android/env.sh" && echo "$ANDROID_HOME") (adb found)"
else
  echo "warning: $(bash -c 'source "$1"' _ "$SCRIPT_DIR/android/env.sh" 2>&1 | head -1)" >&2
fi

# The pinned Rust for the speech recogniser in the app (packages/golpo_speech): about 170 MB to load, once, unpacked into
# ~/.cache/golpo/rust and nowhere else. Only app builds need it, so setup goes on without it.
sh "$SCRIPT_DIR/container/install-rust.sh" || echo "warning: no Rust: the Android and iPhone apps cannot be built here, and the tests of the speech recogniser are skipped" >&2

# Pre-commit hook: the secret scan, nothing else (task 5.2). Not needed to build or test, so when it cannot be
# installed (lefthook missing, a hook of your own, a core.hooksPath) the installer says why and setup still succeeds.
# Git worktrees share the hooks folder with the main checkout, so this also switches the hook on for them.
bash "$SCRIPT_DIR/hooks/install.sh" || echo "setup: done, but without the pre-commit secret scan (see above)." >&2
