import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/outside_app_text.dart';

import '../support/notification_privacy_harness.dart';

/// Usage: it contains titles and counts only
Future<void> itContainsTitlesAndCountsOnly(WidgetTester tester) async {
  final w = privacyWorld;
  expect(w.locked, isTrue, reason: 'the scenario locks the device first');
  expect(w.texts, isNotEmpty);
  for (final t in w.texts) {
    expect(OutsideAppText.line(t), t, reason: '"$t" is not clean text');
  }
  for (final n in w.notifications) {
    expect(n.publicOnLockScreen, isTrue, reason: n.title);
  }
  // The Android summary and the Live Activity carry no field but these.
  expect(w.summaryMap.keys.toSet(), {
    'progress',
    'title',
    'entryId',
    'percent',
    'text',
    'queued',
    'paused',
    'limited',
    'spoken',
  });
  expect(w.activityMap.keys.toSet(), {
    'title',
    'phase',
    'bytesDone',
    'totalBytes',
    'secondsLeft',
    'queued',
    // The opaque id the island's buttons act on (task 3.31), never drawn.
    'entryId',
  });
  expect(
    w.summaryMap['text'],
    '42% · 210 MB of 500 MB · 12 min left · 2 queued',
  );
  expect(w.activityMap['title'], 'Dracula');
}
