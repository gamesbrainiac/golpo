#!/bin/sh
# Contact guard for the Project Gutenberg plugin (task TXT-410, design D13).
#
# The contact in plugins/org.golpo.gutenberg/src/contact.ts is the PLACEHOLDER when it is empty,
# or its host is under .invalid, or its host is example.* (example.com, www.example.org, ...).
#   anything but a plain https web address -> REFUSED, exit 1, whatever POLICY.md says and also under
#                          .invalid or example.*: an email address, a user part (user@host), another
#                          scheme or none, and characters a contact page does not need (owner decision
#                          of 2026-12-27: a public web page, never an email address)
#   placeholder contact -> prints "placeholder", exit 0 (the plugin is a demonstration: the bundler
#                          marks its index entry "placeholder": true, so release builds omit it)
#   real contact        -> exit 0 and prints "real" only when the "## Owner sign-off" section of
#                          POLICY.md carries an equal "Contact: <contact>" line (a fresh owner
#                          review named this contact); otherwise REFUSED, exit 1.
# Only the owner writes the Contact: line. Release signing (add-reference-plugins 2.11) must call
# this guard too.
#
# Usage: gutenberg-contact.sh [contact.ts [POLICY.md]]
set -eu

here=$(cd "$(dirname "$0")" && pwd)
contact_file=${1:-"$here/../../plugins/org.golpo.gutenberg/src/contact.ts"}
policy=${2:-"$here/../../plugins/org.golpo.gutenberg/POLICY.md"}

fail() {
  echo "gutenberg contact gate: REFUSED: $1" >&2
  exit 1
}

[ -f "$contact_file" ] || fail "contact file not found: $contact_file"
lines=$(grep -c '^export const CONTACT[[:space:]]*=' "$contact_file" || true)
[ "$lines" -eq 1 ] || fail "expected exactly one \"export const CONTACT =\" line, found $lines"
decl=$(grep '^export const CONTACT[[:space:]]*=' "$contact_file")
if printf '%s\n' "$decl" | grep -Eq "=[[:space:]]*(''|\"\")[[:space:]]*;[[:space:]]*\$"; then
  contact=""
else
  contact=$(printf '%s\n' "$decl" | sed -n "s/^export const CONTACT[[:space:]]*=[[:space:]]*['\"]\\(.*\\)['\"][[:space:]]*;[[:space:]]*\$/\\1/p")
  [ -n "$contact" ] || fail "CONTACT must be a single quoted string literal"
fi

if [ -n "$contact" ]; then
  case $contact in
    *@*) fail "the contact ($contact) is an email address or has a user part; it must be a public https web page" ;;
    https://*) ;;
    *) fail "the contact ($contact) is not an https address" ;;
  esac
  printf '%s\n' "$contact" | grep -Eq '^https://[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._~/-]*)?$' \
    || fail "the contact ($contact) is not a plain https web address"
fi

# Host of the contact: drop the scheme and everything from the first / or :.
host=$(printf '%s' "$contact" | tr 'A-Z' 'a-z' | sed -e 's#^https://##' -e 's#[/:].*$##' -e 's#\.$##')

placeholder=0
if [ -z "$host" ]; then placeholder=1; fi
case $host in
  invalid | *.invalid | example.* | *.example.*) placeholder=1 ;;
esac

if [ "$placeholder" -eq 1 ]; then
  echo placeholder
  exit 0
fi

[ -f "$policy" ] || fail "policy file not found: $policy"
section=$(awk '
  /^## Owner sign-off[ \t]*$/ { on = 1; next }
  /^## / { on = 0 }
  on { print }
' "$policy")
found=$(printf '%s\n' "$section" | sed -n 's/^Contact:[[:space:]]*//p' | sed 's/[[:space:]]*$//' | grep -Fx -- "$contact" || true)
[ -n "$found" ] || fail "the contact is a real address ($contact) but the \"## Owner sign-off\" section of $policy has no equal \"Contact:\" line; a fresh owner review is required"
echo real
