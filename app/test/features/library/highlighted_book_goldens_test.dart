// Goldens of the highlighted tile and the mini player (LIB-324), on a phone
// and a tablet in both themes. Regenerate from `app/`:
//   fvm flutter test --update-goldens test/features/library/highlighted_book_goldens_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/library_search_field.dart';
import 'package:golpo/features/library/widgets/library_search_results.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/highlighted_harness.dart';
import '../../support/library_harness.dart';
import '../../support/library_reveal.dart';
import '../../support/player_ui_harness.dart';
import '../../support/real_font_harness.dart';

Future<void> _golden(String name) => expectLater(
  find.byType(MaterialApp),
  matchesGoldenFile('goldens/highlighted_book_$name.png'),
);

/// A folder and books, with "Treasure Island" playing in the middle of them.
Future<void> _open(
  WidgetTester tester,
  Size size,
  double scale,
  Brightness brightness,
) async {
  playerScenario
    ..title = 'Treasure Island'
    ..author = 'Robert Louis Stevenson';
  useRealFontWindow(tester, size, scale, brightness);
  await testLibrary.addFolder('For the train');
  for (final (title, author, percent) in [
    ('Dracula', 'Bram Stoker', 62),
    ('Pride and Prejudice', 'Jane Austen', 0),
    ('Around the World in Eighty Days', 'Jules Verne', 8),
    ('Walden', 'Henry David Thoreau', 23),
    ('Moby-Dick', 'Herman Melville', 41),
  ]) {
    await testLibrary.addBook(title, author: author, percent: percent);
  }
  await ensureBookLoaded(tester);
  await appEngine(tester).seek(const Duration(minutes: 32, seconds: 30));
  await settlePlayer(tester);
  // The book was opened from its place further down.
  tester.state<ScrollableState>(libraryScrollable).position.jumpTo(0);
  await tester.pumpAndSettle();
  expect(find.byKey(miniPlayerKey), findsOneWidget);
  expect(tester.takeException(), isNull);
}

void main() {
  setUpAll(useRealFonts);

  for (final (name, size, brightness) in const [
    ('phone_dark', Size(390, 844), Brightness.dark),
    ('phone_light', Size(390, 844), Brightness.light),
    ('tablet_dark', Size(1280, 800), Brightness.dark),
    ('tablet_light', Size(1280, 800), Brightness.light),
  ]) {
    testWidgets('playing, $name', tags: ['golden'], (tester) async {
      await _open(tester, size, 1, brightness);
      expect(shownTitles(tester).first, 'Treasure Island');
      await _golden(name);
    });
  }

  testWidgets('on a narrow phone at text 2.0', tags: ['golden'], (
    tester,
  ) async {
    await _open(tester, const Size(360, 640), 2, Brightness.dark);
    await _golden('narrow_phone_text200');
  });

  testWidgets('in search results', tags: ['golden'], (tester) async {
    await _open(tester, const Size(390, 844), 1, Brightness.dark);
    await tester.tap(find.byKey(librarySearchButtonKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(librarySearchFieldKey), 'r');
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(librarySearchResultsKey),
      const Offset(0, -400),
    );
    await tester.pumpAndSettle();
    expect(highlightedTitles(), ['Treasure Island']);
    await _golden('search_dark');
  });

  testWidgets('in selection mode, in its usual place', tags: ['golden'], (
    tester,
  ) async {
    await _open(tester, const Size(1280, 800), 1, Brightness.dark);
    await tester.longPress(highlightedTile);
    await tester.pumpAndSettle();
    expect(shownTitles(tester).last, 'Treasure Island');
    await _golden('selection_dark');
  });
}
