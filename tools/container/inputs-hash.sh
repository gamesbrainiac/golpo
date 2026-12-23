#!/bin/sh
# Prints the content hash of the files the dev image is built from: the Containerfile,
# tools/versions.env and the top-level files of tools/container (not its test/ directory).
# build.sh stores it as the image label dev.golpo.inputs-hash; ensure-image.sh compares it.
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
if command -v sha256sum >/dev/null 2>&1; then sum() { sha256sum; }; else sum() { shasum -a 256; }; fi
{
  for f in Containerfile tools/versions.env tools/container/*; do
    [ -f "$f" ] && { printf '%s\n' "$f"; cat "$f"; }
  done
} | sum | awk '{print $1}'
