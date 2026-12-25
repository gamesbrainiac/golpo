// A stored book plays with the device offline (task 3.9 of add-playback):
// the player, its transport, chapters, speed, sleep timer, bookmarks, queue,
// output picker and the Text tab work, show no network error or spinner, and
// make no request of their own.
@Tags(['player-ui'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';
import 'package:golpo/features/player/chapter_list_sheet.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/queue_sheet.dart';
import 'package:golpo/features/player/sleep_timer_sheet.dart';
import 'package:golpo/features/player/speed_sheet.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/bookmark_harness.dart';
import '../../support/fake_connectivity_source.dart';
import '../../support/outbound_requests.dart';
import '../../support/player_harness.dart';
import '../../support/player_text_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/queue_harness.dart';
import '../../support/shell_harness.dart';
import '../../support/sleep_timer_harness.dart';
import '../../theme/font_loader.dart';

final _networkWords = RegExp(
  r'offline|no connection|network|internet|try again|retry',
  caseSensitive: false,
);

/// No spinner, no network wording, no exception on the screen right now.
void _expectNoNetworkState(WidgetTester tester, String when) {
  expect(tester.takeException(), isNull, reason: when);
  expect(find.byType(CircularProgressIndicator), findsNothing, reason: when);
  expect(find.textContaining(_networkWords), findsNothing, reason: when);
}

Future<void> _closeSheet(WidgetTester tester) async {
  await tester.tapAt(const Offset(10, 10));
  await tester.pumpAndSettle();
  expect(find.byType(BottomSheet), findsNothing);
}

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('every part of the player works offline and asks nothing', (
    tester,
  ) async {
    final recorder = OutboundRecorder();
    addTearDown(recorder.install());
    playerScenario.chapterCount = 3;
    await openPlayerWithText(
      tester,
      connectivity: offlineConnectivityOverride(),
    );
    _expectNoNetworkState(tester, 'player opened');

    // Play, pause and play; skip; chapters.
    final backend = testPlayer.backend;
    testPlayer.clock.advance(const Duration(seconds: 60));
    await settlePlayer(tester);
    expect(backend.status.playing, isTrue);
    await tester.tap(find.byKey(playerPlayPauseKey));
    await settlePlayer(tester);
    expect(backend.status.playing, isFalse);
    await tester.tap(find.byKey(playerPlayPauseKey));
    await settlePlayer(tester);
    expect(backend.status.isSounding, isTrue);
    final before = backend.position;
    await tester.tap(find.byKey(playerSkipForwardKey));
    await settlePlayer(tester);
    expect(backend.position, greaterThan(before));
    await tester.tap(find.byKey(playerNextChapterKey));
    await settlePlayer(tester);
    expect(backend.position, const Duration(minutes: 20));
    _expectNoNetworkState(tester, 'after seeking');

    // Chapter list: jump.
    await tester.tap(find.byKey(playerChapterButtonKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(chapterRowKey(0)));
    await tester.pumpAndSettle();
    expect(backend.position, Duration.zero);
    _expectNoNetworkState(tester, 'chapter list');

    // Speed.
    await tester.tap(find.byKey(playerSpeedKey));
    await tester.pumpAndSettle();
    final faster = speedPresets.firstWhere((s) => s.value > 1.4);
    await tester.tap(find.byKey(speedPresetKey(faster)));
    await tester.pumpAndSettle();
    expect(backend.speed, faster.value);
    _expectNoNetworkState(tester, 'speed sheet');
    await _closeSheet(tester);

    // Sleep timer.
    await tester.tap(find.byKey(playerSleepTimerKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(sleepPresetKey(15)));
    await tester.pumpAndSettle();
    expect((await appSleepTimer(tester)).state.isRunning, isTrue);
    _expectNoNetworkState(tester, 'sleep timer');

    // Bookmarks.
    final service = await bookmarkService(tester);
    await addBookmark(tester, service, const Duration(minutes: 2), note: 'Hi');
    await tester.tap(find.byKey(playerBookmarksKey));
    await tester.pumpAndSettle();
    expect(find.byKey(bookmarkListKey), findsOneWidget);
    _expectNoNetworkState(tester, 'bookmarks');
    await _closeSheet(tester);

    // Queue.
    final engine = await queueEngine(tester);
    engine.queue.add((await seedQueueBook('Emma')).id);
    await tester.pump(const Duration(milliseconds: 10));
    await tester.tap(find.byKey(playerQueueKey));
    await tester.pumpAndSettle();
    expect(find.byKey(queueListKey), findsOneWidget);
    _expectNoNetworkState(tester, 'queue');
    await _closeSheet(tester);

    // The Text tab of a linked text.
    await tester.tap(find.byKey(playerTabTextKey));
    await settleText(tester);
    _expectNoNetworkState(tester, 'text tab');
    await tester.tap(find.byKey(playerTabCoverKey));
    await settleText(tester);

    // The output picker: the phone's own outputs, no Cast error.
    await tester.ensureVisible(find.byKey(playerOutputKey));
    await tester.tap(find.byKey(playerOutputKey));
    await tester.pumpAndSettle();
    expect(find.text('Play on'), findsOneWidget);
    expect(find.text('This phone'), findsOneWidget);
    _expectNoNetworkState(tester, 'output picker');

    expect(recorder.requests, isEmpty, reason: 'no request from the player');
  });

  testWidgets('the cover comes from local storage while offline', (
    tester,
  ) async {
    final recorder = OutboundRecorder();
    addTearDown(recorder.install());
    await pumpGolpoApp(tester, connectivity: offlineConnectivityOverride());
    await ensurePlayerOpen(tester);
    expect(find.byKey(playerCoverKey), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(recorder.requests, isEmpty);
  });
}
