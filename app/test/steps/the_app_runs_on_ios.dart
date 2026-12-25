import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/player_harness.dart';

/// Usage: the app runs on iOS
///
/// The platform the app's iOS rules follow, set before the app is pumped.
Future<void> theAppRunsOnIos(WidgetTester tester) async {
  testPlayer.platform = OutputPlatform.ios;
}
