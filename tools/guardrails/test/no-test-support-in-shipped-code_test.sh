#!/bin/sh
# Tests tools/guardrails/no-test-support-in-shipped-code.sh on a temporary tree.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
guard="$here/../no-test-support-in-shipped-code.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failures=0

mkdir -p "$tmp/app/lib" "$tmp/packages/p/lib/src/testing" "$tmp/packages/p/lib/src/feature"
printf "library;\nexport 'src/testing/world.dart';\n" > "$tmp/packages/p/lib/testing.dart"
printf "import '../feature/thing.dart';\n" > "$tmp/packages/p/lib/src/testing/world.dart"
printf "import 'dart:async';\n// see testing.dart for the fakes\n" > "$tmp/packages/p/lib/src/feature/thing.dart"
printf "import 'package:p/p.dart';\n" > "$tmp/app/lib/main.dart"

expect() { # expect <accept|refuse> <label>
  if sh "$guard" "$tmp" > "$tmp/out" 2>&1; then got=accept; else got=refuse; fi
  if [ "$got" = "$1" ]; then
    echo "PASS $2"
  else
    echo "FAIL $2 (got $got)"; cat "$tmp/out"; failures=$((failures + 1))
  fi
}

expect accept "test support importing shipped code, and a comment naming testing.dart"

printf "import 'package:p/testing.dart';\n" > "$tmp/app/lib/bad.dart"
expect refuse "the app imports a package's testing library"
rm "$tmp/app/lib/bad.dart"

printf "import '../testing/world.dart';\n" > "$tmp/packages/p/lib/src/feature/bad.dart"
expect refuse "shipped package code imports the testing folder"
rm "$tmp/packages/p/lib/src/feature/bad.dart"

printf "export 'testing.dart';\n" > "$tmp/packages/p/lib/p.dart"
expect refuse "a package's main library exports its sibling testing library"
rm "$tmp/packages/p/lib/p.dart"

printf "  import \"package:p/src/testing/world.dart\" show World;\n" > "$tmp/app/lib/bad2.dart"
expect refuse "an indented double-quoted import of the testing folder"
rm "$tmp/app/lib/bad2.dart"

expect accept "clean again"

[ "$failures" -eq 0 ] || { echo "$failures failure(s)"; exit 1; }
echo "all no-test-support-in-shipped-code tests passed"
