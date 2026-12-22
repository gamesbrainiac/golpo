#!/bin/sh
# Downloads one pinned tool and verifies its SHA-256 from tools/container/checksums.txt.
# Usage: fetch.sh <tool> <version> <arch> <dest-file> [checksums-file]
# Fails when there is no row, the row says `unsupported`, the URL is not https, or the hash differs.
set -eu
[ $# -ge 4 ] || { echo "usage: fetch.sh <tool> <version> <arch> <dest> [checksums]" >&2; exit 2; }
tool=$1 version=$2 arch=$3 dest=$4
table=${5:-$(dirname "$0")/checksums.txt}
row=$(awk -v t="$tool" -v v="$version" -v a="$arch" '$1 !~ /^#/ && $1 == t && $2 == v && ($3 == a || $3 == "any") { print; exit }' "$table")
[ -n "$row" ] || { echo "fetch: no checksum row for $tool $version $arch in $table (add one when bumping a version)" >&2; exit 1; }
sha=$(echo "$row" | awk '{print $4}')
url=$(echo "$row" | awk '{print $5}')
[ "$sha" != unsupported ] || { echo "fetch: $tool $version has no $arch build from the vendor (see docs/dev-container.md)" >&2; exit 1; }
case $url in https://*) ;; *) echo "fetch: $url is not an https URL" >&2; exit 1 ;; esac
curl --proto '=https' --tlsv1.2 -fsSL --retry 3 -o "$dest" "$url"
echo "$sha  $dest" | sha256sum -c - >/dev/null || { echo "fetch: SHA-256 mismatch for $url" >&2; rm -f "$dest"; exit 1; }
echo "fetch: $tool $version ($arch) verified"
