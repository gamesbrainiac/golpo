@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/delete_book.dart';
import 'package:golpo/features/library/organize/move_sheet.dart';
import 'package:golpo/features/library/progress_actions.dart';
import 'package:golpo/features/library/selection/bulk_actions.dart';
import 'package:golpo/features/library/selection/selection_bar.dart';
import 'package:golpo/features/library/widgets/library_sort_button.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/selection_checks.dart';
import '../../support/shell_harness.dart';

List<String> _spoken = [];

void _listen(WidgetTester tester) {
  _spoken = [];
  tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(
    SystemChannels.accessibility,
    (message) async {
      final data = (message as Map?)?['data'] as Map?;
      final text = data?['message'] as String?;
      if (text != null) _spoken.add(text);
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger
        .setMockDecodedMessageHandler<dynamic>(
          SystemChannels.accessibility,
          null,
        ),
  );
}

Future<void> _pump(
  WidgetTester tester, {
  List<Override> overrides = const [],
}) => pumpGolpoApp(
  tester,
  overrides: [
    bookLauncherProvider.overrideWithValue(testLauncher),
    ...overrides,
  ],
);

Future<void> _seed3() async {
  await testLibrary.addBook('Dune', percent: 10);
  await testLibrary.addBook('Emma', percent: 10);
  await testLibrary.addBook('Ulysses', percent: 10);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _selectAll3(WidgetTester tester) async {
  await longPressRow(tester, 'Dune');
  await _tap(tester, bookRowFinder('Emma'));
  await _tap(tester, bookRowFinder('Ulysses'));
}

Future<int> _finishedCount() async {
  var n = 0;
  for (final id in testLibrary.bookIds.values) {
    if ((await testLibrary.progress.getProgress(id))?.finished ?? false) n++;
  }
  return n;
}

void main() {
  group('entering and leaving', () {
    testWidgets('a long press starts selection mode and announces it', (
      tester,
    ) async {
      _listen(tester);
      await _seed3();
      await _pump(tester);
      await longPressRow(tester, 'Dune');
      expect(selectionModeShows, isTrue);
      expect(find.text('1 selected'), findsOneWidget);
      expect(_spoken, contains('Selection mode on, 1 selected'));
      // Tapping now toggles instead of opening.
      await _tap(tester, bookRowFinder('Emma'));
      expect(find.text('2 selected'), findsOneWidget);
      expect(_spoken.last, 'Selected Emma, 2 selected');
      await _tap(tester, bookRowFinder('Emma'));
      expect(find.text('1 selected'), findsOneWidget);
      expect(_spoken.last, 'Deselected Emma, 1 selected');
      expect(testLauncher.opened, isEmpty);
    });

    testWidgets('the Select entry of the sort menu and the row menu start it', (
      tester,
    ) async {
      _listen(tester);
      await _seed3();
      await _pump(tester);
      await _tap(tester, find.byKey(librarySortButtonKey));
      await _tap(tester, find.byKey(librarySelectEntryKey));
      expect(selectionModeShows, isTrue);
      expect(find.text('0 selected'), findsOneWidget);
      expect(_spoken, contains('Selection mode on, 0 selected'));
      await _tap(tester, find.byKey(selectionDoneKey));
      expect(selectionModeShows, isFalse);
      expect(_spoken.last, 'Selection mode off');

      await _tap(tester, find.byTooltip('Actions for Emma'));
      await _tap(tester, find.byKey(rowSelectKey));
      expect(find.text('1 selected'), findsOneWidget);
      expect(tester.widget<Checkbox>(rowCheckbox('Emma')).value, isTrue);
      expect(tester.widget<Checkbox>(rowCheckbox('Dune')).value, isFalse);
    });

    testWidgets('a screen reader selects without a long press', (tester) async {
      final handle = tester.ensureSemantics();
      await _seed3();
      await _pump(tester);
      expect(rowCustomActions(tester, 'Dune'), contains('Select'));
      final node = tester.getSemantics(bookRowFinder('Dune'));
      final id = [
        for (final id
            in node.getSemanticsData().customSemanticsActionIds ??
                const <int>[])
          if (CustomSemanticsAction.getAction(id)!.label == 'Select') id,
      ].single;
      node.owner!.performAction(node.id, SemanticsAction.customAction, id);
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      final data = tester.getSemantics(bookRowFinder('Dune'));
      expect(data.label, endsWith(', selected'));
      expect(
        tester.getSemantics(bookRowFinder('Emma')).label,
        endsWith(', not selected'),
      );
      expect(rowCustomActions(tester, 'Dune'), contains('Deselect'));
      handle.dispose();
    });

    testWidgets('select all, then Done leaves the mode', (tester) async {
      await _seed3();
      await _pump(tester);
      await longPressRow(tester, 'Dune');
      await _tap(tester, find.byKey(selectionSelectAllKey));
      expect(find.text('3 selected'), findsOneWidget);
      await _tap(tester, find.byKey(selectionDoneKey));
      expect(selectionModeShows, isFalse);
    });

    testWidgets('system back leaves the mode first', (tester) async {
      await _seed3();
      await _pump(tester);
      await longPressRow(tester, 'Dune');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(selectionModeShows, isFalse);
    });
  });

  group('mark finished', () {
    testWidgets('marks every selected book and leaves the mode', (
      tester,
    ) async {
      _listen(tester);
      await _seed3();
      await _pump(tester);
      await _selectAll3(tester);
      await _tap(tester, find.byKey(selectionMarkFinishedKey));
      expect(await _finishedCount(), 3);
      expect(selectionModeShows, isFalse);
      expect(find.text('Marked 3 books finished'), findsOneWidget);
      expect(_spoken.last, 'Marked 3 books finished. Selection mode off');
    });

    testWidgets('a partial failure names the failed book and keeps it', (
      tester,
    ) async {
      await _seed3();
      await _pump(
        tester,
        overrides: [
          changeProgressProvider.overrideWith((ref) {
            return (bookId, change) async {
              if (bookId == testLibrary.bookIds['Emma']) {
                throw StateError('disk');
              }
              await testLibrary.progress.markFinished(bookId);
            };
          }),
        ],
      );
      await _selectAll3(tester);
      await _tap(tester, find.byKey(selectionMarkFinishedKey));
      expect(await _finishedCount(), 2);
      expect(find.byKey(bulkResultKey), findsOneWidget);
      expect(find.textContaining('"Emma"'), findsOneWidget);
      expect(find.textContaining('2 of 3 done'), findsOneWidget);
      await _tap(tester, find.byKey(bulkResultOkKey));
      // Only the failed one stays selected.
      expect(find.text('1 selected'), findsOneWidget);
      expect(tester.widget<Checkbox>(rowCheckbox('Emma')).value, isTrue);
    });
  });

  group('move', () {
    testWidgets('moves the selected books into a folder', (tester) async {
      await _seed3();
      final folder = await testLibrary.addFolder('Sci-fi');
      await _pump(tester);
      await longPressRow(tester, 'Dune');
      await _tap(tester, bookRowFinder('Emma'));
      await _tap(tester, find.byKey(selectionMoveKey));
      await _tap(
        tester,
        find.descendant(
          of: find.byKey(moveSheetKey),
          matching: find.text('Sci-fi'),
        ),
      );
      final inside = await testLibrary.repository.listChildren(folder.id);
      expect({for (final i in inside) i.title}, {'Dune', 'Emma'});
      expect(selectionModeShows, isFalse);
    });

    testWidgets('a name clash fails only that item', (tester) async {
      await testLibrary.addFolder('A');
      final b = await testLibrary.addFolder('B');
      await testLibrary.addFolder('A', parentId: b.id);
      await _pump(tester);
      await _tap(tester, find.byKey(librarySortButtonKey));
      await _tap(tester, find.byKey(librarySelectEntryKey));
      await _tap(tester, folderRowFinder('A'));
      await _tap(tester, find.byKey(selectionMoveKey));
      await _tap(tester, find.byKey(moveTargetKey(b.id)));
      expect(find.byKey(bulkResultKey), findsOneWidget);
      expect(find.textContaining('"A"'), findsWidgets);
    });
  });

  group('bind', () {
    testWidgets('asks for a title and joins linked books', (tester) async {
      await testLibrary.addLinkedBook('Part 1');
      await testLibrary.addLinkedBook('Part 2');
      await testLibrary.addLinkedBook('Part 3');
      await _pump(
        tester,
        overrides: [
          libraryBinderProvider.overrideWith((ref) async {
            return LibraryBinder(
              testLibrary.db,
              features: testLibrary.features,
            );
          }),
        ],
      );
      await longPressRow(tester, 'Part 1');
      await _tap(tester, bookRowFinder('Part 2'));
      await _tap(tester, bookRowFinder('Part 3'));
      await _tap(tester, find.byKey(selectionBindKey));
      expect(
        tester
            .widget<TextField>(find.byKey(bindTitleFieldKey))
            .controller!
            .text,
        'Part 1',
      );
      await tester.enterText(find.byKey(bindTitleFieldKey), 'The whole book');
      await _tap(tester, find.byKey(bindConfirmKey));
      final top = await testLibrary.repository.listChildren(null);
      expect([for (final i in top) i.title], ['The whole book']);
      expect(selectionModeShows, isFalse);
    });

    testWidgets('a refusal changes nothing and says why', (tester) async {
      await _seed3();
      await _pump(tester);
      await _selectAll3(tester);
      await _tap(tester, find.byKey(selectionBindKey));
      await _tap(tester, find.byKey(bindConfirmKey));
      expect(find.byKey(bulkResultKey), findsOneWidget);
      expect(find.textContaining('copied into Golpo'), findsOneWidget);
      await _tap(tester, find.byKey(bulkResultOkKey));
      expect(find.text('3 selected'), findsOneWidget);
      expect((await testLibrary.repository.listChildren(null)).length, 3);
    });

    testWidgets('needs two books', (tester) async {
      await _seed3();
      await _pump(tester);
      await longPressRow(tester, 'Dune');
      final bind = tester.widget<TextButton>(find.byKey(selectionBindKey));
      expect(bind.onPressed, isNull);
    });
  });

  group('delete', () {
    testWidgets('confirms with the count and the files, Cancel focused', (
      tester,
    ) async {
      await _seed3();
      await _pump(tester);
      await _selectAll3(tester);
      await _tap(tester, find.byKey(selectionDeleteKey));
      expect(find.text('Delete 3 items?'), findsOneWidget);
      expect(find.textContaining('removes 3 books from Golpo'), findsOneWidget);
      expect(find.textContaining('deletes the audio files'), findsOneWidget);
      expect(
        tester.widget<TextButton>(find.byKey(bulkDeleteCancelKey)).autofocus,
        isTrue,
      );
      await _tap(tester, find.byKey(bulkDeleteCancelKey));
      expect((await testLibrary.repository.listChildren(null)).length, 3);
      expect(find.text('3 selected'), findsOneWidget);
    });

    testWidgets('linked books say their files stay', (tester) async {
      await testLibrary.addLinkedBook('One');
      await testLibrary.addLinkedBook('Two');
      await _pump(tester);
      await longPressRow(tester, 'One');
      await _tap(tester, bookRowFinder('Two'));
      await _tap(tester, find.byKey(selectionDeleteKey));
      expect(find.text('Remove 2 items?'), findsOneWidget);
      expect(
        find.textContaining('audio files stay on your device'),
        findsOneWidget,
      );
    });

    testWidgets('deletes through the single delete and leaves the mode', (
      tester,
    ) async {
      await _seed3();
      await _pump(tester);
      await _selectAll3(tester);
      await _tap(tester, find.byKey(selectionDeleteKey));
      await _tap(tester, find.byKey(bulkDeleteConfirmKey));
      expect(await testLibrary.repository.listChildren(null), isEmpty);
      expect(selectionModeShows, isFalse);
    });

    testWidgets('a partial failure keeps the failed book and says which', (
      tester,
    ) async {
      await _seed3();
      await _pump(
        tester,
        overrides: [
          deleteBookProvider.overrideWith((ref) {
            return (id, {bool alsoDeleteText = false}) async {
              if (id == testLibrary.bookIds['Emma']) {
                return DeleteFailed(
                  bookId: id,
                  bookTitle: 'Emma',
                  reason: 'locked',
                );
              }
              return const DeleteCompleted([]);
            };
          }),
        ],
      );
      await _selectAll3(tester);
      await _tap(tester, find.byKey(selectionDeleteKey));
      await _tap(tester, find.byKey(bulkDeleteConfirmKey));
      expect(find.byKey(bulkResultKey), findsOneWidget);
      expect(find.textContaining('Could not delete "Emma"'), findsOneWidget);
      expect(find.textContaining('2 of 3 done'), findsOneWidget);
      await _tap(tester, find.byKey(bulkResultOkKey));
      expect(find.text('1 selected'), findsOneWidget);
    });
  });

  group('layout', () {
    for (final (name, model, landscape) in [
      ('phone', phone, false),
      ('phone landscape', phone, true),
      ('tablet landscape', tablet, true),
    ]) {
      testWidgets('$name at 200% text has no overflow and 48 point targets', (
        tester,
      ) async {
        useDevice(tester, model, landscape: landscape, textScale: 2);
        await _seed3();
        await _pump(tester);
        await longPressRow(tester, 'Dune');
        expect(tester.takeException(), isNull);
        for (final key in [
          selectionMoveKey,
          selectionBindKey,
          selectionMarkFinishedKey,
          selectionDeleteKey,
          selectionDoneKey,
        ]) {
          expect(
            tester.getSize(find.byKey(key)).height,
            greaterThanOrEqualTo(48),
            reason: '$key',
          );
        }
        expect(
          tester.getSize(find.byKey(rowSelectCheckboxKey).first),
          const Size(48, 48),
        );
        await _tap(tester, find.byKey(selectionDeleteKey));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('selection survives a rotation', (tester) async {
      useDevice(tester, tablet);
      await _seed3();
      await _pump(tester);
      await longPressRow(tester, 'Dune');
      await rotateDevice(tester, landscape: true);
      expect(find.text('1 selected'), findsOneWidget);
      expect(tester.widget<Checkbox>(rowCheckbox('Dune')).value, isTrue);
    });
  });
}
