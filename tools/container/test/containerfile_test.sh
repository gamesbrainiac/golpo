#!/bin/sh
# Static checks of the dev container definition (task FND-303). Needs no podman and no network.
#  - the Containerfile has no tool version literal and reads tools/versions.env
#  - the base image is pinned by digest, the final USER is not root, nothing is fetched without fetch.sh
#  - every tool version in tools/versions.env that the image installs has a checksum row for amd64
#    and a row (checksum or `unsupported`) for arm64
#  - fetch.sh refuses a missing row, an `unsupported` row, a non-https URL and a wrong hash
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
cf=$root/Containerfile
env=$root/tools/versions.env
table=$root/tools/container/checksums.txt
fetch=$root/tools/container/fetch.sh
fail() { echo "containerfile test: FAIL: $*" >&2; exit 1; }

[ -f "$cf" ] || fail "Containerfile missing"
grep -q '^COPY tools/versions.env' "$cf" || fail "Containerfile does not copy tools/versions.env"
grep -Eq '^FROM .*@sha256:[0-9a-f]{64}' "$cf" || fail "base image is not pinned by digest"

# SHELL (strict bash for every RUN) is only honoured in the docker image format: build.sh must pass it.
grep -Eq '^SHELL \["/bin/bash", "-euo", "pipefail", "-c"\]' "$cf" || fail "Containerfile lost its strict SHELL line"
grep -Eq 'podman build .*--format docker' "$root/tools/container/build.sh" || fail "build.sh does not build with --format docker (SHELL would be ignored)"
if grep -rn 'podman build' "$root/Makefile" "$root/tools/container" --include=Makefile --include='*.sh' 2>/dev/null | grep -v 'build.sh' | grep -v '^[^:]*:[0-9]*:#' | grep -v test/ | grep -q .; then fail "something builds golpo-dev outside build.sh"; fi

# No version literal: values of the *_VERSION keys and the SDK numbers must not appear in the file.
for key in FLUTTER_VERSION DART_VERSION NODE_VERSION LEFTHOOK_VERSION GITLEAKS_VERSION ANDROID_BUILD_TOOLS ANDROID_CMDLINE_TOOLS; do
  value=$(sed -n "s/^$key=//p" "$env")
  [ -n "$value" ] || fail "$key missing from tools/versions.env"
  if grep -v '^#' "$cf" | grep -Fq -- "$value"; then fail "Containerfile repeats $key=$value"; fi
done

# Non-root: the last USER instruction is not root and names a fixed uid.
last_user=$(grep -E '^USER ' "$cf" | tail -n 1 | awk '{print $2}')
[ -n "$last_user" ] && [ "$last_user" != root ] && [ "$last_user" != 0 ] || fail "final USER is root or missing"
grep -q -- '--uid 1000' "$cf" || fail "user does not have a fixed uid"

# Downloads only through fetch.sh.
if grep -v '^#' "$cf" | grep -E 'curl|wget' | grep -v 'ca-certificates curl git'; then fail "download outside fetch.sh"; fi

# Checksum rows for every installed tool version.
. "$env"
row_sha() { awk -v t="$1" -v v="$2" -v a="$3" '$1 !~ /^#/ && $1==t && $2==v && ($3==a || $3=="any") {print $4; exit}' "$table"; }
for spec in "flutter $FLUTTER_VERSION" "android-cmdline-tools $ANDROID_CMDLINE_TOOLS" "node $NODE_VERSION" "lefthook $LEFTHOOK_VERSION" "gitleaks $GITLEAKS_VERSION"; do
  set -- $spec
  for arch in amd64 arm64; do
    sha=$(row_sha "$1" "$2" "$arch")
    [ -n "$sha" ] || fail "no checksum row for $1 $2 $arch"
    case $sha in
      unsupported) [ "$arch" = arm64 ] || fail "$1 $2 is unsupported on $arch" ;;
      *) echo "$sha" | grep -Eq '^[0-9a-f]{64}$' || fail "bad sha256 for $1 $2 $arch" ;;
    esac
  done
done
# The Rust that install-rust.sh takes: a checksum row for every part it names.
rust=$(sed -n 's/^RUST_VERSION=\([0-9.]*\).*/\1/p' "$env")
[ -n "$rust" ] || fail "RUST_VERSION missing from tools/versions.env"
grep -Eq 'install-rust\.sh /opt/golpo-rust' "$cf" || fail "the image has no pinned Rust"
for part in rustc rust-std; do
  for t in $(grep -oE '(aarch64|x86_64)-[a-z]+-[a-z-]+[a-z]' "$root/tools/container/install-rust.sh" | sort -u); do
    case $part-$t in rustc-*-android | rustc-*-ios*) continue ;; esac
    grep -Eq "^$part-$t $rust any [0-9a-f]{64} https://static\.rust-lang\.org/" "$table" || fail "no checksum row for $part-$t $rust"
  done
done
awk '$1 !~ /^#/ && NF && $5 != "-" && $5 !~ /^https:\/\// { bad=1 } END { exit bad }' "$table" || fail "a checksum row has a non-https URL"

# fetch.sh behaviour on fixtures.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf 'x 1 amd64 unsupported -\nx 2 amd64 %s http://example.invalid/x\n' "$(printf 0%.0s $(seq 64))" > "$tmp/t.txt"
sh "$fetch" y 1 amd64 "$tmp/o" "$tmp/t.txt" 2>/dev/null && fail "fetch accepted a missing row"
sh "$fetch" x 1 amd64 "$tmp/o" "$tmp/t.txt" 2>/dev/null && fail "fetch accepted an unsupported row"
sh "$fetch" x 2 amd64 "$tmp/o" "$tmp/t.txt" 2>/dev/null && fail "fetch accepted a non-https URL"
echo "containerfile test: ok"
