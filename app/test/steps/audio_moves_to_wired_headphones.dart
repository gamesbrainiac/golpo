import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: audio moves to wired headphones
Future<void> audioMovesToWiredHeadphones(WidgetTester tester) async {
  testPlayer.routes.route = const OutputRoute(kind: OutputKind.wiredHeadphones);
  await settlePlayer(tester);
  await tester.pumpAndSettle();
}
