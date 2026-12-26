#!/usr/bin/env bash
# Pre-commit secret scan (bootstrap-foundation 5.3, FND-503). Run by lefthook.yml on every commit; also
# runnable alone: bash tools/hooks/secret-scan.sh
#
# Scans only what is staged (gitleaks scans the added lines of `git diff --cached`), with the rules of
# .gitleaks.toml. On a hit the commit is refused and the output names rule, file and line, never the
# secret: gitleaks runs with --redact, its own output is discarded, and only these three fields of its
# JSON report are printed.
#
# Exit status: 0 nothing found; 1 a finding, a scan that could not run, or gitleaks missing.
# If gitleaks is missing the commit is REFUSED, not warned about: a warning scrolls past, and a secret
# that reaches a public repository cannot be taken back. The message gives the install command and
# `git commit --no-verify` for the one commit that must go through anyway.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${GOLPO_SECRET_SCAN_ROOT:-$(cd "$HERE/../.." && pwd)}"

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

report="$(mktemp "${TMPDIR:-/tmp}/golpo-secret-scan.XXXXXX")" || {
  echo "secret scan: REFUSED, could not create a temporary file. Retry, or git commit --no-verify" >&2
  exit 1
}
trap 'rm -f "$report"' EXIT

config=()
[ -f "$ROOT/.gitleaks.toml" ] && config=(--config "$ROOT/.gitleaks.toml")

# 99 is the "leaks found" code, so a crash (exit 1 or 2) is not mistaken for a finding or for a clean scan.
err="$(gitleaks git --staged "${config[@]}" --redact --no-banner --no-color --log-level error \
  --exit-code 99 --report-format json --report-path "$report" 2>&1 >/dev/null)"
rc=$?

if [ "$rc" -eq 0 ]; then
  exit 0
fi

if [ "$rc" -ne 99 ]; then
  {
    echo "secret scan: REFUSED, gitleaks could not finish (exit $rc), so the commit was not checked."
    # Its error text can quote a path or a rule, never a staged secret (--redact), and is cut short.
    printf '%s\n' "$err" | head -5 | cut -c1-300
    echo "  Retry; if it keeps failing and this commit must go through: git commit --no-verify"
  } >&2
  exit 1
fi

{
  echo "secret scan: commit REFUSED, staged content looks like a secret (value hidden):"
  # One finding per "{...}" object of the JSON report; only rule, file and line are read from it.
  awk '
    /"RuleID":/    { gsub(/.*"RuleID": *"|",? *$/, ""); rule = $0 }
    /"StartLine":/ { gsub(/[^0-9]/, ""); line = $0 }
    /"File":/      { gsub(/.*"File": *"|",? *$/, ""); file = $0
                     printf "  %s:%s  (%s)\n", file, line, rule }
  ' "$report" | sort -u
  cat <<'MSG'

  Not a secret (an invented value in a test or an example)? Put `gitleaks:allow` in a comment at the end of
  that line, then commit again. A whole fixture file goes in the paths of [[allowlists]] in .gitleaks.toml.
  A real secret: remove it from the file, run `git add` again, and rotate it, since it was typed in a file.
  Only if this one commit must go through unchecked: git commit --no-verify
MSG
} >&2
exit 1
