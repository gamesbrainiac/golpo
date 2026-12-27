#!/bin/sh
# What a release build has for plugins (add-reference-plugins task 2.14; docs/first-party-key.md): the iPhone half of the block
# at the end of app/android/app/build.gradle.kts. The "Run Script" phase of the Runner target starts it right after Flutter
# has built App.framework, which holds the development bundle app/assets/plugins. In a release build, whoever starts it
# (`flutter build ios`, `xcodebuild archive`, Xcode), the committed release bundle app/release_plugins takes its place. Debug and
# profile builds are left alone. Nothing in the source tree is changed.
set -eu

# As Flutter's xcode_backend.dart decides it (parseFlutterBuildMode).
case "$(printf '%s' "${FLUTTER_BUILD_MODE:-$CONFIGURATION}" | tr '[:upper:]' '[:lower:]')" in
  *release*) ;;
  *) exit 0 ;;
esac

source_dir="$SRCROOT/../release_plugins"
framework="$BUILT_PRODUCTS_DIR/App.framework"
target="$framework/flutter_assets/assets/plugins"
if [ ! -d "$target" ]; then
  echo "error: $target is not there: Flutter moved its assets, and the release plugins have no place" >&2
  exit 1
fi
if [ ! -f "$source_dir/index.json" ]; then
  echo "error: $source_dir/index.json is missing: a release build needs the list of its plugins" >&2
  exit 1
fi
rm -rf "$target"
mkdir "$target"
cp "$source_dir/index.json" "$target/"
for package in "$source_dir"/*.golpo; do
  if [ -f "$package" ]; then cp "$package" "$target/"; fi
done
# Flutter has signed the framework with its files; the signature has to cover the changed ones. The same identity, "-" without.
codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$framework/App"
echo "release plugins: $(cd "$target" && ls | tr '\n' ' ')"
