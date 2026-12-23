#!/bin/sh
# Warms the npm cache for the scenarios that install the Plugin SDK package OFFLINE ("Scaffold a
# search plugin", "Tutorial commands run"). Such an install resolves the SDK package's runtime
# dependencies from the cache alone (npm offline mode), so their registry metadata and tarballs,
# including the platform packages esbuild needs on THIS os and cpu, must be cached first.
# The dependencies and their exact versions come from packages/plugin_sdk/package.json
# ("dependencies"); nothing is hard-coded and nothing is `latest`. Needs network once; run by
# `make setup` and tools/ci/prepare.sh. Honours npm_config_cache (the proof test sets a temp one).
# Usage: sh tools/ci/warm-npm-cache.sh
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
specs=$(node -e '
  const d = require(process.argv[1]).dependencies || {};
  for (const [name, version] of Object.entries(d)) {
    if (!/^\d+\.\d+\.\d+$/.test(version)) { console.error(`warm-npm-cache: ${name} is not pinned exactly: ${version}`); process.exit(1); }
    console.log(`${name}@${version}`);
  }' "$root/packages/plugin_sdk/package.json")
[ -n "$specs" ] || { echo "warm-npm-cache: the SDK has no dependencies to warm" >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
printf '{"name":"golpo-cache-warmup","version":"0.0.0","private":true}\n' > package.json
# One real install in a scratch folder fills the cache the way the offline install will read it.
# shellcheck disable=SC2086 # one word per spec
npm install --ignore-scripts --no-audit --no-fund --save-exact --loglevel=error $specs
echo "warm-npm-cache: cached $(echo $specs | tr '\n' ' ')"
