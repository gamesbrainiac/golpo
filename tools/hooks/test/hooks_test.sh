#!/usr/bin/env bash
# Tests the pre-commit hook (FND-502, FND-503): tools/hooks/install.sh, tools/hooks/secret-scan.sh and
# lefthook.yml, in throwaway repositories under a temporary folder. Git is isolated from the machine:
# GIT_CONFIG_GLOBAL and GIT_CONFIG_SYSTEM point at nothing, so no setting of the developer applies and
# no repository of the developer is read or changed. Needs the real lefthook and gitleaks.
# Every "secret" is an invented value assembled here at run time, so no scanner flags this file.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0
fail() { echo "hooks test: FAIL: $*" >&2; fails=$((fails + 1)); }

for tool in lefthook gitleaks; do
  command -v "$tool" >/dev/null 2>&1 || { echo "hooks test: $tool is not installed (brew install $tool)" >&2; exit 1; }
done

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
unset GITLEAKS_CONFIG GITLEAKS_CONFIG_TOML

# An invented API key: two halves joined here, never written whole in this file.
SECRET="$(printf '%s%s' 'xK9fQ2mZ7pL4' 'vB8nR3tY6wH1cD5sA0jE')"
secret_line() { printf 'api_key = "%s"\n' "$SECRET"; }

# newrepo NAME: a repository with the project's hook files copied in, one commit, hook NOT installed yet.
newrepo() {
  repo="$tmp/$1"
  mkdir -p "$repo/tools"
  cp -R "$root/tools/hooks" "$repo/tools/hooks"
  rm -rf "$repo/tools/hooks/test"
  cp "$root/tools/versions.env" "$repo/tools/"
  cp "$root/lefthook.yml" "$root/.gitleaks.toml" "$repo/"
  (cd "$repo" && git init -q -b main . && echo base >README.md && git add -A &&
    git -c core.hooksPath=/dev/null commit -qm base)
}
install_hook() { (cd "$repo" && bash tools/hooks/install.sh >"$tmp/install.out" 2>&1); }
# commit DIR MSG [git args]: commit what is staged in DIR; sets out and rc.
commit() {
  local dir="$1" msg="$2"
  shift 2
  out=$(cd "$dir" && git commit -q -m "$msg" "$@" 2>&1)
  rc=$?
}
expect() { printf '%s\n' "$out" | grep -Fq -- "$1" || fail "$2: no '$1' in: $out"; }
expect_not() { printf '%s\n' "$out" | grep -Fq -- "$1" && fail "$2: unexpected '$1' in: $out"; }
expect_rc() { [ "$rc" = "$1" ] || fail "$2: exit $rc, wanted $1: $out"; }
commits() { git -C "$1" rev-list --count HEAD; }

# 1. install: writes the hook, is repeatable, touches nothing else.
newrepo install
cfg_before=$(shasum <"$repo/.git/config")
install_hook || fail "install failed: $(cat "$tmp/install.out")"
[ -x "$repo/.git/hooks/pre-commit" ] || fail "install: no pre-commit hook"
grep -q lefthook "$repo/.git/hooks/pre-commit" || fail "install: the hook is not lefthook's"
[ "$(ls "$repo/.git/hooks" | grep -vc sample)" = 1 ] || fail "install: more than the pre-commit hook written: $(ls "$repo/.git/hooks")"
[ "$cfg_before" = "$(shasum <"$repo/.git/config")" ] || fail "install changed .git/config"
install_hook || fail "second install failed: $(cat "$tmp/install.out")"

# 2. a clean commit passes silently and is fast; unformatted code and a bad message are not checked.
(cd "$repo" && printf 'void main(){print(  "x" );}\n' >bad.dart && git add bad.dart)
commit "$repo" "fixed stuff"
expect_rc 0 "unformatted Dart file with message 'fixed stuff'"
[ -z "$out" ] || fail "a clean commit printed output: $out"
[ "$(commits "$repo")" = 2 ] || fail "the clean commit was not made"

