import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/link/link_text_screen.dart';

import '../support/search_harness.dart';

/// Usage: the plugin sections say {'Offline'}
Future<void> thePluginSectionsSay(WidgetTester tester, String text) async {
  expect(find.text(text), findsWidgets);
  expect(find.byKey(linkTextOfflineKey), findsOneWidget);
  expect(searchScenario.textPort.calls, isEmpty, reason: 'no network use');
}
