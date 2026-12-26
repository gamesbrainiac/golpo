#!/bin/sh
# A fake `gh` for tools/ci/test/repo-settings.test.mjs. Logs every call (one line) to $FAKE_GH_LOG and keeps the
# "repository" in $FAKE_GH_STATE (one line: squash merge-commit rebase delete-branch) and $FAKE_GH_STATE.policy.
# FAKE_GH_IGNORE_WRITES=1 makes writes succeed without changing anything (so the read back differs).
echo "$*" >>"$FAKE_GH_LOG"
[ "$1" = api ] || { echo "fake gh: only api" >&2; exit 64; }
shift
method=GET
path=
jq=
while [ $# -gt 0 ]; do
  case $1 in
    -X | --method) method=$2; shift ;;
    --jq) jq=$2; shift ;;
    -F | -f) fields="$fields $2"; shift ;;
    -*) ;;
    *) path=$1 ;;
  esac
  shift
done
state=$FAKE_GH_STATE
case "$method $path" in
  "GET repos/o/r")
    case $jq in
      .full_name) echo o/r ;;
      *) cat "$state" ;;
    esac ;;
  "GET repos/o/r/actions/permissions/fork-pr-contributor-approval") cat "$state.policy" ;;
  "PATCH repos/o/r")
    [ -n "$FAKE_GH_IGNORE_WRITES" ] || echo "true false false true" >"$state" ;;
  "PUT repos/o/r/actions/permissions/fork-pr-contributor-approval")
    [ -n "$FAKE_GH_IGNORE_WRITES" ] || echo all_external_contributors >"$state.policy" ;;
  *) echo "fake gh: unexpected call: $method $path" >&2; exit 65 ;;
esac
