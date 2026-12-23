#!/usr/bin/env bash
# Runs INSIDE the container (as uid 1000): refreshes /work from the read-only /src, then runs the
# command. Cached directories in /work (dependencies, build outputs) are kept between runs.
set -euo pipefail
SRC=/src WORK=/work
# Names never copied from the host and never deleted in the work volume.
KEEP=( -name node_modules -o -name .dart_tool -o -name build -o -name .gradle -o -name coverage
       -o -name .flutter-plugins -o -name .flutter-plugins-dependencies -o -name local.properties )
SKIP=( -name .git -o -name '.env' -o -name '.env.*' -o -name .jev -o -name .fvm -o -name .claude -o -name .DS_Store )

start=$SECONDS
# /tmp is a per-tree named volume (a tmpfs filled up: dart test kernels and temp databases are big).
find /tmp -mindepth 1 -delete 2>/dev/null || true
find "$WORK" -mindepth 1 \( "${KEEP[@]}" \) -prune -o \( -type f -o -type l \) -print0 | xargs -0 -r rm -f
(cd "$SRC" && find . \( "${KEEP[@]}" -o "${SKIP[@]}" \) -prune -o \( -type f -o -type l \) -print0) \
  | tar -C "$SRC" --null -T - -cf - | tar -C "$WORK" -xf -
echo "container: synced working tree into $WORK in $((SECONDS - start))s" >&2

cd "$WORK"

# Dependencies are installed inside the container (never taken from the host), once per distinct
# set of pubspec / lock files; the stamps live next to the cached directories.
stamp_run() { # <stamp-file> <hash-input-files...> -- <command...>
  local stamp=$1; shift
  local files=() ; while [[ "$1" != -- ]]; do files+=("$1"); shift; done; shift
  local h; h=$(cat "${files[@]}" | sha256sum | cut -c1-64)
  if [[ -f "$stamp" && "$(cat "$stamp")" == "$h" ]]; then return 0; fi
  local t=$SECONDS
  "$@"; mkdir -p "$(dirname "$stamp")"; echo "$h" > "$stamp"
  echo "container: $* took $((SECONDS - t))s" >&2
}
mapfile -t pubspecs < <(find . \( "${KEEP[@]}" \) -prune -o -name pubspec.yaml -print | sort)
stamp_run .dart_tool/golpo-pub-get.stamp pubspec.lock "${pubspecs[@]}" -- flutter pub get
for lock in $(find . \( -name node_modules -o -name .dart_tool -o -name build \) -prune -o -name package-lock.json -print | sort); do
  d=$(dirname "$lock")
  stamp_run "$d/node_modules/.golpo-npm-ci.stamp" "$lock" "$d/package.json" -- npm --prefix "$d" ci --no-audit --no-fund --loglevel=error
done

set +e
"$@"
code=$?
set -e
if [[ -n "${GOLPO_CONTAINER_EXPORT:-}" ]]; then
  for p in $GOLPO_CONTAINER_EXPORT; do
    if [[ -e "$WORK/$p" ]]; then mkdir -p "/out/$(dirname "$p")" && cp -R "$WORK/$p" "/out/$(dirname "$p")/"; else echo "container: export path missing: $p" >&2; fi
  done
fi
exit "$code"
