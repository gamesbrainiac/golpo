// What a journey may know about where it runs. The same journey files run on
// the host in `make test` (through wrappers under `app/test/`) and in the
// device-test copy of the app that `make e2e-android` and `make e2e-ios` build.
library;

import 'dart:async';

/// True only in the device-test copy (`--dart-define=GOLPO_E2E=true`).
const bool onTestCopy = bool.fromEnvironment('GOLPO_E2E');

/// The application id of the device-test copy (`e2e` in
/// `app/android/app/build.gradle.kts`; `tools/e2e-ios/build.sh` on iOS).
const String testCopyId = 'me.nafiulis.golpo.e2e';

/// Saves a picture of what the app draws now, set by the device runner;
/// nothing on the host. The picture is made by the app from its own layers:
/// it can never show another app, the status bar or a notification.
Future<void> Function(String name)? takePicture;

/// [takePicture] when there is one.
Future<void> picture(String name) async => takePicture?.call(name);
