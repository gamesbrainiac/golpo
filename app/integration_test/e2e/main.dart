// Entry point of the device-test copy of the app (`make e2e-android`,
// docs/device-tests.md). Never run it with `flutter run`, `flutter test` or
// `flutter drive`.
//
// The second of three locks on the application id (the first is the build,
// the third the test command): the process name of an Android app is its
// application id, and anything but the test copy's ends here, before a file
// is touched.
library;

import 'dart:async';
import 'dart:io';

import 'environment.dart';
import 'runner.dart';

void main() {
  final process = File('/proc/self/cmdline')
      .readAsStringSync()
      .split('\x00')
      .first;
  if (!onTestCopy || process != testCopyId) {
    throw StateError('the device journeys run in $testCopyId only');
  }
  final out = Directory('/data/data/$testCopyId/files/e2e');
  final name = File('${out.path}/journey').readAsStringSync().trim();
  unawaited(runJourney(name, out));
}
