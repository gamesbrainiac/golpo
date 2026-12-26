#!/usr/bin/env bash
# Repository settings of the GitHub repository, applied through `gh api` (bootstrap-foundation 7.8, task FND-708).
#
#   bash tools/ci/repo-settings.sh [--dry-run] [--repo OWNER/NAME]     print the calls, change nothing (the default)
#   bash tools/ci/repo-settings.sh --apply [--repo OWNER/NAME]         show the target, ask for a typed confirmation, apply, read back
#
# What it sets:
#   1. squash merging only: allow_squash_merge=true, allow_merge_commit=false, allow_rebase_merge=false
#   2. merged branches are deleted: delete_branch_on_merge=true
#   3. a workflow run started by an outside contributor's pull request waits for the owner's approval:
#      approval_policy=all_external_contributors
# Only the owner runs `--apply`; agents run `--dry-run` and the tests (tools/ci/test/repo-settings.test.mjs, which
# put a fake `gh` first on PATH). Without `--apply` this script never calls `gh` at all, and with `--apply` no call
# that changes anything is made before the owner has typed the repository name.
#
# Endpoints and values, checked against GitHub's REST documentation on 2026-12-26:
#   https://docs.github.com/en/rest/repos/repos#update-a-repository  (PATCH /repos/{owner}/{repo}; GET for the read back)
#   https://docs.github.com/en/rest/actions/permissions#set-the-fork-pr-contributor-approval-permissions-for-a-repository
#     (PUT /repos/{owner}/{repo}/actions/permissions/fork-pr-contributor-approval, body approval_policy, one of
#      first_time_contributors_new_to_github, first_time_contributors, all_external_contributors; GET for the read back)
#   https://cli.github.com/manual/gh_api  (`-X` sets the method; without it `-f`/`-F` would turn a call into a POST)
# The token needs admin rights on the repository (the `repo` scope of a classic token; `gh auth status` shows it).
#
# Exit codes: 0 done (or a dry run), 1 a call failed or the read back differs from what was set, 2 usage, or the
# confirmation was not given.
set -euo pipefail

mode=dry-run
repo=
usage() { sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
while [ $# -gt 0 ]; do
  case $1 in
    --dry-run) mode=dry-run ;;
    --apply) mode=apply ;;
    --repo) [ $# -ge 2 ] || usage; repo=$2; shift ;;
    --repo=*) repo=${1#--repo=} ;;
    *) echo "repo-settings: unknown argument: $1" >&2; usage ;;
  esac
  shift
done

if [ -z "$repo" ]; then
  # From the git remote; no network and no `gh`.
  url=$(git -C "$(dirname "$0")" remote get-url origin 2>/dev/null || true)
  repo=$(printf '%s\n' "$url" | sed -E 's#^(https://github\.com/|git@github\.com:|ssh://git@github\.com/)##; s#\.git$##')
fi
case $repo in
  */*/* | */ | /* | '' | *' '* | *https:* | *git@*) echo "repo-settings: cannot tell the repository (got '$repo'); pass --repo OWNER/NAME" >&2; exit 2 ;;
  */*) ;;
  *) echo "repo-settings: cannot tell the repository (got '$repo'); pass --repo OWNER/NAME" >&2; exit 2 ;;
esac

# The calls that change something, and the reads that follow them.
patch_args=(-F allow_squash_merge=true -F allow_merge_commit=false -F allow_rebase_merge=false -F delete_branch_on_merge=true)
put_args=(-f approval_policy=all_external_contributors)
repo_path="repos/$repo"
approval_path="repos/$repo/actions/permissions/fork-pr-contributor-approval"
repo_jq='"\(.allow_squash_merge) \(.allow_merge_commit) \(.allow_rebase_merge) \(.delete_branch_on_merge)"'
expected_repo='true false false true'
expected_policy=all_external_contributors

show_calls() {
  echo "gh api -X PATCH $repo_path ${patch_args[*]}"
  echo "gh api -X PUT $approval_path ${put_args[*]}"
  echo "gh api $repo_path --jq '$repo_jq'    (read back)"
  echo "gh api $approval_path --jq .approval_policy    (read back)"
}

if [ "$mode" = dry-run ]; then
  echo "repo-settings: dry run for $repo; no call is made and nothing is changed. The calls of --apply would be:"
  show_calls
  echo "Apply them with: bash tools/ci/repo-settings.sh --apply --repo $repo"
  exit 0
fi

command -v gh >/dev/null || { echo "repo-settings: gh is not installed" >&2; exit 1; }

# Reads only (GET): the repository that gh really reaches, and its settings now.
full=$(gh api "$repo_path" --jq .full_name) || { echo "repo-settings: cannot read $repo (is gh logged in with admin rights?)" >&2; exit 1; }
echo "repo-settings: target repository: $full"
before=$(gh api "$repo_path" --jq "$repo_jq") || exit 1
before_policy=$(gh api "$approval_path" --jq .approval_policy) || exit 1
echo "now:     squash/merge-commit/rebase/delete-branch = $before; outside contributor approval = $before_policy"
echo "will be: squash/merge-commit/rebase/delete-branch = $expected_repo; outside contributor approval = $expected_policy"
show_calls | sed -n '1,2p'
printf 'Type the repository name (%s) to apply these settings: ' "$full"
answer=
read -r answer || true
if [ "$answer" != "$full" ]; then
  echo "repo-settings: not confirmed; nothing was changed" >&2
  exit 2
fi

gh api -X PATCH "$repo_path" "${patch_args[@]}" >/dev/null || { echo "repo-settings: the PATCH failed" >&2; exit 1; }
gh api -X PUT "$approval_path" "${put_args[@]}" >/dev/null || { echo "repo-settings: the PUT failed" >&2; exit 1; }

after=$(gh api "$repo_path" --jq "$repo_jq") || exit 1
after_policy=$(gh api "$approval_path" --jq .approval_policy) || exit 1
status=0
if [ "$after" != "$expected_repo" ]; then
  echo "repo-settings: FAIL: read back '$after', expected '$expected_repo' (squash, merge commit, rebase, delete branch)" >&2
  status=1
fi
if [ "$after_policy" != "$expected_policy" ]; then
  echo "repo-settings: FAIL: read back approval policy '$after_policy', expected '$expected_policy'" >&2
  status=1
fi
[ "$status" -eq 0 ] && echo "repo-settings: applied and read back: squash merge only, merged branches deleted, outside contributors need approval"
exit "$status"
