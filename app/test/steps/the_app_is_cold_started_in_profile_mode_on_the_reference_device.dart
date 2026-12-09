import 'package:flutter_test/flutter_test.dart';

/// Usage: the app is cold started in profile mode on the reference device
///
/// Owner-run: a widget test cannot time a cold start. Run
/// `make bench-cold-start` on the device (see docs/performance.md).
Future<void> theAppIsColdStartedInProfileModeOnTheReferenceDevice(
  WidgetTester tester,
) async {
  throw StateError(
    'Owner-run scenario: needs a device. Run `make bench-cold-start` '
    '(see docs/performance.md); it must not run in a widget test.',
  );
}
