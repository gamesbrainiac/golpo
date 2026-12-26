#!/bin/sh
# Guardrail (task REF-403): Golpo runs containers with podman only. Fails, listing each offender, when
# the repository's TRACKED files (git ls-files) include
#   - a file that Docker tooling reads: Dockerfile, Dockerfile.*, *.dockerfile, docker-compose.yml/.yaml,
#     compose.yml/.yaml, .dockerignore; or
#   - a line where `docker` or `docker-compose` is used as a command (command position only: start of a
#     line, after ; & | ( ` or $( or after a shell keyword, or after a YAML `key:` or list dash). Prose that
#     names the rule ("never docker", "Docker is never used") does not match.
# openspec/ and this script are not scanned for commands. A path listed in tools/guardrails/no-docker.allow
# (one path per line, with a comment for each entry) is skipped by both checks.
# Runs against the git repository it is invoked in. Without a git repository (the dev container works
# on a copy of the tree with no .git) it scans every file under the script's repository root instead
# (skipping .git, node_modules, .dart_tool, build and .gradle), so it can never pass without scanning.
# It scans .github/ (the workflows) like every other tracked path.
# Usage: sh tools/guardrails/no-docker.sh      (exit 0 clean, 1 offenders, 2 git error)
set -eu

here=$(cd "$(dirname "$0")" && pwd)
if top=$(git rev-parse --show-toplevel 2>/dev/null); then
  mode=git
else
  top=$(cd "$here/../.." && pwd)
  mode=walk
fi
cd "$top"

allow=tools/guardrails/no-docker.allow
self=tools/guardrails/no-docker.sh

# Command position: start of line (optionally indented), after ; & | ( ` or $(, after a shell keyword,
# exec, sudo or xargs, after a YAML `key:`, or after a list dash. Only `docker` or `docker-compose`
# followed by a space or the end of the line count, so image names such as docker.io/... do not match.
pattern='(^|[;&|(`]|[$][(]|[[:space:]](then|do|else|exec|sudo|xargs|time|nohup)|:|^[[:space:]]*-)[[:space:]]*(docker|docker-compose)([[:space:]]|$)'

# True when the path is listed in the allowlist (a line equal to the path; comment lines never match).
allowed() {
  [ -f "$allow" ] && grep -Fxq -- "$1" "$allow"
}

offenders=0
report() {
  echo "no-docker: $1" >&2
  offenders=$((offenders + 1))
}

# 1. Tracked file names that Docker tooling reads.
# The file list: tracked files, or (no git) every file below the root except generated directories.
list_files() {
  if [ "$mode" = git ]; then
    git ls-files
  else
    find . \( -name .git -o -name node_modules -o -name .dart_tool -o -name build -o -name .gradle \) -prune \
      -o -type f -print | sed 's|^\./||'
  fi
}
files=$(list_files)
while IFS= read -r path; do
  base=${path##*/}
  case $base in
    Dockerfile | Dockerfile.* | dockerfile | dockerfile.* | *.dockerfile | *.Dockerfile | \
      docker-compose.yml | docker-compose.yaml | compose.yml | compose.yaml | .dockerignore)
      allowed "$path" || report "Docker file (use a Containerfile): $path"
      ;;
  esac
done <<EOF
$files
EOF

# 2. Tracked text files that invoke docker as a command.
set +e
if [ "$mode" = git ]; then
  hits=$(git grep -n -I -E -e "$pattern" -- . ":(exclude)openspec" ":(exclude)$self" 2>/dev/null)
  rc=$?
else
  hits=$(printf '%s\n' "$files" | grep -v -e '^openspec/' -e "^$self\$" | tr '\n' '\0' \
    | xargs -0 grep -H -n -I -E -e "$pattern" 2>/dev/null)
  rc=0 # xargs returns 123 when any grep call matched nothing; the hits themselves are what count
fi
set -e
case $rc in
  0 | 1) ;;
  *)
    echo "no-docker: git grep failed" >&2
    exit 2
    ;;
esac
while IFS= read -r hit; do
  [ -n "$hit" ] || continue
  path=${hit%%:*}
  allowed "$path" || report "docker command: $hit"
done <<EOF
$hits
EOF

if [ "$offenders" -gt 0 ]; then
  echo "no-docker: $offenders offender(s). Golpo uses podman only: use a Containerfile and podman (see tools/mock-store/README.md)." >&2
  exit 1
fi
echo "no-docker: ok (no docker commands or Docker files among scanned files, $mode mode)"
