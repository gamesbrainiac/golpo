#!/usr/bin/env bash
# Tests tools/doctor/doctor.sh (FND-302) with fake binaries on a temporary PATH: no real toolchain,
# no network, nothing installed. The doctor runs against the real pins of this repository.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0
fail() { echo "doctor test: FAIL: $*" >&2; fails=$((fails + 1)); }

pin() { sed -n "s/^$1=\\([^#]*\\).*/\\1/p" "$root/tools/versions.env" | head -1 | tr -d ' '; }
FLUTTER=$(sed -n 's/.*"flutter"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$root/.fvmrc")
DART=$(pin DART_VERSION)
NODE=$(pin NODE_VERSION)
JDK=$(pin JDK_VERSION)
LEFTHOOK=$(pin LEFTHOOK_VERSION)
GITLEAKS=$(pin GITLEAKS_VERSION)

# A fresh bin folder per case. fake NAME BODY writes an executable shell script.
newcase() {
  case_dir="$tmp/case-$1"
  bin="$case_dir/bin"
  mkdir -p "$bin" "$case_dir/home"
  # Every tool the doctor looks for gets a good fake, so the real machine never leaks in.
  fake node "echo v$NODE"
  fake npm "echo 11.0.0"
  fake git "echo git version 2.50.0"
  fake java "echo 'openjdk version \"$JDK.0.1\" 2025-01-01' >&2"
  fake podman "echo podman version 5.0.0"
  fake lefthook "echo $LEFTHOOK"
  fake gitleaks "echo $GITLEAKS"
  fake xcodebuild "printf 'Xcode 99.0\nBuild version 1\n'"
  fake uname "echo Darwin"
}
fake() { printf '#!/bin/sh\n%s\n' "$2" >"$bin/$1"; chmod +x "$bin/$1"; }
# A fake Flutter SDK folder whose bin/flutter exists and whose version is in bin/cache/flutter.version.json.
fake_sdk() { # DIR FLUTTER_VERSION DART_VERSION
  mkdir -p "$1/bin/cache"
  printf '#!/bin/sh\necho "fake flutter must not run when the SDK folder can be read" >&2; exit 97\n' >"$1/bin/flutter"
  chmod +x "$1/bin/flutter"
  printf '{\n  "frameworkVersion": "%s",\n  "dartSdkVersion": "%s"\n}\n' "$2" "$3" >"$1/bin/cache/flutter.version.json"
}
# run: runs the doctor with only the fake bin folder (plus the system tools it needs) on PATH.
run() {
  local extra=()
  [ -n "${EXTRA_ENV:-}" ] && read -r -a extra <<<"$EXTRA_ENV"
  out=$(env -i HOME="$case_dir/home" PATH="$bin:/usr/bin:/bin" GOLPO_DOCTOR_TIMEOUT="${TIMEOUT:-20}" "${extra[@]+"${extra[@]}"}" bash "$root/tools/doctor/doctor.sh" 2>&1)
  rc=$?
}
expect() { # REGEX DESCRIPTION
  printf '%s\n' "$out" | grep -Eq "$1" || fail "$2: no line matching /$1/ in:
$out"
}
expect_not() { printf '%s\n' "$out" | grep -Eq "$1" && fail "$2: unexpected /$1/ in:
$out"; }
expect_rc() { [ "$rc" = "$1" ] || fail "$2: exit $rc, wanted $1:
$out"; }

# 1. all good: Flutter from PATH (the CI container: FVM absent), SDK folder readable.
newcase good
fake_sdk "$case_dir/flutter" "$FLUTTER" "$DART"
ln -s "$case_dir/flutter/bin/flutter" "$bin/flutter"
run
expect_rc 0 "all good"
expect "^\[ok\] +flutter +$FLUTTER " "all good flutter"
expect "^\[ok\] +dart +$DART " "all good dart"
expect "^\[ok\] +node +$NODE " "all good node"
expect "every required tool matches" "all good summary"
expect_not "FAIL" "all good"

# 2. the CI container: no fvm, flutter on PATH reporting through its own command (no SDK files).
newcase ci
fake flutter "echo '{\"frameworkVersion\": \"$FLUTTER\", \"dartSdkVersion\": \"$DART\"}'"
run
expect_rc 0 "flutter on PATH without fvm"
expect "^\[ok\] +flutter +$FLUTTER .*PATH" "flutter on PATH"

# 3. wrong Flutter: exit non-zero; found, expected, and how to switch.
newcase wrongflutter
fake_sdk "$case_dir/flutter" "3.0.0" "2.19.0"
ln -s "$case_dir/flutter/bin/flutter" "$bin/flutter"
run
expect_rc 1 "wrong flutter"
expect "^\[FAIL\] +flutter +wrong version: found 3.0.0, expected $FLUTTER .*\.fvmrc.*Fix: " "wrong flutter line"
expect "^\[FAIL\] +dart +wrong version: found 2.19.0, expected $DART" "wrong dart line"
newcase wrongflutter-exec
fake flutter "printf 'Flutter 3.0.0 • channel stable\n'"
run
expect_rc 1 "wrong flutter via output"
expect "found 3.0.0, expected $FLUTTER" "wrong flutter via output line"

# 4. missing FVM with no Flutter either: a FAIL that says how to get it. With FVM present but the
# pinned SDK not cached: a FAIL that says to run fvm install, and nothing is installed.
newcase nofvm-noflutter
run
expect_rc 1 "no fvm, no flutter"
expect "^\[FAIL\] +flutter +missing: neither fvm nor flutter" "no fvm, no flutter"
newcase fvm-uncached
# A root with nothing but the pins: in a real checkout FVM may have linked its SDK under .fvm.
mkdir -p "$case_dir/root/tools"
cp "$root/.fvmrc" "$case_dir/root/"
cp "$root/tools/versions.env" "$case_dir/root/tools/"
EXTRA_ENV="GOLPO_DOCTOR_ROOT=$case_dir/root"
fake fvm "echo 'fvm must not be run' >&2; touch '$case_dir/fvm-ran'; exit 98"
run
expect_rc 1 "fvm without the SDK"
expect "^\[FAIL\] +flutter +missing: fvm is installed but Flutter $FLUTTER" "fvm uncached"
[ ! -e "$case_dir/fvm-ran" ] || fail "the doctor ran fvm"
EXTRA_ENV=""
newcase fvm-cached
fake fvm "touch '$case_dir/fvm-ran'; exit 98"
fake_sdk "$case_dir/home/fvm/versions/$FLUTTER" "$FLUTTER" "$DART"
run
expect_rc 0 "fvm with the cached SDK"
expect "^\[ok\] +flutter +$FLUTTER .*via fvm" "fvm cached"
[ ! -e "$case_dir/fvm-ran" ] || fail "the doctor ran fvm"

# 5. wrong Node, missing Node.
newcase wrongnode
fake_sdk "$case_dir/flutter" "$FLUTTER" "$DART"
ln -s "$case_dir/flutter/bin/flutter" "$bin/flutter"
fake node "echo v18.0.0"
run
expect_rc 1 "wrong node"
expect "^\[FAIL\] +node +wrong version: found 18.0.0, expected $NODE .*Fix: " "wrong node line"
newcase nonode
fake_sdk "$case_dir/flutter" "$FLUTTER" "$DART"
ln -s "$case_dir/flutter/bin/flutter" "$bin/flutter"
rm "$bin/node"
run
expect_rc 1 "missing node"
expect "^\[FAIL\] +node +missing\. Fix: " "missing node line"

# 6. an optional tool missing or wrong is a note: exit 0, says what will not work.
newcase optional
fake_sdk "$case_dir/flutter" "$FLUTTER" "$DART"
ln -s "$case_dir/flutter/bin/flutter" "$bin/flutter"
rm "$bin/podman"
fake xcodebuild "echo 'xcode-select: error: tool xcodebuild requires Xcode' >&2; exit 1"
fake java "echo 'openjdk version \"11.0.2\"' >&2"
run
expect_rc 0 "optional missing"
expect "^\[note\] +podman +missing \(optional\)\. Without it: .*container" "podman note"
expect "^\[note\] +xcode +.*Without it: iOS" "xcode note"
expect "^\[note\] +java +wrong version: found 11.0.2, expected $JDK .*Without it: " "java note"
expect "^\[note\] +android-sdk +missing \(optional\)" "android note"
expect "^\[note\] +rust +missing \(optional\)\. Without it: .*make setup" "rust note"
expect_not "FAIL" "optional"
expect "every required tool matches its pin; [1-9]" "optional summary"

# 7. a tool that prints garbage or hangs: reported, never waited for, and no variable value leaks.
newcase garbage
fake_sdk "$case_dir/flutter" "$FLUTTER" "$DART"
ln -s "$case_dir/flutter/bin/flutter" "$bin/flutter"
fake node "echo '\$\$\$ not a version'"
fake podman "echo '!!!'"
EXTRA_ENV="SECRET_TOKEN=hunter2-value ANDROID_HOME=$case_dir/no-such-sdk"
run
expect_rc 1 "garbage node"
expect "^\[FAIL\] +node +node --version gave no usable version" "garbage node line"
expect "^\[note\] +podman +podman --version gave no usable version" "garbage podman line"
expect_not "hunter2|no-such-sdk" "the doctor printed an environment value"
newcase hang
fake_sdk "$case_dir/flutter" "$FLUTTER" "$DART"
ln -s "$case_dir/flutter/bin/flutter" "$bin/flutter"
fake node "exec sleep 30"
fake podman "exec sleep 30"
EXTRA_ENV=""
TIMEOUT=1
start=$SECONDS
run
elapsed=$((SECONDS - start))
unset TIMEOUT
[ "$elapsed" -le 8 ] || fail "hanging tools took ${elapsed}s"
expect_rc 1 "hanging node"
expect "^\[FAIL\] +node +node --version did not answer within 1s" "hanging node line"
expect "^\[note\] +podman +podman --version did not answer within 1s" "hanging podman line"

# 8. it only reads: the source writes no shell files or PATH.
# shellcheck disable=SC2016 # a regex, not an expansion
grep -nE '>>?[[:space:]]*"?(\$HOME|~)?/?\.(zshrc|bashrc|profile|bash_profile)|export PATH' "$root/tools/doctor/doctor.sh" && fail "the doctor writes shell files or PATH"

if [ "$fails" -gt 0 ]; then echo "doctor test: $fails failure(s)"; exit 1; fi
echo "doctor test: PASS"
