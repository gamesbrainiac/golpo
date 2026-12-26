#!/bin/sh
# Installs the pinned Flutter and Node on a plain Debian 12 container, for the GitHub Actions jobs
# (.github/actions/toolchain; the full `make check` runs locally).
# CI does not use podman (owner decision 2026-12-23: podman is for local runs); this script is the
# CI counterpart of the Containerfile and uses the same inputs: tools/versions.env for every
# version and tools/container/fetch.sh + checksums.txt for every download (SHA-256 verified).
# It leaves out what `make check` does not use: the JDK, the Android SDK, gitleaks and lefthook.
# Run as root from the repository root. Idempotent: skips a tool whose directory is already there
# (restored from the CI cache).
# Usage: sh tools/ci/install-toolchain.sh
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
. "$root/tools/versions.env"
export DEBIAN_FRONTEND=noninteractive

apt-get update
apt-get install -y --no-install-recommends \
  bash ca-certificates curl git make unzip xz-utils zip libsqlite3-0 clang lld libc6-dev
rm -rf /var/lib/apt/lists/*
# Repo scripts run with `sh` use `set -o pipefail`, as on macOS where sh is bash (dash rejects it).
ln -sf /bin/bash /bin/sh

# Tests must not run as root (permission checks behave differently): same uid as the dev image.
id golpo >/dev/null 2>&1 || {
  groupadd --gid 1000 golpo
  useradd --uid 1000 --gid 1000 --create-home --home-dir /home/golpo --shell /bin/bash golpo
}

arch=$(dpkg --print-architecture)
tmp=$(mktemp -d)
if [ ! -x /opt/node/bin/node ]; then
  sh "$root/tools/container/fetch.sh" node "$NODE_VERSION" "$arch" "$tmp/node.tar.xz"
  mkdir -p /opt/node && tar -xJf "$tmp/node.tar.xz" -C /opt/node --strip-components=1
fi
if [ ! -x /opt/flutter/bin/flutter ]; then
  sh "$root/tools/container/fetch.sh" flutter "$FLUTTER_VERSION" "$arch" "$tmp/flutter.tar.xz"
  mkdir -p /opt/flutter && tar -xJf "$tmp/flutter.tar.xz" -C /opt/flutter --strip-components=1 --no-same-owner
fi
rm -rf "$tmp"
mkdir -p /home/golpo/.pub-cache /home/golpo/.npm
chown -R golpo:golpo /opt/flutter /home/golpo
git config --system --add safe.directory /opt/flutter
git config --system --add safe.directory "$root"
echo "ci: toolchain ready (node $(/opt/node/bin/node --version), flutter $FLUTTER_VERSION)"
