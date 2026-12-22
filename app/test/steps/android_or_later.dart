import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: Android {8} or later
///
/// The widget tests run as Android; the channel exists from Android 8, which
/// is below the app's minimum (26), so every supported Android qualifies.
Future<void> androidOrLater(WidgetTester tester, num param1) async {
  expect(defaultTargetPlatform, TargetPlatform.android);
  expect(param1, lessThanOrEqualTo(26));
}
