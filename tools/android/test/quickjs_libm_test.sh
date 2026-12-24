#!/usr/bin/env bash
# The QuickJS native library must link libm on Android: bionic's libc does not pull it in, and without
# it the library fails to load on a real device ("cannot locate symbol scalbn", found on the owner's
# tablet, 2026-12-23). Two checks:
#   1. static: packages/golpo_plugin_host/hook/build.dart lists 'm' for Android (always runs);
#   2. built: when the store flavour's debug APK exists (APK_DEBUG_PATH_STORE in tools/versions.env,
#      after `make build-android-store`; the native libraries are the same in both flavours)
#      every libquickjs.so inside it names libm.so as a needed library. Without an APK this part is
#      skipped, LOUDLY (a SKIPPED line), never silently passed.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
fail=0
bad() { echo "quickjs libm test: FAIL: $*" >&2; fail=1; }

HOOK="$ROOT/packages/golpo_plugin_host/hook/build.dart"
# The libraries line must include 'm' for OS.android (a bare comment does not count).
if ! grep -E "^[[:space:]]*libraries:.*OS\.android.*'m'" "$HOOK" >/dev/null; then
  bad "hook/build.dart does not list 'm' in libraries for OS.android"
fi

APK_REL="$(sed -n 's/^APK_DEBUG_PATH_STORE=//p' "$ROOT/tools/versions.env")"
APK="${GOLPO_APK:-$ROOT/$APK_REL}"
if [[ -f "$APK" ]]; then
  TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
  (cd "$TMP" && unzip -q -o "$APK" 'lib/*/libquickjs*.so' 2>/dev/null) || true
  found=0
  for so in "$TMP"/lib/*/libquickjs*.so; do
    [[ -f "$so" ]] || continue
    found=1
    # DT_NEEDED names are plain strings in .dynstr.
    if ! python3 -I - "$so" <<'PY'
import sys
data = open(sys.argv[1], 'rb').read()
sys.exit(0 if b'libm.so\0' in data else 1)
PY
    then bad "$so does not declare libm.so as needed"; fi
  done
  [[ "$found" -eq 1 ]] || bad "no libquickjs*.so in $APK"
  [[ "$fail" -eq 0 ]] && echo "quickjs libm test: APK checked ($APK)"
else
  echo "quickjs libm test: SKIPPED the APK check: no APK at $APK (run make build-android-store first)"
fi
[[ "$fail" -eq 0 ]] || exit 1
echo "quickjs libm test: ok"
