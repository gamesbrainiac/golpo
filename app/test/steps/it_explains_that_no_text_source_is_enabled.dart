import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/link/link_text_screen.dart';

/// Usage: it explains that no text source is enabled
Future<void> itExplainsThatNoTextSourceIsEnabled(WidgetTester tester) async {
  expect(find.byKey(linkTextNoPluginKey), findsOneWidget);
  expect(find.text('No text source is enabled'), findsOneWidget);
  expect(
    find.text(
      'Choose an EPUB, MOBI or TXT file from this device. Golpo has no text '
      'source of its own, but a plugin you add can offer one.',
    ),
    findsOneWidget,
  );
}
