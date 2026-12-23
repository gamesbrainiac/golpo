#!/bin/sh
# Keeps tools/ci/install-toolchain.sh (CI) from drifting away from the Containerfile (local image),
# task FND-714. Static, no network, no podman:
#  - the script contains no version number: every tool version comes from tools/versions.env
#  - every download goes through tools/container/fetch.sh (no curl or wget of its own)
#  - every apt package the script installs is also installed by the Containerfile
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
script=$root/tools/ci/install-toolchain.sh
cf=$root/Containerfile
fail() { echo "ci toolchain test: FAIL: $*" >&2; exit 1; }
[ -f "$script" ] || fail "install-toolchain.sh missing"

code=$(grep -v '^[[:space:]]*#' "$script")
. "$root/tools/versions.env"
for key in FLUTTER_VERSION NODE_VERSION; do
  eval "v=\$$key"
  printf '%s\n' "$code" | grep -Fq -- "$v" && fail "script repeats $key=$v"
  printf '%s\n' "$code" | grep -q "\$$key" || fail "script does not use \$$key"
done
if printf '%s\n' "$code" | grep -E '(^|[^A-Za-z0-9_.-])[0-9]+\.[0-9]+\.[0-9]+'; then fail "script holds a version-like number"; fi
printf '%s\n' "$code" | grep -Eq '\b(curl|wget)\b[^|]*(http|-o|-O)' && fail "script downloads without fetch.sh"
n=$(printf '%s\n' "$code" | grep -c 'tools/container/fetch.sh') || true
[ "$n" -ge 2 ] || fail "expected node and flutter to be fetched through fetch.sh (found $n)"

# apt packages: words after `apt-get install` (continuation lines joined), minus options.
packages() {
  grep -v '^[[:space:]]*#' "$1" | sed -e ':a' -e '/\\$/N; s/\\\n//; ta' \
    | grep -E 'apt-get install' | sed -e 's/.*apt-get install//' -e 's/&&.*//' \
    | tr -s ' \t' '\n\n' | grep -v '^-' | grep -v '^$' | grep -v '\$' | tr -d '"' | sort -u
}
script_pkgs=$(packages "$script")
cf_pkgs=$(packages "$cf")
[ -z "${CI_TEST_DEBUG:-}" ] || echo "pkgs: $(echo $script_pkgs)"
[ -n "$script_pkgs" ] || fail "found no apt packages in the script"
for p in $script_pkgs; do
  printf '%s\n' "$cf_pkgs" | grep -Fxq -- "$p" || fail "apt package $p is not in the Containerfile"
done
echo "ci toolchain test: ok"
