#!/usr/bin/env bash
# Renews the pictures of the project's landing page: the reference pictures of app/test/landing/landing_pictures_test.dart
# (app/test/landing/goldens/*.png). Run it when a screen shown on the landing page changed, then LOOK at the pictures and
# read the words of the page again (docs/publishing-the-docs-site.md, "The landing page"). It rewrites only those twelve
# pictures; it needs a Mac, because goldens are recorded on macOS (app/test/support/golden_policy.dart).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # sourced via SCRIPT_DIR, resolved at runtime
source "$SCRIPT_DIR/lib/toolchain.sh"
cd "$REPO_ROOT"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "landing-shots: the pictures are recorded on macOS; on $(uname -s) the goldens are not compared, so renewing here would write pictures nobody can check." >&2
  exit 1
fi

cd app
flutter_cmd test --update-goldens test/landing/landing_pictures_test.dart
echo "landing-shots: renewed app/test/landing/goldens/*.png. Look at them, then run make docs-site."
