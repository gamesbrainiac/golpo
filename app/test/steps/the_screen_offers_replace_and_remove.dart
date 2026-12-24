import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_secret_row.dart';

/// Usage: the screen offers Replace and Remove
Future<void> theScreenOffersReplaceAndRemove(WidgetTester tester) async {
  expect(
    find.descendant(
      of: find.byKey(secretSaveKey),
      matching: find.text('Replace'),
    ),
    findsOneWidget,
  );
  expect(find.byKey(secretRemoveKey), findsOneWidget);
}
