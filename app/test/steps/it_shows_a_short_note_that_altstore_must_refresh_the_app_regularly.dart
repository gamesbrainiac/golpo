import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/about/install_source_text.dart';

import '../support/about_harness.dart';

/// Usage: it shows a short note that AltStore must refresh the app regularly
///
/// The note is a text of About itself (not only a constant), says AltStore,
/// refreshing and the 7 days, and is short.
Future<void> itShowsAShortNoteThatAltstoreMustRefreshTheAppRegularly(
  WidgetTester tester,
) async {
  final note = find.byKey(const ValueKey('about-refresh-note'));
  expect(note, findsOneWidget);
  final shown = aboutTexts(tester)
      .where((t) => t.contains('AltStore must refresh'));
  expect(shown, hasLength(1));
  expect(shown.single, iosRefreshNoteLine());
  expect(shown.single, contains('every 7 days'));
  expect(shown.single.length, lessThan(160), reason: 'a short note');
}
