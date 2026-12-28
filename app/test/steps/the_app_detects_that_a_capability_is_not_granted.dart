import 'package:flutter_test/flutter_test.dart';

import '../support/live_activity_absent_harness.dart';

/// Usage: the app detects that a capability is not granted
///
/// The capability is the Live Activity part, which a signature of a personal
/// account may lose: the platform answers `unsupported`.
Future<void> theAppDetectsThatACapabilityIsNotGranted(WidgetTester tester) =>
    pumpAppWithoutTheExtension(tester);
