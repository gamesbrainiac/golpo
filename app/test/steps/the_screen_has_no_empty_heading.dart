import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the screen has no empty heading
Future<void> theScreenHasNoEmptyHeading(WidgetTester tester) async {
  for (final e
      in find
          .byWidgetPredicate(
            (w) => w is Semantics && w.properties.header == true,
          )
          .evaluate()) {
    final text = find.descendant(
      of: find.byElementPredicate((x) => x == e),
      matching: find.byType(Text),
    );
    expect(text, findsWidgets);
    for (final t in tester.widgetList<Text>(text)) {
      expect((t.data ?? '').trim(), isNotEmpty);
    }
  }
}
