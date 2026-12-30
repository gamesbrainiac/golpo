#!/bin/sh
# The plugins an iPhone build holds (add-reference-plugins task 2.14; docs/first-party-key.md): the iPhone half of the block
# at the end of app/android/app/build.gradle.kts. The "Run Script" phase of the Runner target starts it right after Flutter
# has built App.framework, which holds the development bundle app/assets/plugins. In a release build, whoever starts it
# (`flutter build ios`, `xcodebuild archive`, Xcode), the committed release bundle app/release_plugins takes its place. A build
# that is not of the open edition, in any mode, gets the list for store builds (app/store_plugins) and only the packages that
# it names, so no plugin that only the open edition has (complete-book-details D8). Debug and profile builds of the open
# edition are left alone. Nothing in the source tree is changed.
set -eu

# As Flutter's xcode_backend.dart decides it (parseFlutterBuildMode).
case "$(printf '%s' "${FLUTTER_BUILD_MODE:-$CONFIGURATION}" | tr '[:upper:]' '[:lower:]')" in
  *release*) source_dir="$SRCROOT/../release_plugins"; list="$SRCROOT/../store_plugins/release.json" ;;
  *) source_dir="$SRCROOT/../assets/plugins"; list="$SRCROOT/../store_plugins/development.json" ;;
esac
# The configurations of the open edition are Debug-open, Profile-open and Release-open.
case "$CONFIGURATION" in
  *-open)
    [ "${source_dir##*/}" = release_plugins ] || exit 0
    list="$source_dir/index.json"
    ;;
esac

framework="$BUILT_PRODUCTS_DIR/App.framework"
target="$framework/flutter_assets/assets/plugins"
if [ ! -d "$target" ]; then
  echo "error: $target is not there: Flutter moved its assets, and the plugins have no place" >&2
  exit 1
fi
if [ ! -f "$list" ]; then
  echo "error: $list is missing: a build needs the list of its plugins" >&2
  exit 1
fi
rm -rf "$target"
mkdir "$target"
cp "$list" "$target/index.json"
for package in "$source_dir"/*.golpo; do
  if [ -f "$package" ] && grep -qF "\"${package##*/}\"" "$list"; then cp "$package" "$target/"; fi
done
# Flutter has signed the framework with its files; the signature has to cover the changed ones. The same identity, "-" without.
codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$framework/App"
echo "plugins of this build: $(cd "$target" && ls | tr '\n' ' ')"
