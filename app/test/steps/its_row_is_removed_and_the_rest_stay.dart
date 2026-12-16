import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';

/// Usage: its row is removed and the rest stay
Future<void> itsRowIsRemovedAndTheRestStay(WidgetTester tester) async {
  expect(find.text('Kitchen'), findsNothing);
  expect(find.text('Play on'), findsOneWidget);
  expectRow('This phone', OutputKind.phoneSpeaker, current: true);
}
