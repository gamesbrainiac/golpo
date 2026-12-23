#!/bin/sh
# Tests tools/guardrails/no-docker.sh in throwaway git repositories. Needs no podman and no network.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
guard=$here/../no-docker.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "no-docker test: FAIL: $*" >&2
  exit 1
}

# Planted offenders are written with printf so that this file itself never holds a docker command
# at the start of a line (the guard scans this file too; see no-docker.allow).
docker_cmd='docker'
new_repo() {
  rm -rf "$1"
  mkdir -p "$1/tools/mock-store" "$1/tools/guardrails" "$1/openspec/changes/x"
  git -C "$1" init -q
}

# Planted repository: a Dockerfile, a script calling the docker command, a Makefile recipe and a
# compose file. Prose that states the rule and openspec text must not be reported.
planted="$tmp/planted"
new_repo "$planted"
printf 'FROM node:24\n' > "$planted/tools/mock-store/Dockerfile"
printf '#!/bin/sh\n%s run -p 8443:8443 mock-store\n' "$docker_cmd" > "$planted/tools/mock-store/run.sh"
printf 'start:\n\t%s build -t x .\n' "$docker_cmd" > "$planted/Makefile"
printf 'services: {}\n' > "$planted/docker-compose.yml"
printf 'Never use %s; Docker is never used here.\n' "$docker_cmd" > "$planted/README.md"
printf 'only mentioned: %s build\n' "$docker_cmd" > "$planted/openspec/changes/x/notes.md"
git -C "$planted" add -A

set +e
out=$(cd "$planted" && sh "$guard" 2>&1)
code=$?
set -e
[ "$code" -eq 1 ] || fail "planted repository: expected exit 1, got $code. output: $out"
for needle in tools/mock-store/Dockerfile tools/mock-store/run.sh Makefile docker-compose.yml; do
  case $out in
    *"$needle"*) ;;
    *) fail "planted repository: output does not name $needle. output: $out" ;;
  esac
done
case $out in
  *"command: README.md"* | *"command: openspec/"*) fail "prose or openspec text was reported. output: $out" ;;
esac

# Clean repository: a Containerfile and podman commands pass.
clean="$tmp/clean"
new_repo "$clean"
printf 'FROM node:24\n' > "$clean/tools/mock-store/Containerfile"
printf '#!/bin/sh\npodman run -d golpo-mock-store\n' > "$clean/tools/mock-store/run.sh"
printf 'start:\n\tpodman build -t x .\n' > "$clean/Makefile"
printf 'The image name docker.io/library/node is a registry path, not a command.\n' > "$clean/NOTES.md"
git -C "$clean" add -A

set +e
out=$(cd "$clean" && sh "$guard" 2>&1)
code=$?
set -e
[ "$code" -eq 0 ] || fail "clean repository: expected exit 0, got $code. output: $out"

# CircleCI's container executor is spelled with the YAML key `docker:`: that must pass, while a docker
# command line in the same file must fail.
ci="$tmp/ci"
new_repo "$ci"
mkdir -p "$ci/.circleci"
printf 'jobs:\n  check:\n    %s:\n      - image: debian@sha256:00\n    steps:\n      - run: make check\n' "$docker_cmd" > "$ci/.circleci/config.yml"
git -C "$ci" add -A
set +e
out=$(cd "$ci" && sh "$guard" 2>&1)
code=$?
set -e
[ "$code" -eq 0 ] || fail "the docker: executor key must pass, got $code. output: $out"
printf '      - run: %s run --rm x\n' "$docker_cmd" >> "$ci/.circleci/config.yml"
git -C "$ci" add -A
set +e
out=$(cd "$ci" && sh "$guard" 2>&1)
code=$?
set -e
[ "$code" -eq 1 ] || fail "a docker run line in .circleci must fail, got $code. output: $out"
case $out in *".circleci/config.yml"*) ;; *) fail "output does not name .circleci/config.yml. output: $out" ;; esac

# No git (the dev container copy has no .git): the guard walks the files and must still catch offenders.
walk="$tmp/walk"
mkdir -p "$walk/tools/guardrails" "$walk/.circleci" "$walk/node_modules/x"
cp "$guard" "$walk/tools/guardrails/no-docker.sh"
printf 'steps:\n  - run: make check\n' > "$walk/.circleci/config.yml"
printf '%s run x\n' "$docker_cmd" > "$walk/node_modules/x/ignored.sh"
set +e
out=$(cd "$walk" && sh tools/guardrails/no-docker.sh 2>&1)
code=$?
set -e
[ "$code" -eq 0 ] || fail "no-git clean tree: expected exit 0, got $code. output: $out"
case $out in *"walk mode"*) ;; *) fail "no-git run did not use walk mode. output: $out" ;; esac
printf 'jobs:\n  a:\n    steps:\n      - run: %s build .\n' "$docker_cmd" > "$walk/.circleci/config.yml"
set +e
out=$(cd "$walk" && sh tools/guardrails/no-docker.sh 2>&1)
code=$?
set -e
[ "$code" -eq 1 ] || fail "no-git planted .circleci docker: expected exit 1, got $code. output: $out"
case $out in *".circleci/config.yml"*) ;; *) fail "no-git output does not name .circleci/config.yml. output: $out" ;; esac

echo "no-docker test: PASS (planted offenders fail, clean repository passes, no-git walk mode scans)"
