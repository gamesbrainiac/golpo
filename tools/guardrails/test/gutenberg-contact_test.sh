#!/bin/sh
# Tests tools/guardrails/gutenberg-contact.sh (task TXT-410, design D13) and the way
# tools/bundle-plugins.sh uses it, on fixture copies of contact.ts and POLICY.md in a scratch
# folder. The real files are only read, never written (only the owner signs a real contact).
set -eu

here=$(cd "$(dirname "$0")" && pwd)
guard="$here/../gutenberg-contact.sh"
bundle="$here/../../bundle-plugins.sh"
real_policy="$here/../../../plugins/org.golpo.gutenberg/POLICY.md"
real_contact="$here/../../../plugins/org.golpo.gutenberg/src/contact.ts"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GOLPO_TODAY=2026-12-17
failures=0

ok() { echo "PASS $1"; }
bad() { echo "FAIL $1"; failures=$((failures + 1)); }

contact_file() { printf "export const CONTACT = %s;\n" "$1" > "$tmp/contact.ts"; }
# policy <contact-line-or-empty>: the real POLICY.md with that line, and only that Contact: line, in
# the sign-off section, dated GOLPO_TODAY: no fixture depends on whether or when the owner signed.
policy() {
  awk -v extra="$1" -v day="$GOLPO_TODAY" '
    /^Contact:/ { next }
    /^Date:/ { print "Date: " day; if (extra != "") print extra; next }
    { print }
  ' "$real_policy" > "$tmp/policy.md"
}

# expect <placeholder|real|refuse> <label>
expect() {
  if out=$(sh "$guard" "$tmp/contact.ts" "$tmp/policy.md" 2>"$tmp/err"); then got=$out; else got=refuse; fi
  if [ "$got" = "$1" ]; then ok "$2"; else bad "$2 (got $got)"; cat "$tmp/err"; fi
}

# The committed contact is the placeholder (the owner has not named a real one).
if [ "$(sh "$guard")" = placeholder ]; then ok "the committed contact is the placeholder"; else bad "the committed contact is not the placeholder"; fi

# The owner's Contact: line, which only the owner adds: none yet, or exactly the address the owner
# decided on (2026-12-27), once and in the sign-off section.
owner_contact='Contact: https://github.com/gamesbrainiac/golpo'
owner_line_ok() { # owner_line_ok <POLICY.md>
  [ "$(grep -c '^Contact:' "$1" || true)" -eq 0 ] && return 0
  [ "$(grep '^Contact:' "$1")" = "$owner_contact" ] || return 1
  awk '/^## Owner sign-off[ \t]*$/ { on = 1; next } /^## / { on = 0 } on' "$1" | grep -Fxq -- "$owner_contact"
}
if owner_line_ok "$real_policy"; then ok "the real POLICY.md has no Contact: line or the owner's address"
else bad "the real POLICY.md has a Contact: line that is not exactly \"$owner_contact\" in the sign-off section"; fi
policy ""; owner_line_ok "$tmp/policy.md" && ok "a copy without a Contact: line is accepted" || bad "a copy without a Contact: line"
policy "$owner_contact"; owner_line_ok "$tmp/policy.md" && ok "a copy with the owner's address is accepted" || bad "a copy with the owner's address"
for line in "Contact: https://github.com/gamesbrainiac/golpo/" "Contact: http://github.com/gamesbrainiac/golpo" "Contact: me@golpo.dev" "Contact:"; do
  policy "$line"
  if owner_line_ok "$tmp/policy.md"; then bad "a copy with \"$line\" is accepted"; else ok "a copy with \"$line\" is refused"; fi
done
policy "$owner_contact"; echo "$owner_contact" >> "$tmp/policy.md"
if owner_line_ok "$tmp/policy.md"; then bad "two Contact: lines are accepted"; else ok "two Contact: lines are refused"; fi
policy ""; { echo "$owner_contact"; cat "$tmp/policy.md"; } > "$tmp/outside.md"
if owner_line_ok "$tmp/outside.md"; then bad "a Contact: line outside the sign-off section is accepted"; else ok "a Contact: line outside the sign-off section is refused"; fi

policy ""
for c in "''" "'https://contact.invalid/golpo'" "'https://example.com/x'" "'https://www.example.org'"; do
  contact_file "$c"
  expect placeholder "placeholder contact $c passes without a Contact: line"
done

contact_file "'https://golpo.dev/contact'"
expect refuse "a real contact without a Contact: line is refused"
policy "Contact: https://golpo.dev/other"
expect refuse "a real contact with a different Contact: line is refused"
policy "Contact: https://golpo.dev/contact"
expect real "a real contact with an equal Contact: line passes"
# The line must sit in the sign-off section, not elsewhere in the file.
policy ""
{ printf 'Contact: https://golpo.dev/contact\n'; cat "$tmp/policy.md"; } > "$tmp/outside.md"
mv "$tmp/outside.md" "$tmp/policy.md"
expect refuse "an equal Contact: line outside the sign-off section does not count"
contact_file "'https://invalid-example.dev'"
policy ""
expect refuse "a look-alike host (invalid-example.dev) is a real contact"

