#!/bin/sh
# Contact guard for the Project Gutenberg plugin (add-companion-texts design D13).
#
# The contact in plugins/org.golpo.gutenberg/src/contact.ts goes out in the User-Agent of every download. It is a public
# https web address, or empty; never an email address (owner decision of 2026-12-27). REFUSED, exit 1: an email address, a
# user part (user@host), another scheme or none, and characters that a contact page does not need. This guard says nothing
# about finished versions: they never have the plugin, whatever the contact is (tools/bundle-plugins.sh, THE FIXED RULE).
#
# Usage: gutenberg-contact.sh [contact.ts]
set -eu

here=$(cd "$(dirname "$0")" && pwd)
contact_file=${1:-"$here/../../plugins/org.golpo.gutenberg/src/contact.ts"}

fail() {
  echo "gutenberg contact gate: REFUSED: $1" >&2
  exit 1
}

[ -f "$contact_file" ] || fail "contact file not found: $contact_file"
lines=$(grep -c '^export const CONTACT[[:space:]]*=' "$contact_file" || true)
[ "$lines" -eq 1 ] || fail "expected exactly one \"export const CONTACT =\" line, found $lines"
decl=$(grep '^export const CONTACT[[:space:]]*=' "$contact_file")
if printf '%s\n' "$decl" | grep -Eq "=[[:space:]]*(''|\"\")[[:space:]]*;[[:space:]]*\$"; then
  echo "gutenberg contact gate: OK (no contact)"
  exit 0
fi
contact=$(printf '%s\n' "$decl" | sed -n "s/^export const CONTACT[[:space:]]*=[[:space:]]*['\"]\\(.*\\)['\"][[:space:]]*;[[:space:]]*\$/\\1/p")
[ -n "$contact" ] || fail "CONTACT must be a single quoted string literal"
case $contact in
  *@*) fail "the contact ($contact) is an email address or has a user part; it must be a public https web page" ;;
  https://*) ;;
  *) fail "the contact ($contact) is not an https address" ;;
esac
printf '%s\n' "$contact" | grep -Eq '^https://[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._~/-]*)?$' \
  || fail "the contact ($contact) is not a plain https web address"
echo "gutenberg contact gate: OK ($contact)"
