// The highlighted book of the library: which one it is, where its tile stands,
// what it shows and says, and what is rebuilt while it plays.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/delete_book.dart';
import 'package:golpo/features/library/library_list.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/open_book.dart';
import 'package:golpo/features/library/organize/organize_actions.dart';
import 'package:golpo/features/library/progress_actions.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/library/widgets/book_highlight.dart';
import 'package:golpo/features/library/widgets/library_tile.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;
import 'package:golpo_core/library/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/drag_harness.dart';
import '../../support/highlighted_harness.dart';
import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/selection_checks.dart';
import '../../support/shell_harness.dart';

/// Opens the library with the fake launcher: a tap is recorded, not played.
Future<void> _pump(WidgetTester tester) => pumpGolpoApp(
  tester,
  overrides: [bookLauncherProvider.overrideWithValue(testLauncher)],
);

Future<LibraryBook> _played(
  String title, {
  int? percent,
  bool finished = false,
}) async {
  final book = await testLibrary.addBook(
    title,
    author: 'Author of $title',
    percent: percent,
    finished: finished,
  );
  await testLibrary.markPlayed(title);
  return book;
}

/// Opens [title] in the real player and closes the full-screen player.
Future<void> _play(WidgetTester tester, String title) async {
  // Near its top: in a short window the rest is under the mini player.
  await tester.tapAt(
    tester.getTopLeft(bookRowFinder(title)) + const Offset(24, 24),
  );
  await settlePlayer(tester);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(playerCloseKey));
  await tester.pumpAndSettle();
}

Future<void> _pause(WidgetTester tester) async {
  await tester.tap(find.byKey(miniPlayerPlayPauseKey));
  await settlePlayer(tester);
  await tester.pumpAndSettle();
}

/// What the background of the highlighted tile covers.
Rect _highlightRect(WidgetTester tester) {
  final box = inHighlightedTile(find.byKey(libraryTileHighlightKey));
  final decoration = tester.widget<DecoratedBox>(box).decoration;
  final around = (decoration as BoxDecoration).boxShadow!.single;
  return tester.getRect(box).inflate(around.spreadRadius);
}

Future<List<String>> _stored() async => [
  for (final i in await testLibrary.repository.listChildren(null)) i.title,
];

final _symbol = find.byKey(nowPlayingSymbolKey);

