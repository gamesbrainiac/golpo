import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';

import '../support/companion_card_harness.dart';

/// Usage: nothing is linked
Future<void> nothingIsLinked(WidgetTester tester) async {
  expect(find.byKey(companionReadKey), findsNothing);
  expect(find.byKey(companionUnlinkKey), findsNothing);
  expect(cardScenario.picker.discarded, hasLength(1));
}
