#!/usr/bin/env bash
# Builds the debug APK and prints its path. GOLPO_SKIP_BUILD=1 skips the build
# (tests only); GOLPO_APK overrides the APK path.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../lib/toolchain.sh"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/versions.env"

# Gradle needs the SDK location; warn only, flutter may still find it.
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/env.sh" || exit 1

APK="${GOLPO_APK:-$REPO_ROOT/$APK_DEBUG_PATH}"

if [[ "${GOLPO_SKIP_BUILD:-}" != "1" ]]; then
  (cd "$REPO_ROOT/app" && flutter_cmd build apk --debug)
fi

if [[ ! -f "$APK" ]]; then
  echo "error: debug APK not found at $APK" >&2
  exit 1
fi
echo "APK: $APK"
