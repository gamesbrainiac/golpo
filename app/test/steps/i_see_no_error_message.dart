import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Words that make a message a report of a problem.
final _problem = RegExp(
  r'could not|couldn.t|error|fail|unreadable|not imported|network|internet|'
  r'connection|offline',
  caseSensitive: false,
);

/// Usage: I see no error message
///
/// No banner or text that reports a problem is on screen, and a snackbar is
/// only the plain report of what was imported ("1 book imported").
Future<void> iSeeNoErrorMessage(WidgetTester tester) async {
  expect(find.byType(MaterialBanner), findsNothing);
  expect(find.textContaining('Could not'), findsNothing);
  expect(find.textContaining('error'), findsNothing);
  for (final snack in tester.widgetList<SnackBar>(find.byType(SnackBar))) {
    final texts = [
      for (final t in tester.widgetList<Text>(
        find.descendant(of: find.byWidget(snack), matching: find.byType(Text)),
      ))
        t.data ?? '',
    ];
    for (final text in texts) {
      expect(text, isNot(matches(_problem)), reason: 'a snackbar says "$text"');
    }
  }
  expect(tester.takeException(), isNull);
}
