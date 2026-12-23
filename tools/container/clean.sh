#!/bin/sh
# Removes only this working tree's golpo-work-<hash> volume (never any other volume).
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
if command -v sha256sum >/dev/null 2>&1; then h=$(printf '%s' "$root" | sha256sum); else h=$(printf '%s' "$root" | shasum -a 256); fi
work="golpo-work-$(printf '%s' "$h" | cut -c1-12)"
podman volume rm "$work" 2>/dev/null && echo "removed $work" || echo "no volume $work"