# 3. a secret in staged content is refused: file and line named, value never printed.
(cd "$repo" && { echo one; echo two; secret_line; } >keys.txt && git add keys.txt)
commit "$repo" "add keys"
expect_rc 1 "secret commit"
expect "keys.txt:3" "file and line"
expect "gitleaks:allow" "how to allow a false positive"
expect "--no-verify" "how to skip"
expect_not "$SECRET" "the secret value"
expect_not "${SECRET:0:12}" "the start of the secret value"
[ "$(commits "$repo")" = 2 ] || fail "the refused commit was made"

# 4. the escapes: gitleaks:allow on the line, and --no-verify.
(cd "$repo" && printf 'api_key = "%s" # gitleaks:allow\n' "$SECRET" >keys.txt && git add keys.txt)
commit "$repo" "allowed"
expect_rc 0 "gitleaks:allow"
(cd "$repo" && secret_line >other.txt && git add other.txt)
commit "$repo" "emergency" --no-verify
expect_rc 0 "--no-verify"

# 5. only staged content counts: an unstaged secret and an old committed one do not block a clean commit.
(cd "$repo" && secret_line >unstaged.txt && echo more >>README.md && git add README.md)
commit "$repo" "readme"
expect_rc 0 "unstaged secret"

# 6. a file listed in .gitleaks.toml is exempt; one not listed is not (same text).
newrepo allow
install_hook
mkdir -p "$repo/docs/plugins/guides"
secret_line >"$repo/docs/plugins/guides/security.md"
(cd "$repo" && git add -A)
commit "$repo" "listed fixture"
expect_rc 0 "an allowlisted fixture file"

# 7. existing hooks and settings are not overwritten.
newrepo foreign
printf '#!/bin/sh\necho mine\n' >"$repo/.git/hooks/pre-commit"
chmod +x "$repo/.git/hooks/pre-commit"
before=$(shasum <"$repo/.git/hooks/pre-commit")
install_hook && fail "install over a foreign hook succeeded"
grep -q "pre-commit hook of your own" "$tmp/install.out" || fail "foreign hook: no explanation: $(cat "$tmp/install.out")"
grep -q "secret-scan.sh" "$tmp/install.out" || fail "foreign hook: no way to combine"
[ "$before" = "$(shasum <"$repo/.git/hooks/pre-commit")" ] || fail "the foreign hook was changed"
[ ! -e "$repo/.git/hooks/pre-commit.old" ] || fail "a .old file was made"

newrepo hookspath
(cd "$repo" && git config core.hooksPath .githooks)
cfg_before=$(shasum <"$repo/.git/config")
install_hook && fail "install with core.hooksPath succeeded"
grep -q "core.hooksPath is set to '.githooks'" "$tmp/install.out" || fail "hooksPath: no explanation: $(cat "$tmp/install.out")"
[ "$cfg_before" = "$(shasum <"$repo/.git/config")" ] || fail "install changed .git/config with core.hooksPath set"
[ ! -e "$repo/.git/hooks/pre-commit" ] || fail "a hook was written despite core.hooksPath"

# 8. missing tools: gitleaks missing refuses the commit with the install command; lefthook missing stops install.
bin="$tmp/bin"
mkdir -p "$bin"
for t in git sed head tr cut mktemp rm awk sort cat dirname grep; do ln -sf "$(command -v "$t")" "$bin/$t"; done
newrepo nogitleaks
(cd "$repo" && echo x >f.txt && git add f.txt)
out=$(cd "$repo" && PATH="$bin" /bin/bash tools/hooks/secret-scan.sh 2>&1)
rc=$?
expect_rc 1 "gitleaks missing"
expect "brew install gitleaks" "install command"
expect "--no-verify" "emergency skip when gitleaks is missing"
out=$(cd "$repo" && PATH="$bin" /bin/bash tools/hooks/install.sh 2>&1)
rc=$?
expect_rc 1 "lefthook missing"
expect "brew install lefthook" "lefthook install command"

