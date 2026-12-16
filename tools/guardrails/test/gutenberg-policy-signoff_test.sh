#!/bin/sh
# Tests tools/guardrails/gutenberg-policy-signoff.sh on temporary copies with a fictitious
# sign-off. The real POLICY.md is only read, never written. It is either unsigned or carries a
# complete sign-off that was valid on its own date (the owner signed it on 2026-12-16).
set -eu

here=$(cd "$(dirname "$0")" && pwd)
guard="$here/../gutenberg-policy-signoff.sh"
real="$here/../../../plugins/org.golpo.gutenberg/POLICY.md"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GOLPO_TODAY=2026-12-10
failures=0

# make_policy <decision> <signer> <date>: the real file's text with the sign-off lines replaced.
make_policy() {
  awk -v dec="$1" -v who="$2" -v dt="$3" '
    /^Decision:/ { print "Decision: " dec; next }
    /^Signed-off-by:/ { print "Signed-off-by: " who; next }
    /^Date:/ { print "Date: " dt; next }
    { print }
  ' "$real" > "$tmp/policy.md"
}

expect() { # expect <accept|refuse> <label>
  if sh "$guard" "$tmp/policy.md" > "$tmp/out" 2>&1; then got=accept; else got=refuse; fi
  if [ "$got" = "$1" ]; then
    echo "PASS $2"
  else
    echo "FAIL $2 (got $got)"
    cat "$tmp/out"
    failures=$((failures + 1))
  fi
}

# The real file is unsigned in the repository, so the gate refuses it.
if sh "$guard" "$real" > "$tmp/out" 2>&1; then
  echo "FAIL real POLICY.md is signed or accepted (the owner signs it, not this test)"
  failures=$((failures + 1))
else
  grep -q 'REFUSED' "$tmp/out" && echo "PASS real POLICY.md refused while unsigned"
fi

make_policy snapshot "Test Person" 2026-12-01; expect accept "signed copy"
make_policy direct "Test Person" 2026-12-10; expect accept "signed today, decision direct"
make_policy snapshot "Test Person" 2026-06-14; expect accept "exactly 179 days old"
make_policy "" "" "";                          expect refuse "empty block"
make_policy snapshot "" 2026-12-01;            expect refuse "empty signer"
make_policy snapshot "Test Person" "";         expect refuse "empty date"
make_policy "" "Test Person" 2026-12-01;       expect refuse "empty decision"
make_policy "   " "   " "   ";                 expect refuse "whitespace only"
make_policy maybe "Test Person" 2026-12-01;    expect refuse "unknown decision"
make_policy "<direct | snapshot>" "<name>" "<YYYY-MM-DD>"; expect refuse "template placeholders"
make_policy snapshot "<name>" 2026-12-01;      expect refuse "angle bracket signer"
make_policy snapshot "TODO" 2026-12-01;        expect refuse "TODO signer"
make_policy snapshot "TBD" 2026-12-01;         expect refuse "TBD signer"
make_policy snapshot "12345" 2026-12-01;       expect refuse "signer without letters"
make_policy snapshot "Test Person" 2026-12-11; expect refuse "future date"
make_policy snapshot "Test Person" 2026-02-30; expect refuse "impossible date"
make_policy snapshot "Test Person" 2026-6-1;   expect refuse "malformed date"
make_policy snapshot "Test Person" 2026-06-01; expect refuse "older than 180 days"

# Missing section, duplicate section and missing file.
grep -v '^## Owner sign-off' "$real" > "$tmp/policy.md"; expect refuse "no sign-off section"
make_policy snapshot "Test Person" 2026-12-01
printf '\n## Owner sign-off\nDecision: snapshot\nSigned-off-by: Test Person\nDate: 2026-12-01\n' >> "$tmp/policy.md"
expect refuse "two sign-off sections"
make_policy snapshot "Test Person" 2026-12-01
printf 'Decision: direct\n' >> "$tmp/policy.md"
expect refuse "duplicate Decision line"
rm -f "$tmp/policy.md"; expect refuse "missing file"

# The real file: no half-filled or invalid sign-off. Checked as of its own date, so this test
# does not start failing when the sign-off ages (the gate itself enforces the 180 days).
if grep -Eq '^(Decision|Signed-off-by|Date):[[:space:]]*[^[:space:]]' "$real"; then
  real_date=$(sed -n 's/^Date:[[:space:]]*//p' "$real" | head -1)
  if GOLPO_TODAY="$real_date" sh "$guard" "$real" > "$tmp/out" 2>&1; then
    echo "PASS the real POLICY.md carries a complete sign-off"
  else
    echo "FAIL the real POLICY.md has a filled sign-off line but the sign-off is not valid"
    cat "$tmp/out"
    failures=$((failures + 1))
  fi
else
  echo "PASS the real POLICY.md is unsigned"
fi

[ "$failures" -eq 0 ] || { echo "$failures failure(s)"; exit 1; }
echo "all gutenberg sign-off gate tests passed"
