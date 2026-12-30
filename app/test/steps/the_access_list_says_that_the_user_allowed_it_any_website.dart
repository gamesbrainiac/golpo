import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_access_section.dart';
import 'package:golpo/features/plugins/detail/plugin_any_website_row.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the access list says that the user allowed it any website
Future<void> theAccessListSaysThatTheUserAllowedItAnyWebsite(
  WidgetTester tester,
) async {
  final line = find.byKey(accessAnyWebsiteKey, skipOffstage: false);
  expect(
    find.descendant(
      of: line,
      matching: find.text('Can contact any website (allowed by you)'),
      skipOffstage: false,
    ),
    findsOneWidget,
  );
  final shown = tester.widget<Switch>(
    find.byKey(accessAllowAnyWebsiteKey, skipOffstage: false),
  );
  expect(shown.value, isTrue);
}
