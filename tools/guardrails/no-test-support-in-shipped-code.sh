#!/bin/sh
# Shipped code never imports test support.
#
# Test support that other packages' tests share lives in a package's `lib/` as a `testing.dart`
# library or a `testing/` folder (for example `package:golpo_plugin_host/testing.dart`). Those
# files are exempt from some checks (such as check_no_inline_limits.sh) because they are never
# part of the app. This guard keeps that true: no Dart file under `app/lib` or `packages/*/lib`
# may import or export a `testing.dart` library or anything in a `testing/` folder, unless the
# file is itself test support.
#
# usage: no-test-support-in-shipped-code.sh [repo root]
# exit 0: clean; exit 1: violations listed as file:line: text.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
root=${1:-"$here/../.."}
cd "$root"

found=$(
  find app/lib packages/*/lib -name '*.dart' ! -name 'testing.dart' ! -path '*/testing/*' -print0 |
    xargs -0 grep -n -E "^[[:space:]]*(import|export)[[:space:]]+['\"][^'\"]*(/testing/|(^|/|:)testing\.dart)" /dev/null || true
)
# A relative import of a sibling `testing.dart` has no slash or colon before the name.
found2=$(
  find app/lib packages/*/lib -name '*.dart' ! -name 'testing.dart' ! -path '*/testing/*' -print0 |
    xargs -0 grep -n -E "^[[:space:]]*(import|export)[[:space:]]+['\"]testing\.dart['\"]" /dev/null || true
)
all=$(printf '%s\n%s\n' "$found" "$found2" | sed '/^$/d' | sort -u)

if [ -n "$all" ]; then
  echo "no-test-support-in-shipped-code: shipped code imports test support:" >&2
  echo "$all" >&2
  exit 1
fi
echo "no-test-support-in-shipped-code: ok"
