import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the text is not bold
///
/// The row's title is one plain span: no child spans, so no markup was
/// applied, and its weight is below bold.
Future<void> theTextIsNotBold(WidgetTester tester) async {
  final title = searchScenario.shownTitle!;
  final paragraph = tester.widget<RichText>(
    find.descendant(
      of: shownSearchRow,
      matching: find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText() == title,
      ),
    ),
  );
  final span = paragraph.text as TextSpan;
  expect(span.children, anyOf(isNull, isEmpty));
  final weight = span.style?.fontWeight ?? FontWeight.normal;
  expect(weight.value, lessThan(FontWeight.w600.value));
}
