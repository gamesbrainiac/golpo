import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/plugin_report_harness.dart';

/// Usage: the hostile name appears in it as plain text of at most {40} characters that mentions nobody
Future<void>
theHostileNameAppearsInItAsPlainTextOfAtMostCharactersThatMentionsNobody(
  WidgetTester tester,
  num param1,
) async {
  final fields = shownReportAddress(tester).queryParameters;
  // One pair of backticks around the name and one around the version: the
  // name is quoted whole, and nothing in quotes is a mention or Markdown.
  final quoted = RegExp('`([^`]*)`');
  for (final text in fields.values) {
    final parts = [for (final m in quoted.allMatches(text)) m.group(1)!];
    expect(parts, ['Books&body= @someone gnp.exe and a good…', '1.2.0']);
    expect(parts.first.characters.length, lessThanOrEqualTo(param1));
    expect(text.replaceAll(quoted, ''), isNot(contains('@')));
  }
}
