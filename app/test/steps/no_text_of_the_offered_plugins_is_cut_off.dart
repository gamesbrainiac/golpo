import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/offered_plugins.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: no text of the offered plugins is cut off
Future<void> noTextOfTheOfferedPluginsIsCutOff(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  final texts = find.descendant(
    of: find.byKey(offeredPluginsKey),
    matching: find.byType(RichText),
  );
  expect(texts, findsWidgets);
  for (final element in texts.evaluate()) {
    final render = element.renderObject! as RenderParagraph;
    expect(
      render.didExceedMaxLines,
      isFalse,
      reason: render.text.toPlainText(),
    );
  }
}
