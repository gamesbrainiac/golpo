#!/usr/bin/env bash
# Refreshes the pinned Public Suffix List snapshot used by golpo_core's
# DomainAllowlist (add-plugin-runtime task 1.4).
#
# Run by hand only, when the snapshot should move forward:
#
#   tools/psl/update-psl.sh
#
# It downloads the list once from the official source, records the source URL,
# retrieval date and SHA-256, and regenerates
# packages/golpo_core/lib/src/plugins/psl/public_suffix_list.g.dart with
# tools/psl/generate-psl.mjs. It never runs in tests or builds; the app and the
# tests use the committed snapshot only. Review the diff of the generated file
# before committing it.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
SOURCE_URL="https://publicsuffix.org/list/public_suffix_list.dat"
OUT="$REPO_ROOT/packages/golpo_core/lib/src/plugins/psl/public_suffix_list.g.dart"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 \
  --max-filesize 5000000 --output "$WORK/public_suffix_list.dat" "$SOURCE_URL"

SHA256="$(shasum -a 256 "$WORK/public_suffix_list.dat" | cut -d' ' -f1)"
RETRIEVED="$(date -u +%Y-%m-%d)"

node "$SCRIPT_DIR/generate-psl.mjs" \
  --input "$WORK/public_suffix_list.dat" \
  --output "$OUT" \
  --source "$SOURCE_URL" \
  --retrieved "$RETRIEVED" \
  --sha256 "$SHA256"

echo "Public Suffix List snapshot $RETRIEVED sha256 $SHA256"
echo "Wrote $OUT ($(wc -c <"$OUT" | tr -d ' ') bytes)"
