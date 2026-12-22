import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';

import '../support/companion_card_harness.dart';

/// Usage: the file is copied and validated and linked
///
/// One run went through the ingest, no copy is left in the picker's cache and
/// the card no longer shows progress.
Future<void> theFileIsCopiedAndValidatedAndLinked(WidgetTester tester) async {
  expect(cardScenario.gateway.runs, hasLength(1));
  expect(cardScenario.picker.discarded, hasLength(1));
  expect(find.byKey(companionProgressKey), findsNothing);
  expect(find.byKey(companionReadKey), findsOneWidget);
}
