#!/bin/sh
# Release gate for the Project Gutenberg plugin (task TXT-412).
#
# Exits 0 only when plugins/org.golpo.gutenberg/POLICY.md carries a valid owner sign-off:
#   Decision: direct | snapshot
#   Signed-off-by: <a name with at least one letter; no <...> placeholder, TODO, TBD, n/a ...>
#   Date: YYYY-MM-DD   (a real date, not in the future, at most 180 days old)
# in the single "## Owner sign-off" section. Only the owner fills these lines in.
#
# Usage: gutenberg-policy-signoff.sh [POLICY.md]
# Test hook: GOLPO_TODAY=YYYY-MM-DD overrides today's date.
set -eu

MAX_AGE_DAYS=180
here=$(cd "$(dirname "$0")" && pwd)
file=${1:-"$here/../../plugins/org.golpo.gutenberg/POLICY.md"}

fail() {
  echo "gutenberg policy gate: REFUSED: $1" >&2
  echo "  The owner must record the review decision in $file (section \"Owner sign-off\")." >&2
  exit 1
}

[ -f "$file" ] || fail "policy file not found"

headings=$(grep -c '^## Owner sign-off[[:space:]]*$' "$file" || true)
[ "$headings" -eq 1 ] || fail "expected exactly one \"## Owner sign-off\" section, found $headings"

section=$(awk '
  /^## Owner sign-off[ \t]*$/ { on = 1; next }
  /^## / { on = 0 }
  on { print }
' "$file")

field() {
  count=$(printf '%s\n' "$section" | grep -c "^$1:" || true)
  [ "$count" -le 1 ] || fail "$1 appears $count times"
  printf '%s\n' "$section" | sed -n "s/^$1:[[:space:]]*//p" | sed 's/[[:space:]]*$//'
}

decision=$(field Decision)
signer=$(field Signed-off-by)
date_value=$(field Date)

[ -n "$decision" ] || fail "Decision is empty"
case $decision in
  direct | snapshot) ;;
  *) fail "Decision must be exactly direct or snapshot" ;;
esac

[ -n "$signer" ] || fail "Signed-off-by is empty"
case $signer in
  *'<'* | *'>'*) fail "Signed-off-by contains a placeholder" ;;
esac
if printf '%s\n' "$signer" | grep -Eiq '(^|[^[:alnum:]])(todo|tbd|fixme|xxx+|n/?a|none|placeholder|unknown|owner|name)([^[:alnum:]]|$)'; then
  fail "Signed-off-by is a placeholder"
fi
printf '%s\n' "$signer" | grep -q '[[:alpha:]]' || fail "Signed-off-by must contain a name"

[ -n "$date_value" ] || fail "Date is empty"
printf '%s\n' "$date_value" | grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' || fail "Date must be YYYY-MM-DD"

# Days since 1970-01-01 for a valid Gregorian date; prints nothing for an impossible date.
day_number() {
  awk -v d="$1" 'BEGIN {
    split(d, p, "-"); y = p[1] + 0; m = p[2] + 0; dd = p[3] + 0
    if (m < 1 || m > 12 || dd < 1) exit
    dim = 31
    if (m == 4 || m == 6 || m == 9 || m == 11) dim = 30
    if (m == 2) dim = ((y % 4 == 0 && y % 100 != 0) || y % 400 == 0) ? 29 : 28
    if (dd > dim) exit
    if (m <= 2) y -= 1
    era = int(y / 400); yoe = y - era * 400
    mp = (m + 9) % 12
    doy = int((153 * mp + 2) / 5) + dd - 1
    doe = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
    printf "%d\n", era * 146097 + doe - 719468
  }'
}

today=${GOLPO_TODAY:-$(date -u +%Y-%m-%d)}
printf '%s\n' "$today" | grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' || fail "today's date is not usable: $today"
signed_n=$(day_number "$date_value")
today_n=$(day_number "$today")
[ -n "$signed_n" ] || fail "Date is not a real calendar date"
[ -n "$today_n" ] || fail "today's date is not usable: $today"
[ "$signed_n" -le "$today_n" ] || fail "Date is in the future"
age=$((today_n - signed_n))
[ "$age" -le "$MAX_AGE_DAYS" ] || fail "sign-off is $age days old; re-review is required every $MAX_AGE_DAYS days"

echo "gutenberg policy gate: OK (decision $decision, signed $date_value)"
