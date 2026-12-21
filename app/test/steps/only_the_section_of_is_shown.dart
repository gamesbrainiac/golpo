import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/search_harness.dart';

/// Usage: only the section of {'Mock Store'} is shown
Future<void> onlyTheSectionOfIsShown(WidgetTester tester, String param1) async {
  final headers = find.byWidgetPredicate((w) {
    final key = w.key;
    return key is ValueKey<String> && key.value.startsWith('search-section:');
  });
  expect(headers, findsOneWidget);
  expect(
    tester.widget(headers).key,
    ValueKey('search-section:${sourceIdOf(param1)}'),
  );
}