void main() {
  group('which book', () {
    testWidgets('the last played one, with its progress', (tester) async {
      await _played('Emma', percent: 10);
      await _played('Dune', percent: 42);
      await _pump(tester);

      expect(highlightedTitles(), ['Dune']);
      expect(inHighlightedTile(find.text('Author of Dune · local')), findsOne);
      expect(inHighlightedTile(find.text('42%')), findsOneWidget);
      expect(_symbol, findsNothing);
    });

    testWidgets('none when nothing was played', (tester) async {
      await testLibrary.addBook('Dune', percent: 42);
      await _pump(tester);
      expect(bookRowFinder('Dune'), findsOneWidget);
      expect(highlightedTile, findsNothing);
    });

    testWidgets('none in an empty library', (tester) async {
      await _pump(tester);
      expect(highlightedTile, findsNothing);
    });

    testWidgets('none when the only played book is finished', (tester) async {
      await _played('Dune', percent: 100, finished: true);
      await _pump(tester);
      expect(bookRowFinder('Dune'), findsOneWidget);
      expect(highlightedTile, findsNothing);
    });

    testWidgets('the next played one when the last is finished', (
      tester,
    ) async {
      await _played('Emma', percent: 10);
      await _played('Dune', percent: 42);
      await testLibrary.progress.markFinished(testLibrary.bookIds['Dune']!);
      await _pump(tester);
      expect(highlightedTitles(), ['Emma']);
    });

    testWidgets('the one in the player, playing or paused', (tester) async {
      await _played('Dune', percent: 42);
      await testLibrary.addBook('Emma', percent: 10);
      await pumpGolpoApp(tester);
      expect(highlightedTitles(), ['Dune']);

      await _play(tester, 'Emma');
      expect(highlightedTitles(), ['Emma']);
      expect(shownTitles(tester), ['Emma', 'Dune']);
      expect(inHighlightedTile(_symbol), findsOneWidget);

      await _pause(tester);
      expect(highlightedTitles(), ['Emma']);
      expect(_symbol, findsNothing);
    });

    testWidgets('the next one when the book in the player is marked finished', (
      tester,
    ) async {
      await _played('Emma', percent: 10);
      await _played('Dune', percent: 42);
      await pumpGolpoApp(tester);
      await _play(tester, 'Dune');
      expect(highlightedTitles(), ['Dune']);

      Future<void> finish(String title) async {
        await appContainer(tester).read(changeProgressProvider)(
          testLibrary.bookIds[title]!,
          ProgressChange.markFinished,
        );
        await tester.pumpAndSettle();
      }

      await finish('Dune');
      expect(highlightedTitles(), ['Emma']);
      await finish('Emma');
      expect(highlightedTile, findsNothing);
    });

    testWidgets('the next one when the book in the player played to its end', (
      tester,
    ) async {
      await _played('Emma', percent: 10);
      await _played('Dune', percent: 42);
      await pumpGolpoApp(tester);
      await _play(tester, 'Dune');
      testPlayer.clock.advance(const Duration(minutes: 40));
      await settlePlayer(tester);
      await tester.pumpAndSettle();
      expect(appEngine(tester).state.status, PlaybackStatus.completed);
      expect(highlightedTitles(), ['Emma']);
    });

    testWidgets('follows the stored progress of the book', (tester) async {
      await _played('Dune', percent: 42);
      await _pump(tester);
      expect(inHighlightedTile(find.text('42%')), findsOneWidget);

      await testLibrary.progress.setPosition(
        testLibrary.bookIds['Dune']!,
        3600000 * 60 ~/ 100,
      );
      await testLibrary.progress.flush();
      await tester.pumpAndSettle();
      expect(inHighlightedTile(find.text('60%')), findsOneWidget);
    });

    testWidgets('the next one when the last is deleted while the screen is '
        'open, then none', (tester) async {
      final emma = await _played('Emma', percent: 10);
      final dune = await _played('Dune', percent: 42);
      await testLibrary.addBook('Ulysses');
      await _pump(tester);
      expect(highlightedTitles(), ['Dune']);

      await appContainer(tester).read(deleteBookProvider)(dune.id);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(highlightedTitles(), ['Emma']);
      expect(bookRowFinder('Dune'), findsNothing);

      await appContainer(tester).read(deleteBookProvider)(emma.id);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(highlightedTile, findsNothing);
      expect(shownTitles(tester), ['Ulysses']);
    });

    testWidgets('a book deleted before the library opens is never shown', (
      tester,
    ) async {
      final dune = await _played('Dune', percent: 42);
      await testLibrary.repository.delete(dune.id);
      await _pump(tester);
      expect(highlightedTile, findsNothing);
    });
  });

  group('its place', () {
    testWidgets('a book in a folder comes first at the root, and is in its '
        'usual place in the folder', (tester) async {
      final folder = await testLibrary.addFolder('Sci-fi');
      await seedShelf('Anna, Dune, Emma', 'Dune', parentId: folder.id);
      await testLibrary.addBook('Ulysses');
      await _pump(tester);
      expect(shownTitles(tester), ['Dune', 'Sci-fi', 'Ulysses']);

      await tester.tap(folderRowFinder('Sci-fi'));
      await tester.pumpAndSettle();
      expect(shownTitles(tester), ['Anna', 'Dune', 'Emma']);
      expect(highlightedTitles(), ['Dune']);
    });

    testWidgets('a book in a folder cannot be selected from the root', (
      tester,
    ) async {
      final folder = await testLibrary.addFolder('Sci-fi');
      await seedShelf('Dune', 'Dune', parentId: folder.id);
      await testLibrary.addBook('Ulysses');
      await _pump(tester);
      await tester.tap(tileControl('Dune', rowActionsKey));
      await tester.pumpAndSettle();
      expect(find.byKey(rowMoveToKey), findsOneWidget);
      expect(find.byKey(rowSelectKey), findsNothing);
      await tester.tapAt(const Offset(1, 1));
      await tester.pumpAndSettle();
      // Selecting others leaves the root's own items.
      await longPressRow(tester, 'Ulysses');
      expect(shownTitles(tester), ['Sci-fi', 'Ulysses']);
    });

    testWidgets('follows a book that moves into a folder', (tester) async {
      final folder = await testLibrary.addFolder('Sci-fi');
      await seedShelf('Anna, Dune', 'Dune');
      await pumpGolpoApp(tester);
      await _play(tester, 'Dune');
      await testLibrary.repository.move(
        testLibrary.bookIds['Dune']!,
        newParentId: folder.id,
      );
      await tester.pumpAndSettle();
      expect(shownTitles(tester), ['Dune', 'Sci-fi', 'Anna']);
      expect(highlightedTitles(), ['Dune']);
    });

    testWidgets('stays in its usual place in filter results', (tester) async {
      await seedShelf('Anna, Dune, Emma', 'Dune');
      await _pump(tester);
      expect(shownTitles(tester), ['Dune', 'Anna', 'Emma']);
      await appContainer(tester)
          .read(libraryFilterProvider.notifier)
          .choose(LibraryStatusFilter.inProgress);
      await tester.pumpAndSettle();
      expect(shownTitles(tester), ['Anna', 'Dune', 'Emma']);
      expect(highlightedTitles(), ['Dune']);
    });

    testWidgets('every sort keeps the others in its order', (tester) async {
      await seedShelf('Emma, Ulysses, Dune, Anna', 'Ulysses');
      await _pump(tester);
      expect(shownTitles(tester), ['Ulysses', 'Emma', 'Dune', 'Anna']);
      await appContainer(tester)
          .read(librarySortProvider.notifier)
          .choose(LibrarySort.title);
      await tester.pumpAndSettle();
      expect(shownTitles(tester), ['Ulysses', 'Anna', 'Dune', 'Emma']);
    });

    testWidgets('its cover has the size and top of its neighbour, and its '
        'background touches neither the edge nor the next tile', (
      tester,
    ) async {
      await seedShelf('Anna, Dune, Emma', 'Dune');
      await _pump(tester);
      Rect cover(String title) => tester.getRect(
        find.descendant(
          of: bookRowFinder(title),
          matching: find.byType(BookCover),
        ),
      );
      final own = cover('Dune');
      final next = cover('Anna');
      expect(own.size, next.size);
      expect(own.top, next.top);
      final background = _highlightRect(tester);
      expect(background, tester.getRect(highlightedTile).inflate(10));
      expect(background.left, greaterThan(0));
      expect(background.right, lessThan(next.left));
      expect(
        background.bottom,
        lessThan(tester.getTopLeft(bookRowFinder('Emma')).dy),
      );
    });
  });

  group('reorder with the highlighted book in the middle', () {
    // The shelf shows Dune first, then A, B, C, D.
    Future<void> open(WidgetTester tester) async {
      useDevice(tester, tablet, landscape: true);
      await seedShelf('A, B, Dune, C, D', 'Dune');
      await _pump(tester);
      expect(shownTitles(tester), ['Dune', 'A', 'B', 'C', 'D']);
    }

    for (final (from, side, to, shown, stored) in [
      ('A', 'after', 'C', ['B', 'C', 'A', 'D'], ['B', 'Dune', 'C', 'A', 'D']),
      ('D', 'before', 'A', ['D', 'A', 'B', 'C'], ['D', 'A', 'B', 'Dune', 'C']),
      ('C', 'before', 'B', ['A', 'C', 'B', 'D'], ['A', 'C', 'B', 'Dune', 'D']),
      ('B', 'after', 'C', ['A', 'C', 'B', 'D'], ['A', 'Dune', 'C', 'B', 'D']),
    ]) {
      testWidgets('dragging $from into the gap $side $to', (tester) async {
        await open(tester);
        final gap = side == 'after' ? gapAfter : gapBefore;
        await dragByHandle(tester, from, gap(tester, to));
        expect(shownTitles(tester), ['Dune', ...shown]);
        expect(await _stored(), stored);
      });
    }

    testWidgets('the first tile has no handle and no gap before it', (
      tester,
    ) async {
      await open(tester);
      expect(tileControl('Dune', rowDragHandleKey), findsNothing);
      expect(find.byKey(rowDragHandleKey), findsNWidgets(4));
      final left = tester.getRect(bookRowFinder('Dune')).topLeft;
      await dragByHandle(tester, 'C', left + const Offset(2, 60));
      expect(await _stored(), ['A', 'B', 'Dune', 'C', 'D']);
    });

    testWidgets('its menu offers no order actions and no hint about them', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(tileControl('Dune', rowActionsKey));
      await tester.pumpAndSettle();
      expect(find.byKey(rowMoveToKey), findsOneWidget);
      expect(find.byKey(rowMoveUpKey), findsNothing);
      expect(find.byKey(rowReorderHintKey), findsNothing);
    });

    testWidgets('one step up passes the tile before it on the shelf', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(tileControl('C', rowActionsKey));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(rowMoveUpKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(rowMoveUpKey));
      await tester.pumpAndSettle();
      expect(shownTitles(tester), ['Dune', 'A', 'C', 'B', 'D']);
    });

    test('every move gives the order that was shown', () {
      final stored = ['a', 'b', 'x', 'c', 'd'];
      final order = ShelfOrder(stored, first: 'x');
      for (var from = 0; from < 4; from++) {
        for (var to = 0; to < 4; to++) {
          final moved = order.moved(from, to);
          expect(moved.toSet(), stored.toSet());
          expect([
            for (final id in moved)
              if (id != 'x') id,
          ], movedWithin(order.movable, from, to));
        }
      }
      expect(order.placeOf(0), 2);
      expect(order.total, 5);
    });

    test('a first tile from a folder is not in the stored order', () {
      final order = ShelfOrder(['a', 'b'], first: 'x');
      expect(order.moved(1, 0), ['b', 'a']);
      expect(order.total, 3);
    });
  });

  group('while it plays', () {
    testWidgets('a new position rebuilds only the highlighted tile', (
      tester,
    ) async {
      await testLibrary.addFolder('Sci-fi');
      await seedShelf('Anna, Dune, Emma', 'Dune');
      await pumpGolpoApp(tester);
      await _play(tester, 'Dune');
      expect(inHighlightedTile(find.text('20%')), findsOneWidget);

      Widget row(String title) => tester.widget(bookRowFinder(title));
      final anna = row('Anna');
      final emma = row('Emma');
      final folder = tester.widget(folderRowFinder('Sci-fi'));
      final dune = row('Dune');
      final rebuilt = <Type>{};
      debugOnRebuildDirtyWidget = (element, _) =>
          rebuilt.add(element.widget.runtimeType);
      // Past several saves of the position too (every 5 seconds of audio).
      for (var i = 0; i < 120; i++) {
        testPlayer.clock.advance(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 20));
      }
      debugOnRebuildDirtyWidget = null;

      expect(row('Anna'), same(anna));
      expect(row('Emma'), same(emma));
      expect(tester.widget(folderRowFinder('Sci-fi')), same(folder));
      expect(row('Dune'), isNot(same(dune)));
      expect(rebuilt, isNot(contains(LibraryItemsList)));
      expect(inHighlightedTile(find.text('22%')), findsOneWidget);
    });
  });

  testWidgets('the sound symbol does not push the title down', (tester) async {
    await seedShelf('Anna, Dune', 'Dune');
    await pumpGolpoApp(tester);
    double title(String t) => tester
        .getTopLeft(
          find.descendant(of: bookRowFinder(t), matching: find.text(t)),
        )
        .dy;
    await _play(tester, 'Dune');
    expect(_symbol, findsOneWidget);
    expect(title('Dune'), title('Anna'));
  });

  group('resume', () {
    testWidgets('a tap asks the launcher once to resume that book and opens '
        'the player', (tester) async {
      await _played('Emma', percent: 10);
      final dune = await _played('Dune', percent: 42);
      await _pump(tester);
      await tester.tap(highlightedTile);
      await tester.pumpAndSettle();
      expect(testLauncher.calls, [(BookLauncherCallKind.resume, dune.id)]);
      expect(find.byType(FullScreenPlayer), findsOneWidget);
    });

    testWidgets('a double tap opens the player once', (tester) async {
      final dune = await _played('Dune', percent: 42);
      await _pump(tester);
      await tester.tap(highlightedTile);
      await tester.tap(highlightedTile, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(testLauncher.resumed.toSet(), {dune.id});
      expect(find.byType(FullScreenPlayer), findsOneWidget);
    });

    testWidgets('a book whose files are missing says so, shows the recovery '
        'and does not open', (tester) async {
      await _played('Dune', percent: 42);
      testPlayer.missingFiles.add('a.mp3');
      await _pump(tester);
      expect(inHighlightedTile(find.text('File missing')), findsOneWidget);
      expect(inHighlightedTile(find.text('42%')), findsNothing);

      await tester.tap(highlightedTile);
      await tester.pumpAndSettle();
      expect(find.byKey(missingFileDialogKey), findsOneWidget);
      expect(testLauncher.calls, isEmpty);
      expect(find.byType(FullScreenPlayer), findsNothing);
    });

    testWidgets('a launcher that finds the files missing shows the recovery '
        'and does not open the player', (tester) async {
      final dune = await _played('Dune', percent: 42);
      testLauncher.results[dune.id] = BookLaunchResult.missingFiles;
      await _pump(tester);
      await tester.tap(highlightedTile);
      await tester.pumpAndSettle();
      expect(testLauncher.resumed, [dune.id]);
      expect(find.byKey(missingFileDialogKey), findsOneWidget);
      expect(find.byType(FullScreenPlayer), findsNothing);
    });

    testWidgets('a book deleted meanwhile opens nothing', (tester) async {
      final dune = await _played('Dune', percent: 42);
      testLauncher.results[dune.id] = BookLaunchResult.notFound;
      await _pump(tester);
      await tester.tap(highlightedTile);
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenPlayer), findsNothing);
      expect(find.byKey(missingFileDialogKey), findsNothing);
    });

    testWidgets('with the real player it plays from the saved position', (
      tester,
    ) async {
      await _played('Dune', percent: 25);
      await pumpGolpoApp(tester);
      await tester.tap(highlightedTile);
      await settlePlayer(tester);
      await tester.pumpAndSettle();
      final state = appEngine(tester).state;
      expect(state.bookId, testLibrary.bookIds['Dune']);
      expect(state.status, PlaybackStatus.playing);
      expect(state.position, const Duration(minutes: 15));
      expect(find.byType(FullScreenPlayer), findsOneWidget);
    });
  });

  group('layout', () {
    for (final (name, size) in [
      ('narrow phone', const Size(360, 640)),
      ('phone', const Size(390, 844)),
      ('phone landscape', const Size(844, 390)),
      ('tablet landscape', const Size(1280, 800)),
      ('tablet portrait', const Size(800, 1280)),
    ]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('$name at text scale $scale, playing', (tester) async {
          useDevice(
            tester,
            phone,
            size: size,
            landscape: size.width > size.height,
            textScale: scale,
          );
          const title =
              'A very long audiobook title that wraps over several lines';
          await _played(title, percent: 42);
          await testLibrary.addBook('Emma');
          await pumpGolpoApp(tester);
          await _play(tester, title);

          expect(tester.takeException(), isNull, reason: 'layout overflow');
          expect(inHighlightedTile(_symbol), findsOneWidget);
          final background = _highlightRect(tester);
          expect(background.left, greaterThan(0));
          expect(background.right, lessThan(size.width));
        });
      }
    }

    for (final (mode, palette) in [
      (Brightness.dark, GolpoPalette.dark),
      (Brightness.light, GolpoPalette.light),
    ]) {
      testWidgets('wears the colours of the ${mode.name} theme', (
        tester,
      ) async {
        tester.platformDispatcher.platformBrightnessTestValue = mode;
        await _played('Dune', percent: 42);
        await _pump(tester);
        final box = tester.widget<DecoratedBox>(
          inHighlightedTile(find.byKey(libraryTileHighlightKey)),
        );
        expect((box.decoration as BoxDecoration).color, palette.playing);
        Color? colour(String text) => tester
            .widget<Text>(inHighlightedTile(find.text(text)))
            .style
            ?.color;
        expect(colour('Dune'), palette.onPlaying);
        expect(colour('Author of Dune · local'), palette.onPlayingSecondary);
        expect(colour('42%'), palette.onPlayingSecondary);
        final bar = tester.widget<ProgressBar>(
          inHighlightedTile(find.byType(ProgressBar)),
        );
        expect(bar.color, palette.onPlaying);
        expect(bar.track, palette.playingTrack);
      });
    }
  });

  group('semantics', () {
    testWidgets('"Continue listening", and "Playing" while it plays', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _played('Dune', percent: 42);
      await pumpGolpoApp(tester);
      expect(
        tester.getSemantics(highlightedTile).label,
        'Continue listening: Dune, Author of Dune, local, 42 percent played',
      );
      // The texts in the tile are not announced a second time.
      expect(find.bySemanticsLabel('42%'), findsNothing);
      final node = tester.getSemantics(highlightedTile).getSemanticsData();
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.hasAction(SemanticsAction.tap), isTrue);
      expect(find.byTooltip('Actions for Dune'), findsOneWidget);

      await _play(tester, 'Dune');
      expect(
        tester.getSemantics(highlightedTile).label,
        startsWith('Playing: Dune, '),
      );
      handle.dispose();
    });

    testWidgets('a missing file is announced', (tester) async {
      final handle = tester.ensureSemantics();
      await _played('Dune', percent: 42);
      testPlayer.missingFiles.add('a.mp3');
      await _pump(tester);
      expect(
        tester.getSemantics(highlightedTile).label,
        allOf(
          startsWith('Continue listening: Dune'),
          endsWith('file missing, cannot be played'),
        ),
      );
      handle.dispose();
    });
  });
}
