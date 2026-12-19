import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_timer_harness.dart';

/// Usage: {5} minutes of playback pass
///
/// Fake time moves, a second at a time, while the book plays.
Future<void> minutesOfPlaybackPass(WidgetTester tester, num param1) =>
    passPlaybackTime(tester, Duration(minutes: param1.toInt()));
