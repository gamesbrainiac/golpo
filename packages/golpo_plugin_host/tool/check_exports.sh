#!/usr/bin/env bash
# Checks the symbol surface of a built QuickJS shim library (task 2.3):
#  1. it exports only golpo_qjs_* functions (no quickjs-ng JS_* symbol, no
#     helper such as lre_* or dbuf_*), and exports every function the header
#     declares;
#  2. it imports nothing that would give a plugin ambient authority (dynamic
#     loading, files, processes, sockets).
#
# usage: tool/check_exports.sh <libquickjs.dylib | libquickjs.so>...
# Mach-O is read with `nm`; ELF (Android, Linux) with $NM, the NDK's
# llvm-nm, or `nm` (Apple's nm is llvm-nm and reads ELF too).
# Called by test/native/shim_test.dart for the host library; run it by hand
# on the Android .so files after `make build-android-host`.
set -euo pipefail

if [ "$#" -eq 0 ]; then
  echo "usage: $0 <library>..." >&2
  exit 2
fi

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
header="$here/../native/golpo_qjs.h"

pick_nm() {
  if [ -n "${NM:-}" ]; then echo "$NM"; return; fi
  for nm in "${ANDROID_NDK_HOME:-/nonexistent}"/toolchains/llvm/prebuilt/*/bin/llvm-nm \
            "${ANDROID_HOME:-$HOME/Library/Android/sdk}"/ndk/*/toolchains/llvm/prebuilt/*/bin/llvm-nm; do
    if [ -x "$nm" ]; then echo "$nm"; return; fi
  done
  echo nm
}

# Function names declared in the header (`golpo_qjs_x(` at a declaration).
expected="$(grep -oE '\bgolpo_qjs_[a-z_]+\(' "$header" | tr -d '(' | sort -u)"

# Imports that must never appear: loading code, files, processes, network.
forbidden_imports='^(dlopen|dlsym|dlmopen|fopen|fopen64|freopen|open|open64|openat|creat|popen|system|fork|vfork|posix_spawn|posix_spawnp|execl|execle|execlp|execv|execve|execvp|socket|connect|bind|listen|accept|getaddrinfo|gethostbyname|opendir|readdir|unlink|remove|rename|mkdir|rmdir|chdir)$'

status=0
for lib in "$@"; do
  if [ ! -f "$lib" ]; then
    echo "FAIL $lib: no such file" >&2
    status=1
    continue
  fi
  magic="$(head -c 4 "$lib" | od -An -tx1 | tr -d ' \n')"
  if [ "$magic" = "7f454c46" ]; then
    nm_bin="$(pick_nm)"
    defined="$("$nm_bin" -D --defined-only "$lib" | awk 'NF >= 3 && $2 ~ /^[TDBRVWi]$/ { print $3 }' | sed 's/@.*//' | sort -u)"
    undefined="$("$nm_bin" -D --undefined-only "$lib" | awk '{ print $NF }' | sed 's/@.*//' | sort -u)"
  else
    defined="$(nm -gU "$lib" | awk 'NF >= 3 { print $3 }' | sed 's/^_//' | sort -u)"
    undefined="$(nm -gu "$lib" | sed 's/^_//' | sort -u)"
  fi

  unexpected="$(printf '%s\n' "$defined" | grep -v '^golpo_qjs_' | grep -v '^$' || true)"
  missing="$(comm -23 <(printf '%s\n' "$expected") <(printf '%s\n' "$defined") || true)"
  bad_imports="$(printf '%s\n' "$undefined" | grep -E "$forbidden_imports" || true)"

  if [ -n "$unexpected" ] || [ -n "$missing" ] || [ -n "$bad_imports" ]; then
    status=1
    echo "FAIL $lib" >&2
    [ -n "$unexpected" ] && printf '  exported but not golpo_qjs_*:\n%s\n' "$unexpected" >&2
    [ -n "$missing" ] && printf '  declared in golpo_qjs.h but not exported:\n%s\n' "$missing" >&2
    [ -n "$bad_imports" ] && printf '  forbidden imports:\n%s\n' "$bad_imports" >&2
  else
    echo "OK $lib: exports $(printf '%s\n' "$defined" | wc -l | tr -d ' ') golpo_qjs_* symbols only, no forbidden imports"
  fi
done
exit "$status"
