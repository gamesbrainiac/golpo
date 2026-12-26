// The other list screens at the device's own font and text scaling (LIB-321):
// search results, bookmarks, the queue, chapters, the plugin list, a plugin's
// acquisition history and the unlinked texts, in the four windows of
// `large_text_real_fonts_test.dart`, at 1.0, 1.3 and 2.0, light and dark. Each
// is checked for overflow only; what the result shows is the job of the
// screen's own tests.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/unlinked/unlinked_texts_types.dart';
import 'package:golpo/features/player/chapter_list_sheet.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/text/chrome/reader_contents_sheet.dart';
import 'package:golpo/features/plugins/detail/plugin_acquisition_history.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/bookmark_harness.dart';
import '../../support/chrome_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/queue_harness.dart';
import '../../support/real_font_harness.dart';
import '../../support/search_harness.dart';
import '../../support/unlinked_texts_harness.dart';
import '../player/text/reader_fixtures.dart';

const _themes = [('dark', Brightness.dark), ('light', Brightness.light)];

const _longTitle = 'The Strange Case of Doctor Jekyll and Mister Hyde';

void _case(
  String name,
  Size size,
  double scale,
  Brightness brightness,
  Future<void> Function(WidgetTester tester) body,
) => testWidgets(name, (tester) async {
  useRealFontWindow(tester, size, scale, brightness);
  await expectNoFrameworkErrors((problems) async {
    await body(tester);
    await tester.pump();
  });
});

/// The row at [key] lies in [list] and about at its middle: the offset a long
/// list opens at is worked out from the row height, so a row height that is
/// not the real one would leave the current row far off.
void _expectCentred(WidgetTester tester, Key list, Key row) {
  final listRect = tester.getRect(find.byKey(list));
  final rowRect = tester.getRect(find.byKey(row));
  expect(listRect.contains(rowRect.center), isTrue, reason: 'in view');
  expect(
    (rowRect.center.dy - listRect.center.dy).abs(),
    lessThanOrEqualTo(rowRect.height / 2 + 0.5),
    reason: 'in the middle',
  );
}

void main() {
  setUpAll(useRealFonts);

  for (final (windowName, size) in realFontWindows) {
    testWidgets('a long chapter list opens on the current chapter at 2.0, '
        '$windowName', (tester) async {
      useRealFontWindow(tester, size, 2.0, Brightness.dark);
      playerScenario.chapterCount = 300;
      await ensurePlayerOpen(tester);
      await ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
          .read(playbackEngineProvider)
          .requireValue
          .seekToChapter(199);
      await settlePlayer(tester);
      await tester.tap(find.byKey(playerChapterButtonKey));
      await tester.pumpAndSettle();
      _expectCentred(tester, chapterListKey, chapterRowKey(199));
    });

    testWidgets('a long reader contents opens on the current entry at 2.0, '
        '$windowName', (tester) async {
      final rig = ChromeRig(
        FakeReaderSource([
          for (var c = 0; c < 3000; c++) plainChapter(c, 1, title: 'Entry $c'),
        ]),
        size: size,
        textScaler: const AndroidTextScaler(2.0),
      );
      rig.positions.restoredAt = const TextLocation(chapterIndex: 1500);
      await rig.pump(tester);
      await rig.openContents(tester);
      _expectCentred(tester, readerContentsListKey, readerContentsRowKey(1500));
    });
  }

  for (final (themeName, brightness) in _themes) {
    for (final scale in realFontScales) {
      for (final (windowName, size) in realFontWindows) {
        group('$themeName, text $scale, $windowName', () {
          _case('search results', size, scale, brightness, (tester) async {
            await showSearchItems(tester, [
              for (var i = 0; i < 4; i++)
                PluginBookItem(
                  id: 'item-$i',
                  title: '$_longTitle $i',
                  authors: const ['Robert Louis Stevenson', 'Another Author'],
                  narrators: const ['A Very Long Narrator Name'],
                  durationSeconds: 3 * 3600 + 25 * 60,
                  availability: const FreeAvailability(),
                ),
            ]);
          });

          _case('bookmarks', size, scale, brightness, (tester) async {
            final service = await loadBookWithoutBookmarks(tester);
            expect(service, isNotNull);
            await addBookmark(
              tester,
              service,
              const Duration(minutes: 12, seconds: 5),
              note: 'A note about the strange case of the door at the corner',
            );
            await addBookmark(tester, service, const Duration(hours: 1));
            await openBookmarkSheet(tester);
          });

          _case('queue', size, scale, brightness, (tester) async {
            await queueBooks(tester, [_longTitle, 'Dracula', 'Emma']);
            await openQueueSheet(tester);
          });

          _case('chapters', size, scale, brightness, (tester) async {
            playerScenario.chapterCount = 12;
            await ensurePlayerOpen(tester);
            await tester.tap(find.byKey(playerChapterButtonKey));
            await tester.pumpAndSettle();
            expect(find.byKey(chapterListKey), findsOneWidget);
          });

          _case('reader contents', size, scale, brightness, (tester) async {
            final rig = ChromeRig(
              FakeReaderSource([
                for (var c = 0; c < 12; c++)
                  plainChapter(
                    c,
                    4,
                    title: c == 3
                        ? 'Chapter the Fourth, in Which the Strange Case of '
                              'the Door at the Corner Is Told at Some Length'
                        : 'Title $c',
                  ),
              ]),
              size: size,
              dark: brightness == Brightness.dark,
              textScaler: AndroidTextScaler(scale),
            );
            await rig.pump(tester);
            await rig.openContents(tester);
            expect(find.byKey(readerContentsListKey), findsOneWidget);
          });

          _case('the plugin list', size, scale, brightness, (tester) async {
            pluginScenario.plugin('Mock Store');
            pluginScenario.plugin('A Plugin With A Rather Long Name');
            await openPluginScreen(tester, pluginsLocation);
          });

          _case('acquisition history', size, scale, brightness, (tester) async {
            final p = pluginScenario.plugin('Mock Store');
            pluginScenario.acquisitionHistory.addAll([
              for (var i = 0; i < 3; i++)
                AcquisitionAttempt(
                  id: 'a$i',
                  pluginId: p.id,
                  pluginName: p.name,
                  sourceId: 'item-$i',
                  title: '$_longTitle $i',
                  method: 'credit',
                  creditCost: 1,
                  outcome: AcquisitionOutcome.completed,
                  startedAt: DateTime(scenarioNow.year, 3, 5, 12),
                  finishedAt: DateTime(scenarioNow.year, 3, 5, 12),
                ),
            ]);
            await openPluginScreen(tester, pluginDetailLocation(p.id));
            await tester.scrollUntilVisible(
              find.byKey(acquisitionRecordKey('a2')),
              200,
              scrollable: find.descendant(
                of: find.byKey(detailListKey),
                matching: find.byType(Scrollable),
              ),
            );
          });

          _case('unlinked texts', size, scale, brightness, (tester) async {
            unlinkedScenario.port.setTexts([
              draculaText,
              emmaText,
              const UnlinkedText(
                id: 'long',
                title: _longTitle,
                format: 'EPUB',
                sizeBytes: 3400000,
              ),
            ]);
            await openUnlinkedTexts(tester);
          });
        });
      }
    }
  }
}
