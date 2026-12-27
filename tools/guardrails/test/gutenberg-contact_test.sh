#!/bin/sh
# Tests tools/guardrails/gutenberg-contact.sh and the way tools/bundle-plugins.sh uses it, on fixture copies of contact.ts in
# a scratch folder. That no finished version has the plugin is tested in bundle-plugins-release_test.sh.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
guard="$here/../gutenberg-contact.sh"
bundle="$here/../../bundle-plugins.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failures=0

ok() { echo "PASS $1"; }
bad() { echo "FAIL $1"; failures=$((failures + 1)); }

contact_file() { printf "export const CONTACT = %s;\n" "$1" > "$tmp/contact.ts"; }
# expect <accept|refuse> <label>
expect() {
  if sh "$guard" "$tmp/contact.ts" >/dev/null 2>"$tmp/err"; then got=accept; else got=refuse; fi
  if [ "$got" = "$1" ]; then ok "$2"; else bad "$2 (got $got)"; cat "$tmp/err"; fi
}

if sh "$guard" >/dev/null; then ok "the committed contact is accepted"; else bad "the committed contact is refused"; fi

for c in "''" "'https://contact.invalid/golpo'" "'https://github.com/gamesbrainiac/golpo'" "\"https://www.example.org\""; do
  contact_file "$c"
  expect accept "the contact $c is accepted"
done

for c in me@golpo.dev mailto:me@golpo.dev mailto:me@demo.invalid me@example.net \
  https://me@golpo.dev/contact https://me:pw@golpo.dev https://golpo.dev/me@golpo.dev https://me%40golpo.dev \
  http://golpo.dev/contact http://contact.invalid/golpo ftp://golpo.dev HTTPS://golpo.dev tel:+3212345 \
  //golpo.dev golpo.dev/contact https:golpo.dev https:// 'https://golpo.dev/a b' 'https://golpo.dev\x' 'https://golpo.dev/?to=me'; do
  contact_file "'$c'"
  expect refuse "the contact $c is refused"
done
printf 'export const OTHER = 1;\n' > "$tmp/contact.ts"
expect refuse "a contact file without CONTACT is refused"

contact_file "'me@golpo.dev'"
if GOLPO_BUNDLE_OUT_DIR="$tmp/email" GOLPO_GUTENBERG_CONTACT_FILE="$tmp/contact.ts" "$bundle" org.golpo.librivox org.golpo.gutenberg >"$tmp/log" 2>&1; then
  bad "an email address as contact was bundled"
elif grep -q 'gutenberg contact gate: REFUSED.*email address' "$tmp/log" && [ ! -e "$tmp/email" ] && ! grep -q 'golpo-plugin\|built plugin.js' "$tmp/log"; then
  ok "an email address as contact is refused by the bundler before anything is built or written"
else bad "refusal of the email address for another reason or wrote something"; cat "$tmp/log"; fi

[ "$failures" -eq 0 ]