# Never an email address, a user part or another scheme: refused even when the sign-off names
# exactly the same contact, and also under .invalid and example.*.
for c in me@golpo.dev mailto:me@golpo.dev mailto:me@demo.invalid me@example.net \
  https://me@golpo.dev/contact https://me:pw@golpo.dev https://golpo.dev/me@golpo.dev https://me%40golpo.dev \
  http://golpo.dev/contact http://contact.invalid/golpo ftp://golpo.dev HTTPS://golpo.dev tel:+3212345 \
  //golpo.dev golpo.dev/contact https:golpo.dev https:// 'https://golpo.dev/a b' 'https://golpo.dev\x' 'https://golpo.dev/?to=me'; do
  contact_file "'$c'"
  policy "Contact: $c"
  expect refuse "the contact $c is refused although the sign-off names it"
done
contact_file "'https://github.com/gamesbrainiac/golpo'"
policy "$owner_contact"
expect real "Golpo's public GitHub page passes with the owner's line"
policy ""
expect refuse "Golpo's public GitHub page without the owner's line is refused"
printf 'export const OTHER = 1;\n' > "$tmp/contact.ts"
expect refuse "a contact file without CONTACT is refused"

# The bundler: placeholder entry whatever the key; refusal of a real contact without a line.
scratch="$tmp/out"
bundle_gutenberg() { # bundle_gutenberg <outdir> <1 when the key is treated as a production key>
  GOLPO_BUNDLE_KEY_IS_PRODUCTION="${2:-0}" GOLPO_BUNDLE_OUT_DIR="$1" GOLPO_GUTENBERG_CONTACT_FILE="$tmp/contact.ts" GOLPO_GUTENBERG_POLICY_FILE="$tmp/policy.md" \
    "$bundle" org.golpo.gutenberg
}
placeholder_of() { node -e 'const e=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")).plugins.find((p)=>p.id==="org.golpo.gutenberg");process.stdout.write(String(e.placeholder))' "$1/index.json"; }

policy ""
contact_file "'https://contact.invalid/golpo-gutenberg-demo'"
if bundle_gutenberg "$scratch/prod" 1 >"$tmp/log" 2>&1 && [ "$(placeholder_of "$scratch/prod")" = true ]; then
  ok "placeholder contact: the entry is a placeholder even when the key is treated as a production key"
else bad "placeholder contact with a production key"; cat "$tmp/log"; fi

contact_file "'https://golpo.dev/contact'"
policy "Contact: https://golpo.dev/contact"
if bundle_gutenberg "$scratch/real" 1 >"$tmp/log" 2>&1 && [ "$(placeholder_of "$scratch/real")" = false ]; then
  ok "real contact with a matching line and a production key: the entry is not a placeholder"
else bad "real contact with a matching line"; cat "$tmp/log"; fi
if bundle_gutenberg "$scratch/test-key" >"$tmp/log" 2>&1 && [ "$(placeholder_of "$scratch/test-key")" = true ]; then
  ok "the test key alone still marks the entry as a placeholder"
else bad "test key placeholder"; cat "$tmp/log"; fi

policy ""
rm -rf "$scratch/refused"
if bundle_gutenberg "$scratch/refused" >"$tmp/log" 2>&1; then
  bad "a real contact without a matching line was bundled"
elif grep -q 'gutenberg contact gate: REFUSED' "$tmp/log" && [ ! -e "$scratch/refused" ]; then
  ok "a real contact without a matching line is refused and nothing is written"
else bad "refusal for another reason or wrote something"; cat "$tmp/log"; fi

contact_file "'me@golpo.dev'"
policy "Contact: me@golpo.dev"
if bundle_gutenberg "$scratch/email" 1 >"$tmp/log" 2>&1; then
  bad "an email address as contact was bundled"
elif grep -q 'gutenberg contact gate: REFUSED.*email address' "$tmp/log" && [ ! -e "$scratch/email" ]; then
  ok "an email address as contact is refused by the bundler and nothing is written"
else bad "refusal of the email address for another reason or wrote something"; cat "$tmp/log"; fi

# The committed index follows the rule: the placeholder contact keeps Gutenberg a placeholder.
if [ "$(sh "$guard" "$real_contact")" = placeholder ] && [ "$(placeholder_of "$here/../../../app/assets/plugins")" = true ]; then
  ok "the committed index marks Gutenberg as a placeholder"
else bad "the committed index entry"; fi

[ "$failures" -eq 0 ]
