#!/bin/sh
# Installs the Rust compiler that builds TinyASR (packages/golpo_speech), for `make setup` on the developer's Mac, the GitHub job
# `apk` and the dev container. The version comes from tools/versions.env (RUST_VERSION); every download goes through fetch.sh
# with its SHA-256 in checksums.txt. It only unpacks files into ONE folder: no rustup, nothing of Homebrew, no shell profile, no
# PATH, no system setting. packages/golpo_speech/hook looks in the two folders named below and nowhere else.
# Idempotent: does nothing when the version is there. Delete the folder to remove it.
# Exit status: 1 a download or its check failed, 3 no pinned Rust for this computer, 4 the compiler does not run here (known for
# the dev container on an Apple silicon Mac: the emulator of podman crashes on rustc).
# Usage: install-rust.sh [folder]   (default: ~/.cache/golpo/rust; root installs use /opt/golpo-rust)
set -eu
here=$(cd "$(dirname "$0")" && pwd)
# The image build has versions.env beside this file, a checkout has it one folder up.
env=$here/versions.env
[ -f "$env" ] || env=$here/../versions.env
version=$(sed -n 's/^RUST_VERSION=\([0-9.]*\).*/\1/p' "$env")
[ -n "$version" ] || { echo "rust: no RUST_VERSION in $env" >&2; exit 1; }
dest=${1:-$HOME/.cache/golpo/rust}/$version

case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) host=aarch64-apple-darwin targets="aarch64-linux-android aarch64-apple-ios aarch64-apple-ios-sim" ;;
  Linux-x86_64) host=x86_64-unknown-linux-gnu targets=aarch64-linux-android ;;
  *) echo "rust: no pinned Rust for $(uname -s) $(uname -m); apps with TinyASR are built on an Apple silicon Mac or 64-bit Intel Linux" >&2; exit 3 ;;
esac
if [ -f "$dest/golpo-toolchain.txt" ]; then
  echo "rust: $version is there"
  exit 0
fi

mkdir -p "$(dirname "$dest")"
work=$(mktemp -d "$(dirname "$dest")/.install.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/tree"
# part <row in checksums.txt> <folder in the archive>
part() {
  rm -rf "$work/x"
  mkdir "$work/x"
  sh "$here/fetch.sh" "$1" "$version" any "$work/part.tar.xz"
  tar -xJf "$work/part.tar.xz" -C "$work/x" --strip-components=1
  [ -d "$work/x/$2" ] || { echo "rust: $1 has no folder $2" >&2; exit 1; }
  rm -rf "$work/x/$2/share" "$work/x/$2/manifest.in"
  cp -R "$work/x/$2/." "$work/tree/"
}
part "rustc-$host" rustc
for t in $host $targets; do part "rust-std-$t" "rust-std-$t"; done
# On the Mac rustc strips with its own rust-objcopy, which looks for this library beside the standard library.
if [ -f "$work/tree/lib/libLLVM.dylib" ]; then ln -s ../../../libLLVM.dylib "$work/tree/lib/rustlib/$host/lib/libLLVM.dylib"; fi
"$work/tree/bin/rustc" --version | grep -q "^rustc $version " || { echo "rust: the unpacked compiler does not run here or is not $version; nothing was installed" >&2; exit 4; }
# Written last: the build takes a folder without this file for an install that was cut off.
echo "$version $host $targets" > "$work/tree/golpo-toolchain.txt"
chmod -R go+rX "$work/tree"
# Another checkout may have been faster: then its copy, which is the same, stays.
if [ ! -f "$dest/golpo-toolchain.txt" ]; then
  # A folder without the mark is the rest of something: an install only ever appears complete. It goes away with the work folder.
  if [ -e "$dest" ]; then mv "$dest" "$work/old"; fi
  mv "$work/tree" "$dest"
fi
[ -f "$dest/golpo-toolchain.txt" ] || { echo "rust: $dest is not complete; delete it and try again" >&2; exit 1; }
echo "rust: $version ready in $dest"
