#!/bin/sh
# Contact guard for the Project Gutenberg plugin (task TXT-410, design D13).
#
# The contact in plugins/org.golpo.gutenberg/src/contact.ts is the PLACEHOLDER when it is empty,
# or its host is under .invalid, or its host is example.* (example.com, www.example.org, ...).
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

# Host of the contact: drop the scheme, any user part, and everything from the first / : ? #.
host=$(printf '%s' "$contact" | tr 'A-Z' 'a-z' | sed -e 's#^[a-z][a-z0-9+.-]*:\(//\)\{0,1\}##' -e 's#^[^/@]*@##' -e 's#[/:?\#].*$##' -e 's#\.$##')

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
