// Dragging tiles of the shelf (LIB-325): the zones, what shows before letting
// go, scrolling at the edge and the paths beside the spec's scenarios.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/organize/organize_actions.dart';
import 'package:golpo/features/library/organize/organize_text.dart';
import 'package:golpo/features/library/organize/shelf_drag.dart';
import 'package:golpo/features/library/widgets/folder_covers.dart';
import 'package:golpo/features/library/widgets/library_search_field.dart';
import 'package:golpo/features/player/mini_player.dart' show miniPlayerKey;
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/drag_harness.dart';
import '../../support/highlighted_harness.dart';
import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/library_reveal.dart';
import '../../support/player_ui_harness.dart' show appContainer;
import '../../support/selection_checks.dart';
import '../../support/shell_harness.dart';

Future<List<String>> _root() async => [
  for (final i in await testLibrary.repository.listChildren(null)) i.title,
];

String _words(WidgetTester tester, Key key) => tester
    .widget<Text>(
      find.descendant(of: find.byKey(key), matching: find.byType(Text)),
    )
    .data!;

void main() {
  testWidgets('on a phone with two columns each zone is wide enough', (
    tester,
  ) async {
    useDevice(tester, phone);
    await seedLevel('Anna, Dune, Emma, Ulysses');
    await pumpGolpoApp(tester);
    final left = tester.getRect(tileFinder('Emma'));
    final right = tester.getRect(tileFinder('Ulysses'));
    expect(left.top, right.top, reason: 'two columns');
    // Anna is held over the line of Emma and Ulysses, point by point.
    await liftTile(tester, 'Anna');
    var group = 0;
    var gap = 0;
    for (var x = left.center.dx; x <= right.center.dx; x++) {
      await moveFinger(tester, Offset(x, left.top + 60));
      if (find.byKey(shelfGroupHintKey).evaluate().isNotEmpty) group++;
      if (find.byKey(shelfGapHintKey).evaluate().isNotEmpty) gap++;
    }
    expect(gap, greaterThanOrEqualTo(48));
    // Half of each tile was crossed, so this is the width of one middle.
    expect(group, greaterThanOrEqualTo(110));
    expect(gap + group, right.center.dx - left.center.dx + 1);
    await letGo(tester);
  });

  testWidgets('in one column the gaps above and below reorder', (tester) async {
    useDevice(tester, phone, textScale: 3);
    await seedLevel('Anna, Dune, Emma');
    await pumpGolpoApp(tester);
    final anna = tester.getRect(tileFinder('Anna'));
    await liftTile(tester, 'Anna');
    await moveFinger(tester, anna.topCenter + const Offset(0, 60));
    expect(find.byKey(shelfGapHintKey), findsNothing);
    await letGo(tester);
    expect(await _root(), ['Anna', 'Dune', 'Emma']);
    expect(selectionModeShows, isFalse, reason: 'the finger moved');
  });

  testWidgets('beside its own place there is no line', (tester) async {
    await seedLevel('Anna, Dune, Emma');
    await pumpGolpoApp(tester);
    await liftTile(tester, 'Dune');
    for (final at in [gapBefore(tester, 'Dune'), gapAfter(tester, 'Dune')]) {
      await moveFinger(tester, at);
      expect(find.byKey(shelfGapHintKey), findsNothing);
    }
    await letGo(tester);
    expect(await _root(), ['Anna', 'Dune', 'Emma']);
  });

  testWidgets('behind the last tile is the end of the shelf', (tester) async {
    useDevice(tester, tablet, landscape: true);
    await seedLevel('Anna, Dune, Emma');
    await pumpGolpoApp(tester);
    final last = tester.getRect(tileFinder('Emma'));
    await liftTile(tester, 'Anna');
    await moveFinger(tester, last.topRight + const Offset(150, 60));
    expect(find.byKey(shelfGapHintKey), findsOneWidget);
    await letGo(tester);
    expect(await _root(), ['Dune', 'Emma', 'Anna']);
  });

  testWidgets('the tile lifts, its place fades, and the menu stays its own', (
    tester,
  ) async {
    await seedLevel('Anna, Dune');
    await pumpGolpoApp(tester);
    double opacity() => tester
        .widget<Opacity>(
          find
              .ancestor(of: tileFinder('Dune'), matching: find.byType(Opacity))
              .first,
        )
        .opacity;
    expect(opacity(), 1);
    await liftTile(tester, 'Dune');
    expect(find.byKey(shelfLiftedKey), findsOneWidget);
    expect(opacity(), lessThan(0.5));
    await moveFinger(tester, middleOf(tester, 'Anna'));
    // Back over its own place: nothing happens, also no selection.
    await moveFinger(tester, middleOf(tester, 'Dune'));
    expect(find.byKey(shelfGroupHintKey), findsNothing);
    await letGo(tester);
    expect(find.byKey(shelfLiftedKey), findsNothing);
    expect(opacity(), 1);
    expect(selectionModeShows, isFalse);
    expect(await _root(), ['Anna', 'Dune']);
  });

  testWidgets('a swipe over a tile scrolls and lifts nothing', (tester) async {
    await testLibrary.addBooks(30);
    await pumpGolpoApp(tester);
    await tester.drag(tileFinder('Book 1'), const Offset(0, -200));
    await tester.pump(kLongPressTimeout);
    expect(find.byKey(shelfLiftedKey), findsNothing);
    expect(
      tester.state<ScrollableState>(libraryScrollable).position.pixels,
      greaterThan(100),
    );
    await tester.pumpAndSettle();
  });

  testWidgets(
    'the shelf scrolls at its edge, far beyond the tile, and the tile '
    'under the resting finger is grouped with',
    (tester) async {
      useDevice(tester, phone);
      await testLibrary.addBooks(40);
      await pumpGolpoApp(tester);
      final shelf = tester.getRect(libraryScrollable);
      await liftTile(tester, 'Book 1');
      final finger = Offset(shelf.left + 80, shelf.bottom - 30);
      await moveFinger(tester, finger);
      final scroll = tester.state<ScrollableState>(libraryScrollable).position;
      while (scroll.pixels < 2000) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(tileFinder('Book 1').hitTestable(), findsNothing);
      // Out of the edge: it stops, and the words follow the finger.
      await moveFinger(tester, Offset(shelf.left + 80, shelf.center.dy));
      final stopped = scroll.pixels;
      await tester.pump(const Duration(milliseconds: 200));
      expect(scroll.pixels, stopped);
      if (find.byKey(shelfGroupHintKey).evaluate().isEmpty) {
        // Between two lines; a little further is a tile.
        await moveFinger(tester, Offset(shelf.left + 80, shelf.center.dy + 40));
      }
      expect(_words(tester, shelfGroupHintKey), groupHintText);
      await letGo(tester);
      final group = (await testLibrary.repository.listChildren(null))
          .whereType<LibraryFolder>()
          .single;
      final inside = await testLibrary.repository.listChildren(group.id);
      expect(inside, hasLength(2));
      expect(inside.last.title, 'Book 1');
    },
  );

  testWidgets('letting go over the bar above the shelf changes nothing', (
    tester,
  ) async {
    await seedLevel('Anna, Dune');
    await pumpGolpoApp(tester);
    await liftTile(tester, 'Dune');
    await moveFinger(tester, middleOf(tester, 'Anna'));
    await moveFinger(tester, const Offset(200, 10));
    expect(find.byKey(shelfGroupHintKey), findsNothing);
    await letGo(tester);
    expect(await _root(), ['Anna', 'Dune']);
  });

  testWidgets('inside a folder two books are grouped in that folder', (
    tester,
  ) async {
    await seedLevel('Sci-fi/');
    await seedLevel('Anna, Dune', parentId: testLibrary.folders['Sci-fi']!.id);
    await pumpGolpoApp(tester);
    await tester.tap(folderRowFinder('Sci-fi'));
    await tester.pumpAndSettle();
    await dragOntoMiddle(tester, 'Anna', 'Dune');
    expect(await titlesInFolder('Sci-fi'), [newFolderText]);
    expect(await titlesInFolder(newFolderText), ['Dune', 'Anna']);
  });

  group('the highlighted tile', () {
    testWidgets('goes into no gap', (tester) async {
      useDevice(tester, tablet, landscape: true);
      await seedShelf('Anna, Dune, Emma', 'Dune');
      await pumpGolpoApp(tester);
      await liftTile(tester, 'Dune');
      await moveFinger(tester, gapAfter(tester, 'Emma'));
      expect(find.byKey(shelfGapHintKey), findsNothing);
      await letGo(tester);
      expect(await _root(), ['Anna', 'Dune', 'Emma']);
    });

    testWidgets('has the first place behind it and none before it', (
      tester,
    ) async {
      useDevice(tester, tablet, landscape: true);
      await seedShelf('Anna, Dune, Emma', 'Dune');
      await pumpGolpoApp(tester);
      await liftTile(tester, 'Emma');
      await moveFinger(tester, middleOf(tester, 'Dune'));
      expect(_words(tester, shelfGroupHintKey), groupHintText);
      final left = tester.getRect(tileFinder('Dune')).topLeft;
      await moveFinger(tester, left + const Offset(4, 60));
      expect(find.byKey(shelfGapHintKey), findsNothing);
      await moveFinger(tester, gapAfter(tester, 'Dune') - const Offset(8, 0));
      expect(find.byKey(shelfGapHintKey), findsOneWidget);
      await letGo(tester);
      expect(shownTitles(tester), ['Dune', 'Emma', 'Anna']);
    });

    testWidgets('is in the folder already', (tester) async {
      await seedLevel('Sci-fi/, Anna');
      await seedShelf(
        'Dune, Emma',
        'Dune',
        parentId: testLibrary.folders['Sci-fi']!.id,
      );
      await pumpGolpoApp(tester);
      await liftTile(tester, 'Dune');
      await moveFinger(tester, middleOf(tester, 'Sci-fi'));
      expect(_words(tester, shelfRefusedHintKey), 'Already in Sci-fi');
      expect(find.byKey(shelfGroupHintKey), findsNothing);
      await letGo(tester);
      expect(find.byKey(organizeMovedKey), findsNothing);
      expect(await titlesInFolder('Sci-fi'), ['Dune', 'Emma']);
    });

    testWidgets('dragged from another folder onto a book, and undone', (
      tester,
    ) async {
      await seedLevel('Sci-fi/, Anna');
      await seedShelf(
        'Dune, Emma',
        'Dune',
        parentId: testLibrary.folders['Sci-fi']!.id,
      );
      await pumpGolpoApp(tester);
      await dragOntoMiddle(tester, 'Dune', 'Anna');
      expect(shownTitles(tester), ['Dune', 'Sci-fi', newFolderText]);
      expect(await titlesInFolder(newFolderText), ['Anna', 'Dune']);
      await tester.tap(find.text(undoText));
      await tester.pumpAndSettle();
      expect(await _root(), ['Sci-fi', 'Anna']);
      expect(await titlesInFolder('Sci-fi'), ['Dune', 'Emma']);
      expect(find.byKey(organizeUndoneKey), findsOneWidget);
    });
  });

  testWidgets('no dragging in selection mode and in search results', (
    tester,
  ) async {
    await seedLevel('Star A, Star B');
    await pumpGolpoApp(tester);
    await tester.longPress(bookRowFinder('Star A'));
    await tester.pumpAndSettle();
    expect(selectionModeShows, isTrue);
    await liftTile(tester, 'Star B');
    expect(find.byKey(shelfLiftedKey), findsNothing);
    await letGo(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(librarySearchButtonKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(librarySearchFieldKey), 'star');
    await tester.pumpAndSettle();
    await liftTile(tester, 'Star B');
    expect(find.byKey(shelfLiftedKey), findsNothing);
    await letGo(tester);
  });

  testWidgets('the message goes after its time, Undo and all', (tester) async {
    await seedLevel('Anna, Dune');
    await pumpGolpoApp(tester);
    listenToAnnouncements(tester);
    await dragOntoMiddle(tester, 'Dune', 'Anna');
    expect(announcements, [groupedText('Dune', 'Anna')]);
    expect(find.text(undoText), findsOneWidget);
    await tester.pump(organizeUndoDuration);
    await tester.pumpAndSettle();
    expect(find.text(undoText), findsNothing);
  });

  testWidgets('the message covers neither the mini player nor the tabs', (
    tester,
  ) async {
    useDevice(tester, phone);
    await seedShelf('Anna, Dune, Emma', 'Emma');
    await pumpGolpoApp(tester);
    await dragOntoMiddle(tester, 'Dune', 'Anna');
    final message = tester.getRect(
      find
          .descendant(
            of: find.byKey(organizeMovedKey),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(
      message.bottom,
      lessThan(tester.getRect(find.byKey(miniPlayerKey)).top),
    );
    expect(message.left, greaterThanOrEqualTo(8));
  });

  testWidgets('an undo that no longer fits says so', (tester) async {
    await seedLevel('Anna, Dune, Emma');
    await pumpGolpoApp(tester);
    await dragOntoMiddle(tester, 'Dune', 'Anna');
    await testLibrary.repository.move(testLibrary.bookIds['Dune']!);
    await tester.pumpAndSettle();
    await tester.tap(find.text(undoText));
    await tester.pumpAndSettle();
    expect(find.text(undoOutdatedText), findsOneWidget);
    expect(await _root(), [newFolderText, 'Emma', 'Dune']);
  });

  testWidgets('a folder tile follows its content and the sort order', (
    tester,
  ) async {
    await seedLevel('Sci-fi/');
    final id = testLibrary.folders['Sci-fi']!.id;
    await pumpGolpoApp(tester);
    List<String?> shown() => [
      for (final child
          in tester.widget<FolderPicture>(find.byType(FolderPicture)).children!)
        child.title,
    ];
    expect(shown(), isEmpty);
    await seedLevel('Walden, Emma, Dune, Classics/, Anna', parentId: id);
    await tester.pumpAndSettle();
    expect(shown(), ['Walden', 'Emma', 'Dune', null]);
    await appContainer(tester)
        .read(librarySortProvider.notifier)
        .choose(LibrarySort.title);
    await tester.pumpAndSettle();
    expect(shown(), [null, 'Anna', 'Dune', 'Emma']);
  });
}
