#!/usr/bin/env bash
# Secret scan (bootstrap-foundation 5.3, FND-503; keystores: add-open-distribution 2.7).
#
#   bash tools/hooks/secret-scan.sh                 what is staged; run by lefthook.yml on every commit
#   bash tools/hooks/secret-scan.sh --range A..B    the commits about to be pushed (`make secret-scan`)
#   bash tools/hooks/secret-scan.sh --all           the whole history, all branches and tags (`make secret-scan ALL=1`)
#
# Two scanners look at the same content. gitleaks reads the added lines with the rules of .gitleaks.toml; it skips
# binary files, so tools/hooks/keystore-scan.mjs looks for keystores, by name and by content. On a hit the output
# names rule, file and line, never the secret: gitleaks runs with --redact, its own output is discarded, and only
# these fields (and the commit) of its JSON report are printed.
#
# Exit status: 0 nothing found; 1 a finding, a scan that could not run, or gitleaks or node missing.
# If one of them is missing the commit is REFUSED, not warned about: a warning scrolls past, and a secret
# that reaches a public repository cannot be taken back. The message gives the install command and
# `git commit --no-verify` for the one commit that must go through anyway.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${GOLPO_SECRET_SCAN_ROOT:-$(cd "$HERE/../.." && pwd)}"

mode="${1:---staged}"
range="${2:-}"
case "$mode" in
  --staged | --all) [ $# -le 1 ] || mode=usage ;;
  --range) [ $# -eq 2 ] || mode=usage ;;
  *) mode=usage ;;
esac
if [ "$mode" = usage ]; then
  echo "usage: secret-scan.sh [--range A..B | --all]   (without an option: what is staged)" >&2
  exit 1
fi
scope=(--staged)
what="so the commit was not checked"
if [ "$mode" != --staged ]; then
  what="so nothing was checked"
  scope=("--log-opts=${range:---all}")
  # An unknown name must not pass for an empty range. The pattern keeps options and spaces out of git's arguments.
  if [ "$mode" = --range ] && { ! [[ "$range" =~ ^[^-[:space:]][^[:space:]]*\.\.[^[:space:]]+$ ]] || ! git rev-list --count "$range" -- >/dev/null 2>&1; }; then
    echo "secret scan: REFUSED, '$range' is not a range of commits known here (nothing is fetched)." >&2
    exit 1
  fi
fi

version="$(sed -n 's/^GITLEAKS_VERSION=\([^#]*\).*/\1/p' "$ROOT/tools/versions.env" 2>/dev/null | head -1 | tr -d ' \t\r')"
version="${version:-8.30.1}"

if ! command -v gitleaks >/dev/null 2>&1; then
  cat >&2 <<MSG
secret scan: REFUSED, gitleaks is not installed, so this commit cannot be checked for secrets.
  Install it:   brew install gitleaks   (this project pins $version; other ways: https://github.com/gitleaks/gitleaks#installing)
  Then commit again.
  Only if this one commit must go through unchecked: git commit --no-verify
MSG
  exit 1
fi
if ! command -v node >/dev/null 2>&1; then
  echo "secret scan: REFUSED, node is not on the PATH, so this cannot be checked for keystores. Install the pinned Node (README.md) and retry." >&2
  exit 1
fi

report="$(mktemp "${TMPDIR:-/tmp}/golpo-secret-scan.XXXXXX")" || {
  echo "secret scan: REFUSED, could not create a temporary file. Retry, or git commit --no-verify" >&2
  exit 1
}
trap 'rm -f "$report" "$report.err"' EXIT

config=()
[ -f "$ROOT/.gitleaks.toml" ] && config=(--config "$ROOT/.gitleaks.toml")

# 99 is the "leaks found" code, so a crash (exit 1 or 2) is not mistaken for a finding or for a clean scan.
err="$(gitleaks git "${scope[@]}" "${config[@]}" --redact --no-banner --no-color --log-level error \
  --exit-code 99 --report-format json --report-path "$report" 2>&1 >/dev/null)"
rc=$?

if [ "$rc" -ne 0 ] && [ "$rc" -ne 99 ]; then
  {
    echo "secret scan: REFUSED, gitleaks could not finish (exit $rc), $what."
    # Its error text can quote a path or a rule, never a staged secret (--redact), and is cut short.
    printf '%s\n' "$err" | head -5 | cut -c1-300
    echo "  Retry; if it keeps failing and this commit must go through: git commit --no-verify"
  } >&2
  exit 1
fi

keystores="$(node "$HERE/keystore-scan.mjs" "$mode" ${range:+"$range"} 2>"$report.err")"
krc=$?
kerr="$(head -c 300 "$report.err")"
if [ "$krc" -ne 0 ] && [ "$krc" -ne 99 ]; then
  {
    echo "secret scan: REFUSED, the keystore scan could not finish (exit $krc), $what."
    printf '%s\n' "$kerr"
  } >&2
  exit 1
fi

if [ "$rc" -eq 0 ] && [ "$krc" -eq 0 ]; then
  [ "$mode" = --staged ] || echo "secret scan: ok, nothing found in $(git rev-list --count "${range:---all}" --) commits (${range:-all branches and tags})"
  exit 0
fi

{
  if [ "$mode" = --staged ]; then
    echo "secret scan: commit REFUSED, staged content looks like a secret (value hidden):"
  else
    echo "secret scan: FOUND, these commits hold what looks like a secret (value hidden). Do not push them:"
  fi
  # One finding per "{...}" object of the JSON report; only rule, file, line and commit are read from it.
  [ "$rc" -eq 0 ] || awk '
    /"RuleID":/    { gsub(/.*"RuleID": *"|",? *$/, ""); rule = $0 }
    /"StartLine":/ { gsub(/[^0-9]/, ""); line = $0 }
    /"File":/      { gsub(/.*"File": *"|",? *$/, ""); file = $0 }
    /"Commit":/    { gsub(/.*"Commit": *"|",? *$/, "")
                     printf "  %s:%s  (%s%s)\n", file, line, rule, ($0 == "" ? "" : "; commit " substr($0, 1, 10)) }
  ' "$report" | sort -u
  [ -z "$keystores" ] || printf '%s\n' "$keystores"
  if [ -n "$keystores" ]; then
    cat <<'MSG'

  A keystore holds a signing key. It never belongs in this repository, not even encrypted: take it out
  (git rm --cached <file>) and keep it outside every repository (docs/releasing.md, "The release key").
  If it was committed or pushed before, removing it is not enough: treat the key as leaked.
MSG
  fi
  if [ "$rc" -ne 0 ]; then
    cat <<'MSG'

  Not a secret (an invented value in a test or an example)? Put `gitleaks:allow` in a comment at the end of
  that line, then commit again. A whole fixture file goes in the paths of [[allowlists]] in .gitleaks.toml.
  A real secret: remove it from the file, run `git add` again, and rotate it, since it was typed in a file.
MSG
  fi
  [ "$mode" != --staged ] || echo "  Only if this one commit must go through unchecked: git commit --no-verify"
} >&2
exit 1
