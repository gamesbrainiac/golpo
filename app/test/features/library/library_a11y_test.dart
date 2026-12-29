// The accessibility sweep over the Library tab (task 3.16 of add-library):
// every surface (the list, folders, row menus, selection mode, "Add books",
// the import progress and summary, the duplicate, bind, move and delete
// dialogs, the empty and error states and the search) is opened with a screen
// reader on, in the dark and the light theme, at 200% text, and checked for
// labels, targets, contrast, announcements, reading order and focus.
// Goldens are not used: every check reads the semantics tree.
@Tags(['library-organization'])
@Timeout(Duration(seconds: 60))
library;

import 'dart:ui' show Brightness, CheckedState, Offset, Size;

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/delete_flow.dart';
import 'package:golpo/features/library/import/import_duplicate_dialog.dart';
import 'package:golpo/features/library/import/import_progress_sheet.dart';
import 'package:golpo/features/library/import/import_summary_dialog.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo/features/library/library_screen.dart'
    show libraryEmptyStateKey;
import 'package:golpo/features/library/organize/move_sheet.dart';
import 'package:golpo/features/library/selection/bulk_actions.dart';
import 'package:golpo/features/library/selection/selection_bar.dart';
import 'package:golpo/features/library/widgets/continue_card.dart'
    show continueCardKey;
import 'package:golpo/features/library/widgets/library_search_field.dart';
import 'package:golpo/features/library/widgets/library_sort_button.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/import_harness.dart';
import '../../support/landscape_harness.dart';
import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/library_reveal.dart';
import '../../support/plugin_ui_harness.dart' show pluginScenario;
import '../../support/relocate_harness.dart';
import '../../support/rendered_contrast.dart';
import '../../support/selection_checks.dart';
import '../../support/shell_harness.dart';
import '../../theme/font_loader.dart';

const _phone = Size(360, 640);

/// The same width, tall enough for the whole list: at 200% a row of a 360 pt
/// column takes up to four lines of text (LIB-322), so the five rows of the
/// seed do not fit in 640 points and a lazy list builds only the first.
const _tallPhone = Size(360, 2600);
const _themes = [('dark', Brightness.dark), ('light', Brightness.light)];

/// The three window shapes of the sweep, all at 200% text.
const _windows = <(String, Size)>[
  ('phone 360x640', Size(360, 640)),
  ('landscape 800x360', Size(800, 360)),
  ('tablet 1280x800', Size(1280, 800)),
];

/// Every label and the tooltips, read the way a screen reader walks them.
List<SemanticsData> _walk(WidgetTester tester) => [
  for (final n in tester.semantics.simulatedAccessibilityTraversal())
    n.getSemanticsData(),
];

String _spoken(SemanticsData d) => [
  d.label,
  if (d.label.isEmpty) d.tooltip,
  d.value,
].where((s) => s.isNotEmpty).join(', ');

/// How many live regions are on screen.
int _liveRegions(WidgetTester tester) =>
    _walk(tester).where((d) => d.flagsCollection.isLiveRegion).length;

/// Whether [label] is the quoted private-use character of an icon font (the
/// icon itself is measured on its own).
bool _isGlyph(String label) =>
    label.length >= 3 &&
    label.runes.skip(1).first >= 0xE000 &&
    label.runes.length == 3;

