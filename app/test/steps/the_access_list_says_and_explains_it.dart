import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_access_section.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the access list says {'Can contact any website'} and explains it
Future<void> theAccessListSaysAndExplainsIt(
  WidgetTester tester,
  String param1,
) async {
  final line = find.byKey(accessAnyWebsiteKey, skipOffstage: false);
  await tester.scrollUntilVisible(
    line,
    100,
    scrollable: find.byType(Scrollable).last,
  );
  for (final text in [param1, anyWebsiteExplanation(keys: true)]) {
    expect(
      find.descendant(of: line, matching: find.text(text)),
      findsOneWidget,
    );
  }
  // The named website beside it is still listed, and `*` is never shown raw.
  expect(find.byKey(accessDomainKey('api.mockstore.test')), findsOneWidget);
  expect(find.text('*'), findsNothing);
}
