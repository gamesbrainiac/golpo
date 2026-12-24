#!/bin/sh
# Tests ensure-image.sh and run.sh (task FND-304) against a fake podman: no podman, no network.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
log=$tmp/podman.log
cat > "$tmp/bin/podman" <<'FAKE'
#!/bin/sh
echo "$*" >> "$FAKE_PODMAN_LOG"
case "$1" in
  info) [ "${FAKE_PODMAN_DOWN:-}" != 1 ] ;;
  image) echo "${FAKE_PODMAN_LABEL:-}" ;;
  build|run) exit 0 ;;
  *) exit 0 ;;
esac
FAKE
cat > "$tmp/bin/docker" <<'FAKE'
#!/bin/sh
echo "docker was invoked" >> "$FAKE_PODMAN_LOG"; exit 99
FAKE
chmod +x "$tmp/bin/podman" "$tmp/bin/docker"
export FAKE_PODMAN_LOG=$log
fail() { echo "container run test: FAIL: $*" >&2; exit 1; }
reset() { : > "$log"; }
want=$(sh "$root/tools/container/inputs-hash.sh")

# 1. podman missing: clear error, exit 1. (Only system dirs on PATH.)
if out=$(PATH=/usr/bin:/bin sh -c 'command -v podman >/dev/null && exit 3; exec sh "$0"' "$root/tools/container/ensure-image.sh" 2>&1); then fail "no podman should fail"; else
  case $out in *"podman is not installed"*) ;; *) fail "no podman message: $out" ;; esac
fi

# 2. machine not running: clear error, never starts it.
reset
if out=$(PATH="$tmp/bin:$PATH" FAKE_PODMAN_DOWN=1 sh "$root/tools/container/ensure-image.sh" 2>&1); then fail "down machine should fail"; fi
case $out in *"never starts or changes"*) ;; *) fail "down machine message: $out" ;; esac
! grep -q 'machine' "$log" || fail "ensure-image touched the podman machine"
! grep -q '^build' "$log" || fail "built while the engine was down"

# 3. image missing or unlabelled, stale label: builds; matching label: does not.
for label in "" "<no value>" "deadbeef"; do
  reset; PATH="$tmp/bin:$PATH" FAKE_PODMAN_LABEL="$label" sh "$root/tools/container/ensure-image.sh" >/dev/null 2>&1
  grep -q '^build --format docker -t golpo-dev .*--label dev.golpo.inputs-hash='"$want" "$log" || fail "no build for label '$label'"
done
reset; PATH="$tmp/bin:$PATH" FAKE_PODMAN_LABEL="$want" sh "$root/tools/container/ensure-image.sh" >/dev/null 2>&1
! grep -q '^build' "$log" || fail "rebuilt a current image"

# 3b. GOLPO_CONTAINER_NO_BUILD=1: missing or stale image fails without building; current image is fine.
for label in "" "deadbeef"; do
  reset
  if out=$(PATH="$tmp/bin:$PATH" GOLPO_CONTAINER_NO_BUILD=1 FAKE_PODMAN_LABEL="$label" sh "$root/tools/container/ensure-image.sh" 2>&1); then fail "NO_BUILD built or passed for label '$label'"; fi
  case $out in *"forbids building"*) ;; *) fail "NO_BUILD message: $out" ;; esac
  ! grep -q '^build' "$log" || fail "NO_BUILD still built"
done
PATH="$tmp/bin:$PATH" GOLPO_CONTAINER_NO_BUILD=1 FAKE_PODMAN_LABEL="$want" sh "$root/tools/container/ensure-image.sh" >/dev/null 2>&1 || fail "NO_BUILD failed on a current image"

# 3c. the scenario steps are opt-in and set NO_BUILD.
grep -q "GOLPO_CONTAINER_SCENARIOS" "$root/tools/test/steps/dev-environment.steps.js" || fail "scenario is not opt-in"
grep -q "GOLPO_CONTAINER_NO_BUILD: '1'" "$root/tools/test/steps/dev-environment.steps.js" || fail "scenario does not forbid builds"

# 4. run.sh: container flags, allowlisted environment only, docker never called.
reset
PATH="$tmp/bin:$PATH" FAKE_PODMAN_LABEL="$want" GOLPO_CHECK_STEPS=trace SECRET_TOKEN=hunter2 \
  sh "$root/tools/container/run.sh" make check >/dev/null 2>&1 || fail "run.sh failed"
runline=$(grep '^run ' "$log")
for need in '--rm' '--userns=keep-id:uid=1000,gid=1000' '--cap-drop=all' 'no-new-privileges' '--read-only' \
  '-e GOLPO_IN_CONTAINER=1' '-e GOLPO_CHECK_STEPS' ':/src:ro,Z' ':/work ' 'golpo-dev bash /src/tools/container/entry.sh make check'; do
  case $runline in *"$need"*) ;; *) fail "run line lacks '$need': $runline" ;; esac
done
for bad in '--privileged' '--network' 'SECRET_TOKEN' 'hunter2' ' -e ARGS' ' -e PLUGINS' 'docker'; do
  case $runline in *"$bad"*) fail "run line has '$bad': $runline" ;; esac
done
! grep -q 'docker was invoked' "$log" || fail "docker was invoked"
# the work volume name is stable per tree and prefixed golpo-work-
case $runline in *' -v golpo-work-'*) ;; *) fail "work volume not named golpo-work-*: $runline" ;; esac

# 5. container-build-android-<flavour>: exports the flavour's APK path to the host out dir, SDK
# volume, heap override; no flavour and an unknown one are refused before podman runs.
reset
apk=$(sed -n 's/^APK_DEBUG_PATH_STORE=//p' "$root/tools/versions.env")
PATH="$tmp/bin:$PATH" FAKE_PODMAN_LABEL="$want" sh "$root/tools/container/build-android.sh" store >/dev/null 2>&1 || fail "build-android.sh store failed"
runline=$(grep '^run ' "$log")
for need in '-e GOLPO_GRADLE_JVMARGS' '-e GOLPO_CONTAINER_EXPORT' '-v golpo-android-sdk:/opt/android-sdk' '-v golpo-flutter-packages:/opt/flutter/packages' ':/out:Z' 'entry.sh make build-android-store'; do
  case $runline in *"$need"*) ;; *) fail "build-android run line lacks '$need': $runline" ;; esac
done
case $runline in *"$root/app/build"*) fail "build-android mounts the host app/build" ;; esac
[ -d "$root/build/container-out" ] || fail "no build/container-out dir"
# the export value is the one path from versions.env (read in the container by entry.sh)
[ -n "$apk" ] || fail "APK_DEBUG_PATH_STORE empty"
for flavour in '' beta; do
  reset
  out=$(PATH="$tmp/bin:$PATH" FAKE_PODMAN_LABEL="$want" sh "$root/tools/container/build-android.sh" $flavour 2>&1) && fail "build-android.sh '$flavour' succeeded"
  case $out in *'valid flavours: store, open'*) ;; *) fail "build-android.sh '$flavour' does not list the flavours: $out" ;; esac
  ! grep -q '^run ' "$log" || fail "podman ran for flavour '$flavour'"
done
reset
PATH="$tmp/bin:$PATH" FAKE_PODMAN_LABEL="$want" sh "$root/tools/container/run.sh" make check >/dev/null 2>&1
case $(grep '^run ' "$log") in *golpo-android-sdk*|*JVMARGS*) fail "plain run.sh leaks the SDK volume or heap" ;; esac

echo "container run test: PASS"
