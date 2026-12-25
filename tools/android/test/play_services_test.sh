#!/usr/bin/env bash
# Tests tools/android/check-play-services.sh on fixture manifest dumps and gradle files (no SDK, no
# APK): a manifest with only optional Play services entries passes; a required Google library, a
# Play services content provider, an unlisted declared library and a listed but undeclared one fail;
# the real gradle file and list agree.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail=0
bad() { echo "play services test: FAIL: $*" >&2; fail=1; }
SCRIPT="$ROOT/tools/android/check-play-services.sh"

GRADLE="$TMP/build.gradle.kts"
LIST="$TMP/list.txt"
printf 'dependencies {\n    implementation("com.google.android.gms:play-services-cast-framework:22.3.1")\n    // implementation("com.google.android.gms:play-services-maps:1.0.0")\n    implementation("androidx.work:work-runtime-ktx:2.11.2")\n}\n' > "$GRADLE"
printf '# comment\ncom.google.android.gms:play-services-cast-framework | Cast\n' > "$LIST"

dump() { # <extra manifest lines>
  cat > "$TMP/dump.txt" <<DUMP
N: android=http://schemas.android.com/apk/res/android
  E: manifest (line=2)
    A: package="me.nafiulis.golpo.open" (Raw: "me.nafiulis.golpo.open")
    E: application (line=10)
      E: activity (line=12)
        A: http://schemas.android.com/apk/res/android:name(0x01010003)="me.nafiulis.golpo.MainActivity" (Raw: "me.nafiulis.golpo.MainActivity")
      E: meta-data (line=30)
        A: http://schemas.android.com/apk/res/android:name(0x01010003)="com.google.android.gms.cast.framework.OPTIONS_PROVIDER_CLASS_NAME" (Raw: "x")
$1
DUMP
}
run() { # <expected-exit> <substring> -- env...
  local want="$1" msg="$2" code=0 out; shift 3
  out="$(env GOLPO_MANIFEST_DUMP="$TMP/dump.txt" GOLPO_GRADLE_FILE="$GRADLE" GOLPO_DEPENDENCY_LIST="$LIST" "$@" bash "$SCRIPT" 2>&1)" || code=$?
  [[ "$code" -eq "$want" ]] || bad "exit $code, wanted $want ($msg): $out"
  [[ "$out" == *"$msg"* ]] || bad "output lacks '$msg': $out"
}

dump ''
run 0 "OK, no hard dependency" --
dump '      E: uses-library (line=40)
        A: http://schemas.android.com/apk/res/android:name(0x01010003)="com.google.android.gms" (Raw: "x")
        A: http://schemas.android.com/apk/res/android:required(0x0101028e)=(type 0x12)0x0'
run 0 "optional Play services entry: LIBRARY com.google.android.gms optional" --
dump '      E: uses-library (line=40)
        A: http://schemas.android.com/apk/res/android:name(0x01010003)="com.google.android.gms" (Raw: "x")'
run 1 "the manifest requires com.google.android.gms" --
dump '      E: uses-library (line=40)
        A: http://schemas.android.com/apk/res/android:name(0x01010003)="com.google.android.gms" (Raw: "x")
        A: http://schemas.android.com/apk/res/android:required(0x0101028e)=(type 0x12)0xffffffff'
run 1 "the manifest requires com.google.android.gms" --
dump '      E: provider (line=40)
        A: http://schemas.android.com/apk/res/android:name(0x01010003)="com.google.android.gms.common.provider.Init" (Raw: "x")'
run 1 "content provider com.google.android.gms.common.provider.Init" --
dump '      E: uses-library (line=40)
        A: http://schemas.android.com/apk/res/android:name(0x01010003)="org.apache.http.legacy" (Raw: "x")'
run 0 "OK" --

dump ''
printf 'dependencies {\n    implementation("com.google.android.gms:play-services-cast-framework:22.3.1")\n    implementation("com.google.android.gms:play-services-location:21.0.0")\n}\n' > "$GRADLE"
run 1 "play-services-location is declared" --
printf 'dependencies {\n    implementation("androidx.work:work-runtime-ktx:2.11.2")\n}\n' > "$GRADLE"
run 1 "play-services-cast-framework is listed" --
printf 'dependencies {\n    implementation("com.google.android.gms:play-services-cast-framework:22.3.1")\n}\n' > "$GRADLE"
printf 'com.google.android.gms:play-services-cast-framework |\n' > "$LIST"
run 1 "listed library without a feature" --

# the real files agree (the manifest part is checked on the built APK by `make check-play-services`)
out="$(GOLPO_MANIFEST_DUMP="$TMP/dump.txt" bash "$SCRIPT" 2>&1)" || bad "real gradle file and list disagree: $out"

exit "$fail"
