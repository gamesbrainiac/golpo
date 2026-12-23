#!/bin/sh
# Proof (task FND-714) that tools/ci/warm-npm-cache.sh is enough: with an EMPTY npm cache, warm it,
# then run the two offline Plugin SDK scenarios against that cache. Needs network once (the
# warm-up), so it is NOT part of `make check`; run it by hand or in CI setup debugging:
#   sh tools/ci/test/offline-cache-proof.sh
set -eu
root=$(cd "$(dirname "$0")/../../.." && pwd)
cache=$(mktemp -d)
trap 'rm -rf "$cache"' EXIT
export npm_config_cache="$cache"
sh "$root/tools/ci/warm-npm-cache.sh"
cd "$root"
for name in "Scaffold a search plugin" "Tutorial commands run"; do
  npm --prefix tools test -- --name "$name"
done
echo "offline cache proof: PASS"