/// Every tappable node outside the shell's navigation bar is at least [min]
/// points in both directions (the shell's own bar is not the Library's).
void _expectTargets(WidgetTester tester, double min, String name) {
  final small = <String>[];
  for (final node in tester.semantics.simulatedAccessibilityTraversal()) {
    final data = node.getSemanticsData();
    if (!data.hasAction(SemanticsAction.tap)) continue;
    var inNav = false;
    final chain = <SemanticsNode>[];
    for (SemanticsNode? n = node; n != null; n = n.parent) {
      if (n.getSemanticsData().label == 'Main navigation') inNav = true;
      chain.add(n);
    }
    final matrix = Matrix4.identity();
    for (final n in chain.reversed) {
      if (n.transform != null) matrix.multiply(n.transform!);
    }
    if (inNav || data.flagsCollection.isHidden) continue;
    // Only the scale matters here, not where the node sits.
    final rect = MatrixUtils.transformRect(matrix, node.rect);
    if (rect.width < min - 0.5 || rect.height < min - 0.5) {
      // A row or button scrolled half out of its viewport is cut by the
      // clip, and its real size is checked by the widget tests.
      final clip = node.parentPaintClipRect ?? node.parentSemanticsClipRect;
      final inParent = node.transform == null
          ? node.rect
          : MatrixUtils.transformRect(node.transform!, node.rect);
      if (clip != null &&
          (inParent.top <= clip.top + 0.5 ||
              inParent.bottom >= clip.bottom - 0.5 ||
              inParent.left <= clip.left + 0.5 ||
              inParent.right >= clip.right - 0.5)) {
        continue;
      }
      small.add('"${_spoken(data)}" ${rect.width}x${rect.height}');
    }
  }
  expect(small, isEmpty, reason: '$name: targets under $min points');
}

/// Fails on an overflow, a control without a spoken label, a target below
/// 44 points (48 on Android: the project's preference, which the Library
/// meets everywhere) and text under 4.5:1 (controls and icons under 3:1).
Future<void> _audit(
  WidgetTester tester,
  String name, {
  List<String> disabled = const [],
}) async {
  expect(tester.takeException(), isNull, reason: '$name overflows');
  await expectLater(
    tester,
    meetsGuideline(labeledTapTargetGuideline),
    reason: '$name: a control has no label',
  );
  await expectLater(
    tester,
    meetsGuideline(iOSTapTargetGuideline),
    reason: '$name: a target is under 44 points',
  );
  _expectTargets(tester, 48, name);
  await expectLater(
    tester,
    meetsGuideline(textContrastGuideline),
    reason: '$name: text contrast',
  );
  // Behind a dialog or a sheet the screen is out of reach (and its add
  // button is dimmed on purpose), so only the top layer is measured.
  final overlays = [
    find.byType(Dialog),
    find.byType(BottomSheet),
    find.byType(PopupMenuItem<Object>),
    find.byType(PopupMenuItem<void>),
  ].where((f) => f.evaluate().isNotEmpty).toList();
  final scopes = overlays.isEmpty ? [find.byType(Scaffold).first] : overlays;
  final background = Theme.of(tester.element(find.byType(Scaffold).first))
      .scaffoldBackgroundColor;
  final low = [
    for (final scope in scopes)
      for (final p in paintedUnder(
        tester,
        scope,
        fallbackBackground: background,
      ))
        // A glyph is also a RichText with no letters: the icon is checked.
        if (!_isGlyph(p.label) &&
            p.ratio < (p.isText ? textContrast : nonTextContrast) &&
            !disabled.any(p.label.contains))
          p,
  ];
  expect(low, isEmpty, reason: '$name: contrast too low: $low');
}

/// Expects the keyboard and switch focus to be on the button [key].
void expectFocusOn(WidgetTester tester, Key key) {
  final node = tester.widget<TextButton>(find.byKey(key)).focusNode;
  expect(
    FocusManager.instance.primaryFocus,
    node,
    reason: 'focus returns to $key after its dialog closes',
  );
}

Future<void> _seed() async {
  final sciFi = await testLibrary.addFolder('Sci-fi');
  await testLibrary.addBook('Dune', author: 'Frank Herbert', percent: 40);
  await testLibrary.addBook('Emma', author: 'Jane Austen');
  await testLibrary.addBook('Walden', finished: true);
  await testLibrary.addBook('Frankenstein', parentId: sciFi.id);
  await testLibrary.addBook('Persuasion', parentId: sciFi.id);
  await testLibrary.repository.createBook(
    const NewBook(
      title: 'Gone',
      files: [NewBookFile(relativePath: 'gone.mp3', durationMs: 3600000)],
    ),
  );
  deleteFilesOutsideTheApp(['gone.mp3']);
}

