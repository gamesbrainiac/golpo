#!/bin/sh
# Resolves dependencies for the GitHub Actions jobs (.github/actions/toolchain), as the non-root user: `flutter pub get` for the
# workspace and `npm ci` for every package-lock.json (same set the dev container's entry script
# installs). Run from the repository root.
# Usage: sh tools/ci/prepare.sh
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
flutter config --no-analytics --no-cli-animations >/dev/null
dart --disable-analytics >/dev/null
flutter pub get
find . \( -name node_modules -o -name .dart_tool -o -name build \) -prune -o -name package-lock.json -print | sort | while read -r lock; do
  d=$(dirname "$lock")
  echo "ci: npm ci in $d"
  npm --prefix "$d" ci --no-audit --no-fund --loglevel=error
done
# The offline Plugin SDK scenarios (make bdd) read their dependencies from the npm cache.
sh tools/ci/warm-npm-cache.sh
