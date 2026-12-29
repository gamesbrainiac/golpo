// Goldens of grouping by dragging and of the folder tile (LIB-325), on a
// phone and a tablet in both themes. Regenerate from `app/`:
//   fvm flutter test --update-goldens test/features/library/group_goldens_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/organize/shelf_drag.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/drag_harness.dart';
import '../../support/library_harness.dart';
import '../../support/real_font_harness.dart';
import '../../support/shell_harness.dart';

Future<void> _golden(String name) => expectLater(
  find.byType(MaterialApp),
  matchesGoldenFile('goldens/group_$name.png'),
);

/// The shelf of the approved pictures: the book played last, two folders and
/// books.
Future<void> _open(
  WidgetTester tester,
  Size size,
  double scale,
  Brightness brightness,
) async {
  useRealFontWindow(tester, size, scale, brightness);
  final classics = await testLibrary.addFolder('Classics');
  final stories = await testLibrary.addFolder('Short stories');
  await testLibrary.addFolder('Empty');
  Future<void> books(List<String> titles, {String? parentId}) async {
    for (final title in titles) {
      await testLibrary.addBook(title, author: 'An Author', parentId: parentId);
    }
  }

  await books([
    'Pride and Prejudice',
    'Walden',
    'Moby-Dick',
    'The Secret Garden',
    'Emma',
  ], parentId: classics.id);
  await testLibrary.addFolder('Older', parentId: stories.id);
  await books(['The Time Machine', 'The Odyssey'], parentId: stories.id);
  await books(['Dracula', 'Frankenstein', 'Middlemarch']);
  await testLibrary.addBook(
    'Treasure Island',
    author: 'Robert Louis Stevenson',
    percent: 54,
  );
  await testLibrary.markPlayed('Treasure Island');
  await pumpGolpoApp(tester);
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
    testWidgets('over a folder, $name', tags: ['golden'], (tester) async {
      await _open(tester, size, 1, brightness);
      await liftTile(tester, 'Short stories');
      await moveFinger(tester, middleOf(tester, 'Classics'));
      await _golden('add_$name');
      await letGo(tester);
    });

    testWidgets('over a gap, $name', tags: ['golden'], (tester) async {
      await _open(tester, size, 1, brightness);
      await liftTile(tester, 'Short stories');
      await moveFinger(tester, gapBefore(tester, 'Classics'));
      expect(find.byKey(shelfGapHintKey), findsOneWidget);
      await _golden('gap_$name');
      await letGo(tester);
    });

    testWidgets('grouped, with Undo, $name', tags: ['golden'], (tester) async {
      await _open(tester, size, 1, brightness);
      await testLibrary.repository.reorder(null, [
        for (final title in ['Dracula', 'Frankenstein'])
          testLibrary.bookIds[title]!,
        for (final i in await testLibrary.repository.listChildren(null))
          if (i.title != 'Dracula' && i.title != 'Frankenstein') i.id,
      ]);
      await tester.pumpAndSettle();
      await dragOntoMiddle(tester, 'Dracula', 'Frankenstein');
      await _golden('done_$name');
    });

    testWidgets('Move to begins with New folder, $name', tags: ['golden'], (
      tester,
    ) async {
      await _open(tester, size, 1, brightness);
      await openMoveSheet(tester, 'Treasure Island');
      await _golden('sheet_$name');
    });
  }

  testWidgets('over the highlighted tile', tags: ['golden'], (tester) async {
    await _open(tester, const Size(390, 844), 1, Brightness.dark);
    await liftTile(tester, 'Classics');
    await moveFinger(tester, middleOf(tester, 'Treasure Island'));
    await _golden('highlighted_phone_dark');
    await letGo(tester);
  });

  for (final (name, size) in const [
    ('phone', Size(360, 640)),
    ('tablet', Size(1280, 800)),
  ]) {
    testWidgets('at text 2.0, $name', tags: ['golden'], (tester) async {
      await _open(tester, size, 2, Brightness.dark);
      await openMoveSheet(tester, 'Treasure Island');
      await _golden('sheet_${name}_text200');
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await liftTile(tester, 'Treasure Island');
      await moveFinger(tester, middleOf(tester, 'Classics'));
      await _golden('add_${name}_text200');
      await letGo(tester);
      expect(tester.takeException(), isNull);
    });
  }
}
