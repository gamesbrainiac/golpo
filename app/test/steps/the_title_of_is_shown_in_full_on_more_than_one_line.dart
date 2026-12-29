import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';

/// Usage: the title of {'Around the World in Eighty Days'} is shown in full on more than one line
Future<void> theTitleOfIsShownInFullOnMoreThanOneLine(
  WidgetTester tester,
  String param1,
) async {
  final paragraph = tester.renderObject<RenderParagraph>(
    find
        .descendant(of: bookRowFinder(param1), matching: find.text(param1))
        .first,
  );
  expect(paragraph.didExceedMaxLines, isFalse, reason: 'title is cut');
  final lines = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: param1.length),
  );
  expect(lines.length, greaterThan(1));
}