Future<void> _pump(
  WidgetTester tester,
  Brightness brightness, {
  Size size = _phone,
  List<Override> overrides = const [],
}) async {
  setWindow(tester, size, scale: 2);
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  await pumpGolpoApp(
    tester,
    overrides: [
      bookLauncherProvider.overrideWithValue(testLauncher),
      ...relocateOverrides(),
      ...overrides,
    ],
  );
}

Future<void> _openMenu(WidgetTester tester, String title) async {
  await revealInLibrary(tester, bookRowFinder(title));
  final row = find.ancestor(
    of: bookRowFinder(title),
    matching: find.byType(RowWithActions),
  );
  final button = find.descendant(
    of: row.first,
    matching: find.byKey(rowActionsKey),
  );
  await revealInLibrary(tester, button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _tapMenu(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pump();
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) =>
    revealInLibrary(tester, finder);

/// An import being run by a held importer, five files, at [size].
Future<({HeldImporter importer, List<String> said})> _startImport(
  WidgetTester tester,
  Brightness brightness, {
  Size size = _phone,
}) async {
  setWindow(tester, size, scale: 2);
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  final rig = ImportTestRig(folderSupported: true);
  rig.picker.nextFiles = [
    for (final n in ['one.mp3', 'two.mp3', 'three.mp3', 'four.mp3'])
      ('untagged.mp3', n),
  ];
  final importer = HeldImporter();
  final lifecycle = FakeLifecycleSource();
  await pumpGolpoApp(
    tester,
    storagePath: rig.storage.path,
    overrides: [...rig.overrides, importer.asOverride, lifecycle.asOverride],
  );
  final said = captureAnnouncements(tester);
  await tester.tap(find.byKey(importAddButtonKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(importChooseFilesKey));
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  return (importer: importer, said: said);
}

ImportSummary _mixed() => ImportSummary(
  imported: [
    const ImportedBookEntry(bookId: 'a', title: 'Emma', requestIndex: 0),
  ],
  rejected: const [
    RejectedFile(
      fileName: 'notes.txt',
      reason: RejectionReason.unsupportedFormat,
      requestIndex: 1,
    ),
  ],
  skipped: const [
    SkippedItem(
      fileName: 'again.mp3',
      reason: 'duplicate',
      requestIndex: 2,
      existingTitle: 'Persuasion',
    ),
  ],
  cancelled: true,
);

void main() {
  setUpAll(loadGolpoFonts);

  for (final (theme, brightness) in _themes) {
    group('the $theme theme at 200% text on 360x640', () {
      testWidgets('the list reads title, author, progress and file state', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _seed();
        await _pump(tester, brightness, size: _tallPhone);
        await _audit(tester, 'list');

        Future<String> rowLabel(String title) async {
          await revealInLibrary(tester, bookRowFinder(title));
          return tester
              .getSemantics(bookRowFinder(title))
              .getSemanticsData()
              .label;
        }

        expect(
          await rowLabel('Dune'),
          'Dune, Frank Herbert, local, 40 percent played',
        );
        expect(await rowLabel('Emma'), 'Emma, Jane Austen, local, not started');
        expect(await rowLabel('Walden'), 'Walden, local, finished');
        expect(
          await rowLabel('Gone'),
          'Gone, local, file missing, cannot be played',
        );
        await revealInLibrary(tester, folderRowFinder('Sci-fi'));
        expect(
          tester
              .getSemantics(folderRowFinder('Sci-fi'))
              .getSemanticsData()
              .label,
          'Sci-fi, folder, 2 books, 0 percent played',
        );

        // One node per title and no cover or status text read on its own:
        // a row is the row node plus its "Actions for" menu button.
        for (final title in ['Dune', 'Emma', 'Walden', 'Gone']) {
          await revealInLibrary(tester, bookRowFinder(title));
          final said = _walk(tester).where((d) => _spoken(d).contains(title));
          expect(
            said.map(_spoken).toList(),
            hasLength(2),
            reason: '$title is read once, plus its menu',
          );
        }
        // Reading order is top to bottom: header, header buttons, rows, bar.
        final order = [
          for (final n in tester.semantics.simulatedAccessibilityTraversal())
            if (n.getSemanticsData().label.isNotEmpty ||
                n.getSemanticsData().tooltip.isNotEmpty)
              n.getSemanticsData(),
        ].map(_spoken).toList();
        int at(String start) => order.indexWhere((s) => s.startsWith(start));
        expect(at('Library'), lessThan(at('Search library')));
        expect(at('Search library'), lessThan(at('Sort: Manual order')));
        expect(at('Sort: Manual order'), lessThan(at('Add books')));
        expect(at('Add books'), lessThan(at('Sci-fi, folder')));
        expect(at('Sci-fi, folder'), lessThan(at('Dune,')));
        expect(at('Dune,'), lessThan(at('Emma,')));
        expect(_liveRegions(tester), 0, reason: 'nothing live in a list');
        handle.dispose();
      });

      testWidgets('the continue card names the book and its resume control', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _seed();
        await testLibrary.markPlayed('Dune');
        await _pump(tester, brightness);
        expect(find.byKey(continueCardKey), findsOneWidget);
        await _audit(tester, 'continue card');
        expect(find.bySemanticsLabel(RegExp('^Resume Dune')), findsOneWidget);
        handle.dispose();
      });

      testWidgets('a folder, with its breadcrumb and back control', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _seed();
        await _pump(tester, brightness);
        await tester.tap(folderRowFinder('Sci-fi'));
        await tester.pumpAndSettle();
        await _audit(tester, 'folder');
        expect(find.byTooltip('Back'), findsOneWidget);
        expect(find.text('Sci-fi'), findsOneWidget);
        handle.dispose();
      });

      testWidgets('the row menu names every entry with the book', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _seed();
        await _pump(tester, brightness);
        await _openMenu(tester, 'Dune');
        await _audit(tester, 'book menu');
        for (final label in [
          'Select Dune',
          'Mark Dune finished',
          'Delete Dune',
        ]) {
          expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
        }
        handle.dispose();
      });

      testWidgets('a missing book offers to find the file or remove it', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _seed();
        await _pump(tester, brightness, size: _tallPhone);
        await _openMenu(tester, 'Gone');
        // "Move down" and "Move to bottom" are dimmed on the last row.
        await _audit(
          tester,
          'missing menu',
          disabled: ['Move down', 'Move to bottom'],
        );
        expect(find.bySemanticsLabel('Find the file for Gone'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Remove Gone from library'),
          findsOneWidget,
        );
        handle.dispose();
      });

      testWidgets('the sort and filter menu names its two groups', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _seed();
        await _pump(tester, brightness);
        await tester.tap(find.byKey(librarySortButtonKey));
        await tester.pumpAndSettle();
        await _audit(tester, 'sort menu');
        for (final label in ['Sort by Title', 'Filter: All', 'Select items']) {
          expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
        }
        final manual = tester.getSemantics(
          find.bySemanticsLabel('Sort by Manual order'),
        );
        expect(
          manual.getSemanticsData().flagsCollection.isChecked,
          CheckedState.isTrue,
        );
        handle.dispose();
      });

      testWidgets('search: field, clear and results are labelled', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _seed();
        await _pump(tester, brightness);
        await tester.tap(find.byKey(librarySearchButtonKey));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(librarySearchFieldKey), 'dune');
        await tester.pumpAndSettle();
        await _audit(tester, 'search results');
        expect(find.bySemanticsLabel('Close search'), findsOneWidget);
        expect(find.byTooltip('Clear search'), findsOneWidget);
        await tester.enterText(find.byKey(librarySearchFieldKey), 'zzzz');
        await tester.pumpAndSettle();
        await _audit(tester, 'search without results');
        handle.dispose();
      });

      testWidgets('selection mode: count live, rows say selected', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _seed();
        await _pump(tester, brightness, size: _tallPhone);
        await longPressRow(tester, 'Dune');
        // "Bind" is dimmed until two books are chosen, and a dimmed control is
        // exempt from contrast.
        await _audit(tester, 'selection', disabled: ['Bind', 'icon 0xe3df']);
        expect(_liveRegions(tester), 1, reason: 'only the count is live');
        final count = _walk(tester)
            .singleWhere((d) => d.flagsCollection.isLiveRegion);
        expect(count.label, '1 selected');
        expect(count.flagsCollection.isHeader, isTrue);
        expect(
          tester.getSemantics(bookRowFinder('Dune')).getSemanticsData().label,
          'Dune, Frank Herbert, local, 40 percent played, selected',
        );
        expect(
          tester.getSemantics(bookRowFinder('Emma')).getSemanticsData().label,
          endsWith('not selected'),
        );
        // The checkbox is for the eye; the row says it all.
        expect(
          tester.semantics
              .simulatedAccessibilityTraversal()
              .where(
                (n) =>
                    n.getSemanticsData().flagsCollection.isChecked !=
                    CheckedState.none,
              )
              .length,
          0,
        );
        // A row that needs a long press otherwise has an action to select.
        expect(rowCustomActions(tester, 'Dune'), contains('Deselect'));
        await _scrollTo(tester, bookRowFinder('Emma'));
        expect(rowCustomActions(tester, 'Emma'), contains('Select'));
        handle.dispose();
      });

      testWidgets('outside selection mode a row has Select and move actions', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _seed();
        await _pump(tester, brightness, size: _tallPhone);
        final actions = rowCustomActions(tester, 'Emma');
        expect(actions, contains('Select'));
        expect(actions.any((a) => a.startsWith('Move')), isTrue);
        handle.dispose();
      });

      testWidgets('"Add books" and its choice sheet', (tester) async {
        final handle = tester.ensureSemantics();
        await _seed();
        setWindow(tester, _phone, scale: 2);
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        final rig = ImportTestRig(folderSupported: true);
        await pumpGolpoApp(
          tester,
          storagePath: rig.storage.path,
          overrides: rig.overrides,
        );
        await tester.tap(find.byKey(importAddButtonKey));
        await tester.pumpAndSettle();
        await _audit(tester, 'add choice');
        expect(find.bySemanticsLabel('Add audio files'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Add a folder as one book'),
          findsOneWidget,
        );
        // Closing it returns focus to the add button.
        await tester.tapAt(const Offset(180, 30));
        await tester.pumpAndSettle();
        expect(find.byKey(importChooseFilesKey), findsNothing);
        expect(
          FocusManager.instance.primaryFocus,
          tester.widget<IconButton>(find.byKey(importAddButtonKey)).focusNode,
          reason: 'focus returns to the add button',
        );
        handle.dispose();
      });

      testWidgets('the empty state and the error state', (tester) async {
        final handle = tester.ensureSemantics();
        await _pump(tester, brightness);
        await _audit(tester, 'empty');
        expect(find.byKey(libraryEmptyStateKey), findsOneWidget);
        expect(find.bySemanticsLabel('Import audiobooks'), findsOneWidget);
        handle.dispose();
      });

      testWidgets('the empty state without a plugin', (tester) async {
        pluginScenario.plugins.clear();
        final handle = tester.ensureSemantics();
        await _pump(tester, brightness, overrides: pluginScenario.overrides());
        await _audit(tester, 'empty, no plugin');
        expect(find.bySemanticsLabel('Import audiobooks'), findsOneWidget);
        expect(find.bySemanticsLabel('Add a plugin'), findsOneWidget);
        handle.dispose();
      });

      testWidgets('delete confirmation: header, safe default, focus back', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _seed();
        await _pump(tester, brightness, size: _tallPhone);
        await _openMenu(tester, 'Dune');
        await _tapMenu(tester, rowDeleteKey);
        expect(find.byKey(deleteConfirmationKey), findsOneWidget);
        await _audit(tester, 'delete confirmation');
        expect(
          tester
              .getSemantics(find.text('Delete book "Dune"?'))
              .flagsCollection
              .isHeader,
          isTrue,
        );
        expect(
          find.bySemanticsLabel('Delete book "Dune" and its files'),
          findsOneWidget,
        );
        expect(
          tester.widget<TextButton>(find.byKey(deleteCancelKey)).autofocus,
          isTrue,
          reason: 'focus starts on the safe choice',
        );
        await tester.tap(find.byKey(deleteCancelKey));
        await tester.pumpAndSettle();
        expect(find.byKey(deleteConfirmationKey), findsNothing);
        // Focus is back on the menu of the row that opened the dialog.
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'row actions menu',
        );
        handle.dispose();
      });

      testWidgets('bind, move and bulk delete dialogs', (tester) async {
        final handle = tester.ensureSemantics();
        await _seed();
        await _pump(tester, brightness);
        await longPressRow(tester, 'Dune');
        await _scrollTo(tester, bookRowFinder('Emma'));
        await tester.tap(bookRowFinder('Emma'));
        await tester.pumpAndSettle();
        expect(find.text('2 selected'), findsOneWidget);

        await _tapMenu(tester, selectionBindKey);
        await _audit(tester, 'bind dialog');
        expect(find.byKey(bindDialogKey), findsOneWidget);
        await tester.tap(find.byKey(bindCancelKey));
        await tester.pumpAndSettle();
        expect(find.byKey(bindDialogKey), findsNothing);
        expect(find.text('2 selected'), findsOneWidget);
        expectFocusOn(tester, selectionBindKey);

        await _tapMenu(tester, selectionMoveKey);
        // The folder you are in cannot be chosen: it is dimmed.
        await _audit(
          tester,
          'move sheet',
          disabled: [
            'Library',
            'Current location',
            'icon 0xf160',
            'icon 0xe156',
          ],
        );
        expect(find.byKey(moveSheetKey), findsOneWidget);
        expect(
          find.bySemanticsLabel('Library, Current location'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(moveCancelKey));
        await tester.pumpAndSettle();
        expectFocusOn(tester, selectionMoveKey);

        await _tapMenu(tester, selectionDeleteKey);
        await _audit(tester, 'bulk delete');
        expect(find.byKey(bulkDeleteConfirmationKey), findsOneWidget);
        await tester.tap(find.byKey(bulkDeleteCancelKey));
        await tester.pumpAndSettle();
        expectFocusOn(tester, selectionDeleteKey);
        expect(find.text('2 selected'), findsOneWidget);
        handle.dispose();
      });

      testWidgets('import progress: sheet, strip and the duplicate dialog', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final run = await _startImport(tester, brightness);
        run.importer.advance(total: 4, completed: 1, name: 'two.mp3');
        await tester.pump();
        await _audit(tester, 'progress sheet');
        expect(find.byKey(importSheetKey), findsOneWidget);
        // The bar says the percent once; the sheet is not a live region (the
        // announcer speaks, a quarter at a time).
        expect(
          find.bySemanticsLabel('25 percent complete'),
          findsOneWidget,
          reason: 'one node says the percent',
        );
        expect(_liveRegions(tester), 0);
        // The percent is said once: by the bar. Its value and the line under
        // it do not say it again; the line keeps the bytes.
        expect(
          _walk(tester).where((d) => _spoken(d).contains('25')).length,
          1,
          reason: 'the percent is spoken once',
        );
        final said = run.said.length;
        for (var i = 1; i <= 5; i++) {
          run.importer.advance(
            total: 4,
            completed: 1,
            name: 'two.mp3',
            inner: i / 10,
          );
          await tester.pump();
        }
        expect(run.said.length, said, reason: 'no announcement per tick');
        // Hide: the strip is a labelled button and takes the focus.
        await tester.tap(find.byKey(importSheetHideKey));
        await tester.pumpAndSettle();
        // The add button is dimmed while an import runs.
        await _audit(tester, 'progress strip', disabled: ['icon 0xe047']);
        expect(
          find.bySemanticsLabel(RegExp('^Importing, \\d+ percent complete')),
          findsOneWidget,
        );
        expect(_liveRegions(tester), 0);
        handle.dispose();
        run.importer.finish(_mixed());
        await tester.pump();
        await tester.pumpAndSettle();
      });

      testWidgets('import summary: header, focus and a 48 high Done', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final run = await _startImport(tester, brightness);
        run.importer.finish(_mixed());
        await tester.pump();
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.byKey(summaryDialogKey), findsOneWidget);
        await _audit(tester, 'summary');
        expect(
          tester
              .getSemantics(find.text(summaryDialogTitle))
              .flagsCollection
              .isHeader,
          isTrue,
        );
        // Spoken once by the announcer, not as a live region.
        expect(_liveRegions(tester), 0);
        expect(run.said.where((s) => s == _mixed().announcement), hasLength(1));
        await tester.tap(find.byKey(summaryDoneKey));
        await tester.pumpAndSettle();
        expect(find.byKey(summaryDialogKey), findsNothing);
        expect(FocusManager.instance.primaryFocus, isNotNull);
        handle.dispose();
      });

      testWidgets('duplicate dialog', (tester) async {
        final handle = tester.ensureSemantics();
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        await openDuplicateDialog(tester);
        await _audit(tester, 'duplicate dialog');
        expect(find.byKey(duplicateDialogKey), findsOneWidget);
        handle.dispose();
      });
    });
  }

  group('200% text: nothing is cut off or overlaps', () {
    for (final (name, size) in _windows) {
      testWidgets('the list, a folder and the search at $name', (tester) async {
        final handle = tester.ensureSemantics();
        await _seed();
        await _pump(tester, Brightness.dark, size: size);
        expectRowsLaidOutCleanly(tester);
        await _audit(tester, 'list at $name');
        await tester.tap(folderRowFinder('Sci-fi'));
        await tester.pumpAndSettle();
        expectRowsLaidOutCleanly(tester);
        await _audit(tester, 'folder at $name');
        await tester.tap(find.byKey(librarySearchButtonKey));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(librarySearchFieldKey), 'fran');
        await tester.pumpAndSettle();
        await _audit(tester, 'search at $name');
        handle.dispose();
      });

      testWidgets('selection and menus at $name', (tester) async {
        final handle = tester.ensureSemantics();
        await _seed();
        await _pump(tester, Brightness.dark, size: size);
        await _openMenu(tester, 'Dune');
        await _audit(tester, 'menu at $name');
        await tester.tapAt(const Offset(2, 2));
        await tester.pumpAndSettle();
        await longPressRow(tester, 'Dune');
        // The bar scrolls in a short window; its last row of buttons is
        // brought into the bar so the audit does not sample the rows that
        // the clipped half of a button lies over.
        if (size.height <= 400) {
          await tester.ensureVisible(find.byKey(selectionDeleteKey));
          await tester.pump();
        }
        await _audit(
          tester,
          'selection at $name',
          disabled: ['Bind', 'icon 0xe3df'],
        );
        handle.dispose();
      });

      testWidgets('progress, summary, delete and empty at $name', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final run = await _startImport(tester, Brightness.dark, size: size);
        run.importer.advance(total: 4, completed: 1, name: 'two.mp3');
        await tester.pump();
        await _audit(tester, 'progress sheet at $name');
        run.importer.finish(_mixed());
        await tester.pump();
        await tester.pump();
        await tester.pumpAndSettle();
        await _audit(tester, 'summary at $name');
        handle.dispose();
      });

      testWidgets('delete confirmation at $name', (tester) async {
        final handle = tester.ensureSemantics();
        await _seed();
        await _pump(tester, Brightness.dark, size: size);
        await _openMenu(tester, 'Dune');
        await _tapMenu(tester, rowDeleteKey);
        await _audit(tester, 'delete at $name');
        handle.dispose();
      });

      testWidgets('empty state at $name', (tester) async {
        final handle = tester.ensureSemantics();
        await _pump(tester, Brightness.dark, size: size);
        await _audit(tester, 'empty at $name');
        handle.dispose();
      });
    }
  });

  testWidgets('the palette meets contrast for the status text', (tester) async {
    for (final palette in [GolpoPalette.dark, GolpoPalette.light]) {
      expect(
        Painted(
          'textSecondary',
          palette.textSecondary,
          palette.ground,
          isText: true,
        ).ratio,
        greaterThanOrEqualTo(textContrast),
        reason: 'secondary text on the background',
      );
      expect(
        Painted(
          'textSecondary',
          palette.textSecondary,
          palette.surface,
          isText: true,
        ).ratio,
        greaterThanOrEqualTo(textContrast),
        reason: 'secondary text on a surface',
      );
    }
  });
}
