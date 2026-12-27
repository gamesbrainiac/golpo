/// What the Android build registers as the plugin sign-in callback scheme, read
/// from the sources: the Gradle rule and the manifest's intent filters.
library;

import 'dart:io';

/// The scheme `app/android/app/build.gradle.kts` puts in the manifest for a
/// build with `GOLPO_FLAVOUR=[define]` (empty: without the define). Throws when
/// the rule there is no longer the one known here.
String gradleCallbackScheme(String define) {
  final gradle = File('android/app/build.gradle.kts').readAsStringSync();
  final rule = RegExp(
    r'val golpoCallbackScheme: String =\s+'
    r'if \(dartDefines\["GOLPO_FLAVOUR"\] == "([^"]+)"\) "([^"]+)" '
    r'else "([^"]+)"\n',
  ).allMatches(gradle).single;
  if (!gradle.contains(
    'manifestPlaceholders["golpoCallbackScheme"] = golpoCallbackScheme',
  )) {
    throw StateError('the manifest does not get golpoCallbackScheme');
  }
  return define == rule[1] ? rule[2]! : rule[3]!;
}

/// Every URL scheme in the app's manifest, as written there.
List<String> registeredCallbackSchemes() => [
  for (final m in RegExp(r'android:scheme="([^"]+)"').allMatches(
    File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
  ))
    m[1]!,
];
