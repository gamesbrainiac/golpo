import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the empty state explains how to add audiobooks
Future<void> theEmptyStateExplainsHowToAddAudiobooks(
  WidgetTester tester,
) async {
  expect(
    find.descendant(
      of: find.byKey(const ValueKey('library-empty-state')),
      matching: find.textContaining('Add audiobooks'),
    ),
    findsOneWidget,
  );
}
