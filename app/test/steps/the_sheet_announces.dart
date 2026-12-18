import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: the sheet announces {'Sign in to Mock Store'}
///
/// The sheet said it when it opened, and its title is a heading.
Future<void> theSheetAnnounces(WidgetTester tester, String words) async {
  expect(tester.takeAnnouncements().map((a) => a.message), contains(words));
  final headings = find.semantics.byFlag(SemanticsFlag.isHeader);
  expect(headings.evaluate().map((n) => n.label), contains(words));
}
