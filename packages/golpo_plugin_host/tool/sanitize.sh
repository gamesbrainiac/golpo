#!/usr/bin/env bash
# Builds the sandbox shim (native/golpo_qjs.c) and the vendored quickjs-ng
# engine with AddressSanitizer and UndefinedBehaviorSanitizer, links them
# with the C driver tool/sanitize/shim_driver.c, and runs it. Host only
# (macOS or Linux with clang); never part of a normal build.
#
# usage: packages/golpo_plugin_host/tool/sanitize.sh [address,undefined]
# The optional argument is passed to -fsanitize= (default: address,undefined).
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
pkg="$here/.."
sanitizers="${1:-address,undefined}"
out="$(mktemp -d "${TMPDIR:-/tmp}/golpo-qjs-sanitize.XXXXXX")"
trap 'rm -rf "$out"' EXIT

cc="${CC:-clang}"
common=(-std=gnu11 -g -O1 -fno-omit-frame-pointer "-fsanitize=$sanitizers"
        -fno-sanitize-recover=undefined -I"$pkg/native" -I"$pkg/native/quickjs")

echo "compiling with -fsanitize=$sanitizers ($cc)"
# The engine is vendored code: build it with its warnings silenced, exactly
# as hook/build.dart does, but with the sanitizers on.
"$cc" "${common[@]}" -w -c "$pkg/native/quickjs/quickjs-amalgam.c" -o "$out/quickjs.o"
# The leak check is the shim's own count of the engine's heap, so it also
# works on macOS, where LeakSanitizer does not.
"$cc" "${common[@]}" -Wall -Wextra -DGOLPO_QJS_CHECK_LEAKS -c "$pkg/native/golpo_qjs.c" -o "$out/golpo_qjs.o"
"$cc" "${common[@]}" -Wall -Wextra -c "$here/sanitize/shim_driver.c" -o "$out/driver.o"
"$cc" "${common[@]}" "$out/quickjs.o" "$out/golpo_qjs.o" "$out/driver.o" \
  -lm -lpthread -o "$out/shim_driver"

# detect_leaks is unsupported by ASan on Apple platforms; enable it elsewhere.
leaks=1
[ "$(uname -s)" = "Darwin" ] && leaks=0
ASAN_OPTIONS="detect_leaks=$leaks:abort_on_error=0:halt_on_error=1" \
UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=1" \
  "$out/shim_driver"
