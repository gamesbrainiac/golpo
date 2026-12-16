#!/bin/sh
# Proves the release gate is applied per plugin (REF-209): while the gate refuses the Gutenberg
# POLICY.md, LibriVox still bundles and Gutenberg is refused before anything is built or written.
# The owner signed the real file on 2026-12-16, so this test makes the gate refuse it without
# writing to it: GOLPO_TODAY (the gate's test hook) is set far enough ahead that any sign-off is
# older than 180 days. LibriVox runs in --check mode, which writes nothing.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
script="$here/../../bundle-plugins.sh"
real="$here/../../../plugins/org.golpo.gutenberg/POLICY.md"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failures=0

export GOLPO_TODAY=2099-01-01
if sh "$here/../gutenberg-policy-signoff.sh" "$real" >/dev/null 2>&1; then
  echo "FAIL the gate accepted the real POLICY.md on $GOLPO_TODAY: this test needs it refused"
  exit 1
fi

if "$script" --check org.golpo.librivox org.golpo.openlibrary >"$tmp/lv" 2>&1; then
  echo "PASS LibriVox and Open Library bundle without the Gutenberg sign-off"
else
  echo "FAIL LibriVox or Open Library was refused or is stale"; cat "$tmp/lv"; failures=$((failures + 1))
fi

if "$script" --check org.golpo.gutenberg >"$tmp/gb" 2>&1; then
  echo "FAIL Gutenberg bundled without the owner's sign-off"; failures=$((failures + 1))
elif grep -q 'gutenberg policy gate: REFUSED' "$tmp/gb"; then
  echo "PASS Gutenberg is refused by the policy gate"
else
  echo "FAIL Gutenberg failed for another reason"; cat "$tmp/gb"; failures=$((failures + 1))
fi

# A refusal builds nothing: a mixed request refuses as a whole before any build.
if "$script" --check org.golpo.librivox org.golpo.gutenberg >"$tmp/mix" 2>&1; then
  echo "FAIL a request including Gutenberg was accepted"; failures=$((failures + 1))
elif grep -q 'golpo-plugin\|built plugin.js' "$tmp/mix"; then
  echo "FAIL a refused request still built something"; failures=$((failures + 1))
else
  echo "PASS a refused request builds nothing"
fi

[ "$failures" -eq 0 ]