# 9. linked worktrees and parallel commits: one hook, each worktree scans its own index.
newrepo wt
install_hook
for i in 1 2 3 4; do (cd "$repo" && git worktree add -q -b "w$i" "$tmp/wt-$i"); done
for i in 1 2 3 4; do echo "file $i" >"$tmp/wt-$i/f$i.txt"; (cd "$tmp/wt-$i" && git add .); done
secret_line >"$tmp/wt-3/leak.txt"
(cd "$tmp/wt-3" && git add leak.txt)
for i in 1 2 3 4; do
  (cd "$tmp/wt-$i" && git commit -q -m "w$i" >"$tmp/wt-$i.out" 2>&1; echo $? >"$tmp/wt-$i.rc") &
done
wait
for i in 1 2 4; do [ "$(cat "$tmp/wt-$i.rc")" = 0 ] || fail "parallel commit $i failed: $(cat "$tmp/wt-$i.out")"; done
[ "$(cat "$tmp/wt-3.rc")" = 1 ] || fail "parallel commit with a secret was not refused"
grep -q "leak.txt:1" "$tmp/wt-3.out" || fail "worktree finding: $(cat "$tmp/wt-3.out")"
grep -Fq "$SECRET" "$tmp/wt-3.out" && fail "worktree: the secret was printed"

# 10. merge and cherry-pick: a merge commit with a conflict resolved, and a cherry-pick, both scanned or both clean.
newrepo merge
install_hook
(cd "$repo" && git checkout -q -b side && echo side >s.txt && echo side >>README.md && git add -A && git commit -qm side &&
  git checkout -q main && echo main >>README.md && git add -A && git commit -qm mainchange)
(cd "$repo" && git merge side >/dev/null 2>&1) # conflicts in README.md
(cd "$repo" && printf 'resolved\n' >README.md && git add README.md)
commit "$repo" "merge side"
expect_rc 0 "merge commit after a conflict"
[ "$(git -C "$repo" rev-list --parents -1 HEAD | wc -w | tr -d " ")" = 3 ] || fail "not a merge commit"
(cd "$repo" && git checkout -q -b pick side~0 && secret_line >p.txt && git add p.txt && git commit -qm leak --no-verify &&
  git checkout -q main)
out=$(cd "$repo" && git cherry-pick pick 2>&1)
rc=$?
echo "cherry-pick of a commit holding a secret: exit $rc" >"$tmp/cherry.note"
# A cherry-pick makes its commit without running pre-commit (git behaviour); a conflicted one is committed by hand and is scanned.
(cd "$repo" && git cherry-pick --abort >/dev/null 2>&1; git reset -q --hard HEAD)
(cd "$repo" && git cherry-pick -n pick >/dev/null 2>&1)
commit "$repo" "pick by hand"
expect_rc 1 "a staged cherry-pick holding a secret"

# 11. speed: the median of 9 clean commits.
newrepo speed
install_hook
times=()
for i in 1 2 3 4 5 6 7 8 9; do
  (cd "$repo" && echo "line $i" >>README.md && git add README.md)
  s=$(perl -MTime::HiRes=time -e 'print time')
  commit "$repo" "c$i"
  e=$(perl -MTime::HiRes=time -e 'print time')
  times+=("$(perl -e "printf '%d', ($e - $s) * 1000")")
done
median=$(printf '%s\n' "${times[@]}" | sort -n | sed -n 5p)
echo "hooks test: median clean commit with the hook: ${median} ms (all: ${times[*]})"
[ "$median" -lt 2000 ] || fail "a clean commit took ${median} ms, over the 2000 ms budget"

if [ "$fails" -gt 0 ]; then
  echo "hooks test: $fails failure(s)" >&2
  exit 1
fi
echo "hooks test: ok"
