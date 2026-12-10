@Tags(['player-ui'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/chapter_list_sheet.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';

PlaybackEngine _engine(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
        .read(playbackEngineProvider)
        .requireValue;

Future<void> _openList(WidgetTester tester) async {
  await tester.tap(find.byKey(playerChapterButtonKey));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a long list opens scrolled to the current chapter, lazily', (
    tester,
  ) async {
    playerScenario.chapterCount = 300;
    await ensurePlayerOpen(tester);
    await _engine(tester).seekToChapter(199);
    await settlePlayer(tester);
    await _openList(tester);

    expect(find.byKey(chapterRowKey(199)), findsOneWidget);
    expect(find.byKey(chapterRowKey(0)), findsNothing);
    expect(find.byKey(chapterRowKey(299)), findsNothing);
    // Built lazily: only a screenful of rows exists.
    final rows = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('chapter-row-'),
    );
    expect(rows.evaluate().length, lessThan(20));
    // The current row is inside the sheet's visible area.
    final row = tester.getRect(find.byKey(chapterRowKey(199)));
    final list = tester.getRect(find.byKey(chapterListKey));
    expect(list.contains(row.center), isTrue);
    expect(row.height, greaterThanOrEqualTo(44));
  });

  testWidgets('the first chapter is current when the book starts', (
    tester,
  ) async {
    playerScenario.chapterCount = 12;
    await ensurePlayerOpen(tester);
    await _openList(tester);
    final label = tester.getSemantics(find.byKey(chapterRowKey(0))).label;
    expect(label, contains('Opening'));
    expect(label, contains('starts at'));
    expect(label, contains('length 5 minutes'));
    expect(label, endsWith('current chapter'));
    expect(find.text('Starts 0:00'), findsOneWidget);
    expect(find.text('5:00'), findsWidgets);
  });

  testWidgets('tapping a chapter seeks once and closes the sheet', (
    tester,
  ) async {
    playerScenario.chapterCount = 12;
    await ensurePlayerOpen(tester);
    await _openList(tester);
    testPlayer.backend.calls.clear();

    await tester.tap(find.byKey(chapterRowKey(3)));
    await settlePlayer(tester);
    await tester.pumpAndSettle();

    expect(testPlayer.backend.callsNamed('seek'), hasLength(1));
    expect(testPlayer.backend.position, const Duration(minutes: 15));
    expect(find.byKey(chapterListKey), findsNothing);
  });

  testWidgets('tapping a chapter while paused starts playback', (tester) async {
    playerScenario.chapterCount = 12;
    await ensurePlayerOpen(tester);
    await tester.tap(find.byKey(playerPlayPauseKey));
    await settlePlayer(tester);
    expect(testPlayer.backend.status.isSounding, isFalse);

    await _openList(tester);
    await tester.tap(find.byKey(chapterRowKey(1)));
    await settlePlayer(tester);
    await tester.pumpAndSettle();

    expect(testPlayer.backend.position, const Duration(minutes: 5));
    expect(testPlayer.backend.status.isSounding, isTrue);
  });

  testWidgets('the highlight follows the chapter while the sheet is open', (
    tester,
  ) async {
    playerScenario.chapterCount = 12;
    await ensurePlayerOpen(tester);
    await _openList(tester);
    String labelOf(int i) =>
        tester.getSemantics(find.byKey(chapterRowKey(i))).label;
    expect(labelOf(0), endsWith('current chapter'));
    expect(labelOf(1), isNot(endsWith('current chapter')));

    await _engine(tester).nextChapter();
    await settlePlayer(tester);
    await tester.pump();

    expect(labelOf(0), isNot(endsWith('current chapter')));
    expect(labelOf(1), endsWith('current chapter'));
  });

  testWidgets('a book without chapter metadata lists its fallback chapter', (
    tester,
  ) async {
    playerScenario.withChapters = false;
    await ensurePlayerOpen(tester);
    await _openList(tester);
    expect(find.byKey(chapterListKey), findsOneWidget);
    expect(find.byKey(chapterRowKey(0)), findsOneWidget);
    expect(find.byKey(chapterRowKey(1)), findsNothing);
  });
}
