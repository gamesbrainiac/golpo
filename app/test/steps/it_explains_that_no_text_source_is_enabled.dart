import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/link/link_text_screen.dart';

/// Usage: it explains that no text source is enabled
Future<void> itExplainsThatNoTextSourceIsEnabled(WidgetTester tester) async {
  expect(find.byKey(linkTextNoPluginKey), findsOneWidget);
  expect(find.text('No text source is enabled'), findsOneWidget);
}
