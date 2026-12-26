// Entry point of the device-test copy of the app (`make e2e-android` and
// `make e2e-ios`, docs/device-tests.md). Never run it with `flutter run`,
// `flutter test` or `flutter drive`.
//
// The second of three locks on where this runs (the first is the build, the
// third the test command): anything but the test copy ends here, before a file
// is touched. It ends the process, so the command sees at once that there will
// be no result; the reason is in the device log.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrintSynchronously;

import 'environment.dart';
import 'runner.dart';

void main() {
  try {
    _run();
  } on Object catch (e) {
    debugPrintSynchronously('$e');
    exit(70);
  }
}

void _run() {
  if (!onTestCopy) {
    throw StateError('the device journeys run in $testCopyId only');
  }
  if (Platform.isIOS) {
    final out = _simulatorFolder();
    unawaited(
      runJourney(
        _journeyOf(out),
        out,
        // Beside the journey's name, where the command put it: nothing is
        // added to the finished app, whose signature would break.
        loadFixtures: () => File('${out.path}/fixtures.json').readAsString(),
      ),
    );
  } else {
    final out = _androidFolder();
    unawaited(runJourney(_journeyOf(out), out));
  }
}

String _journeyOf(Directory out) =>
    File('${out.path}/journey').readAsStringSync().trim();

/// The process name of an Android app is its application id.
Directory _androidFolder() {
  final process = File('/proc/self/cmdline')
      .readAsStringSync()
      .split('\x00')
      .first;
  if (process != testCopyId) {
    throw StateError('the device journeys run in $testCopyId only');
  }
  return Directory('/data/data/$testCopyId/files/e2e');
}

/// `Documents/e2e` of the app's own folder, which on a simulator, and only
/// there, lies in the simulator's folder on the Mac. (The command has read the
/// bundle id from the app it installed.)
Directory _simulatorFolder() {
  final temporary = Directory.systemTemp.absolute.path;
  if (!temporary.contains('/CoreSimulator/Devices/')) {
    throw StateError(
      'the device journeys run on an iOS simulator only, not in $temporary',
    );
  }
  return Directory('${Directory(temporary).parent.path}/Documents/e2e');
}
