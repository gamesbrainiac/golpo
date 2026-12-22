import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/link/link_text_screen.dart';

/// Usage: it links to Settings, Plugins
Future<void> itLinksToSettingsPlugins(WidgetTester tester) async {
  expect(find.byKey(linkTextOpenPluginsKey), findsOneWidget);
  expect(
    find.descendant(
      of: find.byKey(linkTextOpenPluginsKey),
      matching: find.text('Settings, Plugins'),
    ),
    findsOneWidget,
  );
}
