import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';

/// Usage: the screen is unchanged
Future<void> theScreenIsUnchanged(WidgetTester tester) async {
  expect(find.byKey(companionAddFileKey), findsOneWidget);
  expect(find.byKey(companionFindKey), findsOneWidget);
  expect(find.byKey(companionProgressKey), findsNothing);
  expect(find.byKey(companionDismissKey), findsNothing);
  expect(find.byKey(companionReadKey), findsNothing);
}
