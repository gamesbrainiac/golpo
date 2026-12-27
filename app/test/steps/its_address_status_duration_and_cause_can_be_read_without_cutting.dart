import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/log/log_entry_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/plugin_log_harness.dart';

/// Usage: its address, status, duration and cause can be read without cutting
Future<void> itsAddressStatusDurationAndCauseCanBeReadWithoutCutting(
  WidgetTester tester,
) async {
  expect(tester.takeException(), isNull);
  final info = scenarioLog.entries.single.fields!;
  for (final value in [
    '${info['url']}',
    'Nothing was sent (Refused by Golpo)',
    '2 ms',
    '${info['detail']}',
  ]) {
    final text = find.text(value);
    await tester.scrollUntilVisible(
      text,
      100,
      scrollable: find.descendant(
        of: find.byKey(logEntryListKey),
        matching: find.byType(Scrollable),
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: text, matching: find.byType(RichText)),
    );
    expect(paragraph.didExceedMaxLines, isFalse, reason: value);
    expect(paragraph.overflow, isNot(TextOverflow.ellipsis), reason: value);
    final box = tester.getRect(text);
    expect(box.left, greaterThanOrEqualTo(0), reason: value);
    expect(
      box.right,
      lessThanOrEqualTo(tester.view.physicalSize.width),
      reason: value,
    );
    expect(tester.takeException(), isNull, reason: value);
  }
}
