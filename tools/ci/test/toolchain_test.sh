#!/bin/sh
# Keeps tools/ci/install-toolchain.sh (CI) from drifting away from the Containerfile (local image),
# task FND-714. Static, no network, no podman:
#  - the script contains no version number: every tool version comes from tools/versions.env
#  - every download goes through tools/container/fetch.sh (no curl or wget of its own)
#  - every apt package the script installs is also installed by the Containerfile
# The same for tools/ci/install-android.sh (the APK job, FND-731), and its behaviour with a fake apt-get, dpkg and download:
# every part lands in its folder, a part that is there is not downloaded again, a refused download leaves nothing behind.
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
# ---- install-android.sh
android=$root/tools/ci/install-android.sh
code=$(grep -v '^[[:space:]]*#' "$android")
for key in JDK_VERSION ANDROID_COMPILE_SDK ANDROID_PLUGIN_SDK ANDROID_BUILD_TOOLS ANDROID_PLATFORM_TOOLS ANDROID_CMAKE ANDROID_NDK; do
  eval "v=\${$key:-}"
  [ -n "$v" ] || fail "$key missing from tools/versions.env"
  printf '%s\n' "$code" | grep -q "\$[{]*$key" || fail "install-android.sh does not use \$$key"
done
if printf '%s\n' "$code" | grep -E '(^|[^A-Za-z0-9_.-])[0-9]+\.[0-9]+\.[0-9]+|android-[0-9]'; then fail "install-android.sh holds a version-like number"; fi
if printf '%s\n' "$code" | grep -Eq '\b(curl|wget|sdkmanager)\b'; then fail "install-android.sh downloads without fetch.sh"; fi
if printf '%s\n' "$code" | grep -qi 'licen[cs]e'; then fail "install-android.sh accepts a licence: Gradle could then fetch parts that are not pinned"; fi
for p in $(packages "$android"); do
  printf '%s\n' "$cf_pkgs" | grep -Fxq -- "$p" || fail "apt package $p is not in the Containerfile"
done
grep -Fq '"openjdk-${JDK_VERSION}-jdk-headless"' "$cf" || fail "the Containerfile has another JDK package than install-android.sh"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
printf '#!/bin/sh\nexit 0\n' > "$tmp/bin/apt-get"
printf '#!/bin/sh\necho amd64\n' > "$tmp/bin/dpkg"
# The script empties the apt lists of the job container; here nothing outside the temporary folder may be removed.
printf '#!/bin/sh\nfor a in "$@"; do case $a in -*|"%s"/*) ;; *) exit 0 ;; esac; done\nexec /bin/rm "$@"\n' "$tmp" > "$tmp/bin/rm"
# The real fetch.sh looks the row up (so a missing row fails here); only its curl and sha256sum are pretend.
cat > "$tmp/bin/curl" <<'FAKE'
#!/bin/sh
while [ $# -gt 1 ]; do [ "$1" = -o ] && out=$2; shift; done
echo "$1" >> "$FAKE_LOG"
w=$(mktemp -d)
case $1 in */rust*)
  # A Rust archive: <name>/<part>/...; the compiler is a script that says its version.
  name=$(basename "$1" .tar.xz)
  case $name in rustc-*) d=$w/$name/rustc/bin ;; *) d=$w/$name/$(echo "$name" | sed 's/^rust-std-[0-9.]*/rust-std/')/lib ;; esac
  mkdir -p "$d"
  printf '#!/bin/sh\necho "rustc %s (fake)"\n' "$(echo "$name" | sed 's/^rustc-\([0-9.]*\)-.*/\1/')" > "$d/rustc"
  chmod +x "$d/rustc"
  tar -cJf "$out" -C "$w" "$name"
  exec /bin/rm -rf "$w" ;;
esac
case $1 in *cmake*) d=$w ;; *) d=$w/some-folder; mkdir "$d" ;; esac
echo "$1" > "$d/source.properties"
(cd "$w" && zip -q -r "$out" .)
/bin/rm -rf "$w"
FAKE
printf '#!/bin/sh\ncat >/dev/null\nexit "${FAKE_SUM:-0}"\n' > "$tmp/bin/sha256sum"
# The job runs on Linux, also when this test runs on a Mac.
printf '#!/bin/sh\ncase $1 in -s) echo Linux ;; -m) echo x86_64 ;; *) exec /usr/bin/uname "$@" ;; esac\n' > "$tmp/bin/uname"
chmod +x "$tmp/bin"/*
FAKE_LOG=$tmp/log
export FAKE_LOG
: > "$FAKE_LOG"
install() { PATH="$tmp/bin:$PATH" ANDROID_HOME="$tmp/sdk" GOLPO_RUST_DIR="$tmp/rust" sh "$android" > "$tmp/out" 2>&1; }

if (FAKE_SUM=1; export FAKE_SUM; install); then fail "install-android.sh accepted a wrong SHA-256"; fi
[ -z "$(find "$tmp/sdk" -name source.properties)" ] || fail "a refused download left files in the SDK"
/bin/rm -rf "$tmp/sdk"; : > "$FAKE_LOG"
install || { cat "$tmp/out" >&2; fail "install-android.sh failed"; }
for spec in "platforms/android-$ANDROID_COMPILE_SDK platform-$ANDROID_COMPILE_SDK" "platforms/android-$ANDROID_PLUGIN_SDK platform-$ANDROID_PLUGIN_SDK" \
  "build-tools/$ANDROID_BUILD_TOOLS build-tools" "platform-tools platform-tools" "cmake/$ANDROID_CMAKE cmake" "ndk/$ANDROID_NDK ndk"; do
  set -- $spec
  grep -q "/[a-z-]*$2" "$tmp/sdk/$1/source.properties" || fail "$1 does not hold the $2 archive"
done
grep -q "^$RUST_VERSION x86_64-unknown-linux-gnu aarch64-linux-android\$" "$tmp/rust/$RUST_VERSION/golpo-toolchain.txt" || fail "the pinned Rust was not installed"
[ "$(ls -A "$tmp/rust")" = "$RUST_VERSION" ] || fail "install-rust.sh left a work folder"
[ -z "$(find "$tmp/sdk" -name '.part*')" ] || fail "install-android.sh left a work folder"
[ ! -e "$tmp/sdk/licenses" ] || fail "install-android.sh accepted a licence"
: > "$FAKE_LOG"
install || fail "the second run of install-android.sh failed"
[ ! -s "$FAKE_LOG" ] || fail "install-android.sh downloaded a part that was there"
# A version folder that is not complete is replaced, not taken for an install.
rm "$tmp/rust/$RUST_VERSION/golpo-toolchain.txt"
: > "$tmp/rust/$RUST_VERSION/rest"
install || { cat "$tmp/out" >&2; fail "an incomplete Rust stops the install"; }
[ -f "$tmp/rust/$RUST_VERSION/golpo-toolchain.txt" ] && [ -x "$tmp/rust/$RUST_VERSION/bin/rustc" ] || fail "an incomplete Rust was not replaced"
[ ! -e "$tmp/rust/$RUST_VERSION/rest" ] && [ "$(ls -A "$tmp/rust")" = "$RUST_VERSION" ] || fail "something of the incomplete Rust was left"
echo "ci toolchain test: ok"
