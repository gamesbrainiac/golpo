// Goldens are regenerated from the `app/` directory with:
//   fvm flutter test --update-goldens --tags golden \
//     test/features/library/landscape_test.dart
// The Library tab, folder navigation, selection mode and the library's
// dialogs and sheets at every window shape (task 3.19 of add-library):
// tablet landscape and portrait, two short landscape phones and a narrow
// phone, at 100 and 200 percent text.
@Tags(['library-organization'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/import/import_duplicate_dialog.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo/features/library/library_folder_screen.dart';
import 'package:golpo/features/library/library_list.dart';
import 'package:golpo/features/library/organize/move_sheet.dart';
import 'package:golpo/features/library/selection/bulk_actions.dart';
import 'package:golpo/features/library/selection/selection_bar.dart';
import 'package:golpo/shell/shell_layout.dart';
import 'package:golpo/widgets/adaptive_columns.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/landscape_harness.dart';
import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/selection_checks.dart';
import '../../support/shell_harness.dart';
import '../../theme/font_loader.dart';

const _scales = [1.0, 2.0];

String _pct(double scale) => '${(scale * 100).round()} percent text';

Future<void> _pump(WidgetTester tester) => pumpGolpoApp(
  tester,
  overrides: [bookLauncherProvider.overrideWithValue(testLauncher)],
);

Future<void> _seedLibrary() async {
  await testLibrary.addFolder('Sci-fi');
  await testLibrary.addFolder('Classics');
  for (final title in [
    'Dune',
    'Emma',
    'Frankenstein',
    'Persuasion',
    'Ulysses',
    'Walden',
    'Middlemarch',
    'Dracula',
  ]) {
    await testLibrary.addBook(title, author: 'An Author', percent: 10);
  }
}

/// Seeds the folder "Sci-fi" with [count] books and opens it.
Future<void> _openSciFi(WidgetTester tester, {int count = 40}) async {
  final folder = await testLibrary.addFolder('Sci-fi');
  await testLibrary.addBook('Dune', parentId: folder.id);
  await testLibrary.addBook('Emma', parentId: folder.id);
  await testLibrary.addBooks(count, parentId: folder.id);
  await _pump(tester);
  await tester.tap(folderRowFinder('Sci-fi'));
  await tester.pumpAndSettle();
}

int _columns(WidgetTester tester) => {
  for (final e in anyLibraryRow.evaluate())
    tester.getTopLeft(find.byWidget(e.widget)).dx.round(),
}.length;

double _scrollOffset(WidgetTester tester, Key listKey) =>
    visibleListScrollOffset(tester);

/// The row of [title] shown, built and tappable: a short window scrolls the
/// whole screen, and the list builds only the rows in view.
Future<void> _reveal(WidgetTester tester, String title) async {
  final row = bookRowFinder(title);
  if (row.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      row,
      100,
      scrollable: find
          .descendant(
            of: find.byWidgetPredicate(
              (w) => w.key == libraryListKey || w.key == libraryFolderListKey,
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );
  }
  await tester.ensureVisible(row);
  await tester.pump();
}

Future<void> _tapBar(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pump();
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

/// The middle of the part of the tile of [title] that is inside the list: a
/// tile can be higher than a short window.
Offset _visibleCenter(WidgetTester tester, String title) {
  final tile = tester.getRect(bookRowFinder(title));
  final list = tester.getRect(
    find
        .byWidgetPredicate(
          (w) => w.key == libraryListKey || w.key == libraryFolderListKey,
        )
        .first,
  );
  final shown = tile.intersect(list);
  return shown.center;
}

Future<void> _tapRow(WidgetTester tester, String title) async {
  await _reveal(tester, title);
  await tester.tapAt(_visibleCenter(tester, title));
  await tester.pumpAndSettle();
}

Future<void> _longPress(WidgetTester tester, String title) async {
  await _reveal(tester, title);
  await tester.longPressAt(_visibleCenter(tester, title));
  await tester.pumpAndSettle();
}

bool _railShows(WidgetTester tester) => railShows;

void main() {
  setUpAll(loadGolpoFonts);

  group('the Library tab', () {
    for (final (name, size) in landscapeSizes) {
      for (final scale in _scales) {
        testWidgets('uses the width at $name, ${_pct(scale)}', (tester) async {
          setWindow(tester, size, scale: scale);
          await _seedLibrary();
          await _pump(tester);
          expect(tester.takeException(), isNull);

          expect(
            _railShows(tester),
            ShellLayout.useRail(size),
            reason: 'rail or bar at $name',
          );
          final list = tester.getSize(find.byKey(libraryListKey));
          final columns = _columns(tester);
          final growth = ShellLayout.textGrowthOf(TextScaler.linear(scale));
          expect(
            columns,
            lessThanOrEqualTo(
              shelfColumnsFor(
                list.width - 2 * GolpoSpacing.screenPadding,
                textGrowth: growth,
              ),
            ),
            reason: 'columns of a ${list.width} point list at $name',
          );
          // Tiles are about 150 to 230 points wide at the default size, so a
          // tablet keeps its five and four columns; larger text asks for
          // wider tiles (LIB-321).
          if (scale == 1) {
            if (size.width == 1280) expect(columns, 5);
            if (size.width == 800 && size.height == 1280) expect(columns, 3);
            if (size.width == 360) expect(columns, 2);
          } else {
            expect(columns, lessThanOrEqualTo(size.width == 1280 ? 5 : 3));
          }
          expectRowsLaidOutCleanly(tester);

          // Rows stay readable and tappable: a book row is a 44 point target.
          await _reveal(tester, 'Dune');
          final row = tester.getRect(bookRowFinder('Dune'));
          expect(row.height, greaterThanOrEqualTo(44));
          await tester.tap(find.byKey(importAddButtonKey), warnIfMissed: true);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('folder navigation', () {
    for (final (name, size) in landscapeSizes) {
      for (final scale in _scales) {
        testWidgets('opens and goes back at $name, ${_pct(scale)}', (
          tester,
        ) async {
          setWindow(tester, size, scale: scale);
          final outer = await testLibrary.addFolder('Sci-fi');
          final inner = await testLibrary.addFolder(
            'Classics',
            parentId: outer.id,
          );
          await testLibrary.addBook('Frankenstein', parentId: inner.id);
          await _pump(tester);

          await tester.tap(folderRowFinder('Sci-fi'));
          await tester.pumpAndSettle();
          await tester.tap(folderRowFinder('Classics'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          // The breadcrumb is the whole path and is on screen.
          final title = find.text('Sci-fi / Classics');
          expect(title, findsOneWidget);
          final window = Offset.zero & size;
          expect(window.contains(tester.getCenter(title)), isTrue);
          final back = tester.getRect(find.byKey(libraryBackKey));
          expect(back.width, greaterThanOrEqualTo(44));
          expect(back.height, greaterThanOrEqualTo(44));
          expect(bookRowFinder('Frankenstein'), findsOneWidget);

          await tester.tap(find.byKey(libraryBackKey));
          await tester.pumpAndSettle();
          expect(find.text('Sci-fi'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('selection mode', () {
    for (final (name, size) in landscapeSizes) {
      for (final scale in _scales) {
        testWidgets('its bar is reachable at $name, ${_pct(scale)}', (
          tester,
        ) async {
          setWindow(tester, size, scale: scale);
          await _seedLibrary();
          await _pump(tester);
          await _longPress(tester, 'Dune');
          await _tapRow(tester, 'Emma');
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('2 selected'), findsOneWidget);

          final reason = 'selection bar at $name $scale';
          for (final key in [
            selectionMoveKey,
            selectionBindKey,
            selectionMarkFinishedKey,
            selectionDeleteKey,
            selectionSelectAllKey,
            selectionDoneKey,
          ]) {
            await expectReachable(tester, key, reason: reason);
          }
          // The bar never takes more than 40 percent of the window, so the
          // list keeps room.
          expect(
            tester
                .getSize(
                  find.ancestor(
                    of: find.byKey(selectionBarKey),
                    matching: find.byType(SingleChildScrollView),
                  ),
                )
                .height,
            lessThanOrEqualTo(size.height * 0.4 + 0.5),
          );
          expect(
            tester.getSize(find.byKey(libraryListKey)).height,
            greaterThan(size.height * 0.2),
          );
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('the selection and the scroll offset survive every rotation', (
      tester,
    ) async {
      setWindow(tester, const Size(360, 640));
      await _openSciFi(tester);
      await _longPress(tester, 'Dune');
      await _tapRow(tester, 'Emma');
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
      // Scroll a little: Dune and Emma stay in the built window.
      await tester.drag(
        find.byKey(libraryFolderListKey),
        const Offset(0, -150),
        kind: PointerDeviceKind.touch,
      );
      await tester.pumpAndSettle();
      final offset = _scrollOffset(tester, libraryFolderListKey);
      expect(offset, greaterThan(0));

      for (final size in const [
        Size(640, 320),
        Size(800, 360),
        Size(1280, 800),
        Size(800, 1280),
        Size(360, 640),
      ]) {
        setWindow(tester, size);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$size');
        expect(find.text('2 selected'), findsOneWidget, reason: '$size');
        expect(selectionModeShows, isTrue, reason: '$size');
        expect(
          _scrollOffset(tester, libraryFolderListKey),
          closeTo(offset, 0.5),
          reason: 'scroll offset at $size',
        );
        expect(_railShows(tester), ShellLayout.useRail(size), reason: '$size');
      }
      // The selection is the same two books: leaving selection mode and
      // looking at the rows proves it.
      await tester.drag(
        find.byKey(libraryFolderListKey),
        const Offset(0, 1500),
        kind: PointerDeviceKind.touch,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(rowCheckbox('Dune')).value, isTrue);
      expect(tester.widget<Checkbox>(rowCheckbox('Emma')).value, isTrue);
    });

    testWidgets('the screen reader order is the count, then the actions', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      setWindow(tester, const Size(1280, 800));
      await _seedLibrary();
      await _pump(tester);
      await _longPress(tester, 'Dune');
      final count = tester.getRect(find.byKey(selectionCountKey));
      final move = tester.getRect(find.byKey(selectionMoveKey));
      final done = tester.getRect(find.byKey(selectionDoneKey));
      // Visual and reading order agree: the count first (top, then left).
      bool before(Rect a, Rect b) =>
          a.top < b.top - 1 || (a.top <= b.top + 1 && a.left < b.left);
      expect(before(count, move), isTrue);
      expect(before(move, done), isTrue);
      expect(tester.takeException(), isNull);
      handle.dispose();
    });
  });

  group('the library sheets and dialogs scroll in short windows', () {
    for (final (name, size) in [
      ...shortLandscapeSizes,
      ('tablet landscape 1280x800', const Size(1280, 800)),
    ]) {
      for (final scale in _scales) {
        final reason = '$name ${_pct(scale)}';

        testWidgets('duplicate dialog at $reason', (tester) async {
          setWindow(tester, size, scale: scale);
          await openDuplicateDialog(tester);
          expect(tester.takeException(), isNull);
          expect(
            find.ancestor(
              of: find.byKey(duplicateDialogKey),
              matching: find.byType(Dialog),
            ),
            findsOneWidget,
          );
          for (final key in duplicateControls) {
            await expectReachable(tester, key, reason: reason);
          }
          expect(tester.takeException(), isNull);
        });

        testWidgets('add choice sheet at $reason', (tester) async {
          setWindow(tester, size, scale: scale);
          await pumpAddChoice(tester);
          expect(tester.takeException(), isNull);
          for (final key in [importChooseFilesKey, importChooseFolderKey]) {
            await expectReachable(tester, key, reason: reason);
          }
          // On a wide window the sheet is a centred panel, not a bar.
          final tile = tester.getSize(find.byKey(importChooseFilesKey));
          expect(tile.width, lessThanOrEqualTo(640.5), reason: reason);
        });

        testWidgets('move sheet at $reason', (tester) async {
          setWindow(tester, size, scale: scale);
          await _seedLibrary();
          await _pump(tester);
          await _longPress(tester, 'Dune');
          await _tapBar(tester, selectionMoveKey);
          expect(find.byKey(moveSheetKey), findsOneWidget);
          await expectReachable(tester, moveRootTargetKey, reason: reason);
          await expectReachable(tester, moveCancelKey, reason: reason);
          expect(tester.takeException(), isNull);
        });

        testWidgets('bind dialog with the keyboard at $reason', (tester) async {
          setWindow(tester, size, scale: scale);
          await _seedLibrary();
          await _pump(tester);
          await _longPress(tester, 'Dune');
          await _tapRow(tester, 'Emma');
          await tester.pumpAndSettle();
          await _tapBar(tester, selectionBindKey);
          expect(find.byKey(bindDialogKey), findsOneWidget);
          showKeyboard(tester);
          await tester.pumpAndSettle();
          final keyboard = size.height * 0.5;
          for (final key in [
            bindTitleFieldKey,
            bindCancelKey,
            bindConfirmKey,
          ]) {
            await expectReachable(
              tester,
              key,
              reason: reason,
              keyboard: keyboard,
            );
          }
          expect(tester.takeException(), isNull);
        });

        testWidgets('delete confirmation at $reason', (tester) async {
          setWindow(tester, size, scale: scale);
          await _seedLibrary();
          await _pump(tester);
          await _longPress(tester, 'Dune');
          await _tapBar(tester, selectionDeleteKey);
          expect(find.byKey(bulkDeleteConfirmationKey), findsOneWidget);
          await expectReachable(tester, bulkDeleteCancelKey, reason: reason);
          await expectReachable(tester, bulkDeleteConfirmKey, reason: reason);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('goldens', () {
    for (final (theme, brightness) in [('light', 'light'), ('dark', 'dark')]) {
      testWidgets('library on a tablet in landscape, $theme', (tester) async {
        setWindow(tester, const Size(1280, 800));
        tester.platformDispatcher.platformBrightnessTestValue =
            brightness == 'dark' ? Brightness.dark : Brightness.light;
        await _seedLibrary();
        await _pump(tester);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/library_tablet_landscape_$theme.png'),
        );
      }, tags: ['golden']);

      testWidgets('selection mode on a tablet in landscape, $theme', (
        tester,
      ) async {
        setWindow(tester, const Size(1280, 800));
        tester.platformDispatcher.platformBrightnessTestValue =
            brightness == 'dark' ? Brightness.dark : Brightness.light;
        await _seedLibrary();
        await _pump(tester);
        await _longPress(tester, 'Dune');
        await _tapRow(tester, 'Emma');
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(
            'goldens/library_selection_tablet_landscape_$theme.png',
          ),
        );
      }, tags: ['golden']);

      testWidgets('library on a tablet in portrait, $theme', (tester) async {
        setWindow(tester, const Size(800, 1280));
        tester.platformDispatcher.platformBrightnessTestValue =
            brightness == 'dark' ? Brightness.dark : Brightness.light;
        await _seedLibrary();
        await _pump(tester);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/library_tablet_portrait_$theme.png'),
        );
      }, tags: ['golden']);
    }

    testWidgets('duplicate dialog on a tablet in landscape at 200% text', (
      tester,
    ) async {
      setWindow(tester, const Size(1280, 800), scale: 2);
      await openDuplicateDialog(tester);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/duplicate_dialog_tablet_landscape_200.png'),
      );
    }, tags: ['golden']);
  });
}
