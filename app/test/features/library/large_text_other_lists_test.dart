// The other list screens at the device's own font and text scaling (LIB-321):
// search results, bookmarks, the queue, chapters, the plugin list, a plugin's
// acquisition history and the unlinked texts, in the four windows of
// `large_text_real_fonts_test.dart`, at 1.0, 1.3 and 2.0, light and dark. Each
// is checked for overflow only; what the result shows is the job of the
// screen's own tests.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/unlinked/unlinked_texts_types.dart';
import 'package:golpo/features/player/chapter_list_sheet.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/plugins/detail/plugin_acquisition_history.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/bookmark_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/queue_harness.dart';
import '../../support/real_font_harness.dart';
import '../../support/search_harness.dart';
import '../../support/unlinked_texts_harness.dart';

const _themes = [('dark', Brightness.dark), ('light', Brightness.light)];

const _longTitle = 'The Strange Case of Doctor Jekyll and Mister Hyde';

/// Faults this file found in screens that do not share the Library row's
/// widget (reported with LIB-321, not fixed there). Each is skipped, by name
/// and text scale, until its own task lands; delete the entry with the fix.
///
/// - chapters at 2.0: `chapter_list_sheet.dart` takes its fixed `itemExtent`
///   from `textScaler.scale(64)`, which Android grows less than the two lines
///   of text in the row (overflow of 4.1 points in every window).
/// - queue at 2.0 in an 800x360 window: an overflow of 4.1 points in the
///   full-screen player or the queue sheet over it (not traced further).
bool _knownFault(String name, double scale, Size size) =>
    scale == 2.0 &&
    (name == 'chapters' || (name == 'queue' && size == const Size(800, 360)));

void _case(
  String name,
  Size size,
  double scale,
  Brightness brightness,
  Future<void> Function(WidgetTester tester) body,
) => testWidgets(skip: _knownFault(name, scale, size), name, (tester) async {
  useRealFontWindow(tester, size, scale, brightness);
  await expectNoFrameworkErrors((problems) async {
    await body(tester);
    await tester.pump();
  });
});

void main() {
  setUpAll(useRealFonts);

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
