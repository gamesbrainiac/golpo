import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: they mention chapters only and no timestamp-to-text mapping is shown
Future<void> theyMentionChaptersOnlyAndNoTimestamptotextMappingIsShown(
  WidgetTester tester,
) async {
  final shown = [
    for (final t in tester.widgetList<Text>(find.byType(Text))) ?t.data,
  ];
  expect(shown.any((s) => s.contains('chapter')), isTrue);
  final claim = RegExp(
    r'\d+:\d\d|timestamp|second|minute|sentence|word|paragraph',
    caseSensitive: false,
  );
  expect(shown.where(claim.hasMatch), isEmpty);
}
