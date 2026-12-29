import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/library/library_list.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/organize/move_sheet.dart';
import 'package:golpo/features/library/organize/organize_actions.dart';
import 'package:golpo/features/library/organize/organize_text.dart';
import 'package:golpo/features/library/selection/selection_state.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/drag_harness.dart' show gapBefore;
import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/library_reveal.dart';
import '../../support/shell_harness.dart';

List<String> _spoken = [];

/// Records what the app tells a screen reader.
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

Finder _actions(String title) => find.byTooltip('Actions for $title');

Future<void> _openMenu(WidgetTester tester, String title) async {
  await revealInLibrary(tester, _actions(title));
  await tester.tap(_actions(title));
  await tester.pumpAndSettle();
}

Future<void> _tapEntry(WidgetTester tester, Key key) async {
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

bool _enabled(WidgetTester tester, Key key) =>
    tester.widget<PopupMenuItem<void>>(find.byKey(key)).enabled;

Future<List<String>> _order(String? parentId) async => [
  for (final i in await testLibrary.repository.listChildren(parentId)) i.title,
];

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(GolpoApp)));

Future<void> _seed3() async {
  await testLibrary.addBook('Dune');
  await testLibrary.addBook('Emma');
  await testLibrary.addBook('Ulysses');
}

/// The custom action labels the row of [title] exposes.
Set<String> _customActions(WidgetTester tester, Finder row) {
  final data = tester.getSemantics(row).getSemanticsData();
  return {
    for (final id in data.customSemanticsActionIds ?? const <int>[])
      CustomSemanticsAction.getAction(id)!.label!,
  };
}

void _perform(WidgetTester tester, Finder row, String label) {
  final node = tester.getSemantics(row);
  final id = [
    for (final id
        in node.getSemanticsData().customSemanticsActionIds ?? const <int>[])
      if (CustomSemanticsAction.getAction(id)!.label == label) id,
  ].single;
  node.owner!.performAction(node.id, SemanticsAction.customAction, id);
}

void main() {
  group('reorder without drag', () {
    testWidgets('the menu offers the four order actions and Move to', (
      tester,
    ) async {
      await _seed3();
      await pumpGolpoApp(tester);
      await _openMenu(tester, 'Emma');

      expect(find.text(moveToText), findsOneWidget);
      for (final key in [
        rowMoveUpKey,
        rowMoveDownKey,
        rowMoveTopKey,
        rowMoveBottomKey,
      ]) {
        expect(_enabled(tester, key), isTrue);
      }
    });

    testWidgets('the entries that would do nothing are disabled at the ends', (
      tester,
    ) async {
      await _seed3();
      await pumpGolpoApp(tester);
      await _openMenu(tester, 'Dune');
      expect(_enabled(tester, rowMoveUpKey), isFalse);
      expect(_enabled(tester, rowMoveTopKey), isFalse);
      expect(_enabled(tester, rowMoveDownKey), isTrue);
      expect(_enabled(tester, rowMoveBottomKey), isTrue);
      await tester.tapAt(const Offset(1, 1));
      await tester.pumpAndSettle();

      await _openMenu(tester, 'Ulysses');
      expect(_enabled(tester, rowMoveDownKey), isFalse);
      expect(_enabled(tester, rowMoveBottomKey), isFalse);
      expect(_enabled(tester, rowMoveUpKey), isTrue);
    });

    testWidgets('Move up stores the order and announces the position', (
      tester,
    ) async {
      _listen(tester);
      await _seed3();
      await pumpGolpoApp(tester);
      await _openMenu(tester, 'Emma');
      await _tapEntry(tester, rowMoveUpKey);

      expect(await _order(null), ['Emma', 'Dune', 'Ulysses']);
      expect(_spoken, contains('Moved Emma to position 1 of 3'));
      expect(bookRowFinder('Emma'), findsOneWidget);
      // In reading order: the same line, to the left.
      expect(
        tester.getTopLeft(bookRowFinder('Emma')).dx,
        lessThan(tester.getTopLeft(bookRowFinder('Dune')).dx),
      );
    });

    testWidgets('Move down, to top and to bottom', (tester) async {
      _listen(tester);
      await _seed3();
      await pumpGolpoApp(tester);

      await _openMenu(tester, 'Dune');
      await _tapEntry(tester, rowMoveDownKey);
      expect(await _order(null), ['Emma', 'Dune', 'Ulysses']);
      expect(_spoken.last, 'Moved Dune to position 2 of 3');

      await _openMenu(tester, 'Ulysses');
      await _tapEntry(tester, rowMoveTopKey);
      expect(await _order(null), ['Ulysses', 'Emma', 'Dune']);
      expect(_spoken.last, 'Moved Ulysses to position 1 of 3');

      await _openMenu(tester, 'Ulysses');
      await _tapEntry(tester, rowMoveBottomKey);
      expect(await _order(null), ['Emma', 'Dune', 'Ulysses']);
      expect(_spoken.last, 'Moved Ulysses to position 3 of 3');
    });

    testWidgets('the row exposes the actions to a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      _listen(tester);
      await _seed3();
      await pumpGolpoApp(tester);

      expect(_customActions(tester, bookRowFinder('Emma')), {
        moveToText,
        moveUpText,
        moveDownText,
        moveToTopText,
        moveToBottomText,
        selectText,
      });
      expect(_customActions(tester, bookRowFinder('Dune')), {
        moveToText,
        moveDownText,
        moveToBottomText,
        selectText,
      });

      _perform(tester, bookRowFinder('Emma'), moveUpText);
      await tester.pumpAndSettle();
      expect(await _order(null), ['Emma', 'Dune', 'Ulysses']);
      expect(_spoken, contains('Moved Emma to position 1 of 3'));
      // Still the same row, now first, and it still offers the actions.
      expect(
        _customActions(tester, bookRowFinder('Emma')),
        isNot(contains(moveUpText)),
      );
      handle.dispose();
    });

    testWidgets('folders can be moved too', (tester) async {
      await testLibrary.addFolder('Sci-fi');
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);
      await _openMenu(tester, 'Sci-fi');
      await _tapEntry(tester, rowMoveDownKey);
      expect(await _order(null), ['Dune', 'Sci-fi']);
    });

    testWidgets('not in manual order: a hint replaces the actions', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _seed3();
      await pumpGolpoApp(tester);
      await _container(tester)
          .read(librarySortProvider.notifier)
          .choose(LibrarySort.title);
      await tester.pumpAndSettle();

      expect(find.byKey(rowDragHandleKey), findsNothing);
      expect(_customActions(tester, bookRowFinder('Emma')), {
        moveToText,
        selectText,
      });
      await _openMenu(tester, 'Emma');
      expect(find.text(reorderHintText), findsOneWidget);
      expect(find.byKey(rowMoveUpKey), findsNothing);
      expect(find.text(moveToText), findsOneWidget);
      handle.dispose();
    });
  });

  group('reorder by drag', () {
    testWidgets('dragging a handle stores the new order', (tester) async {
      _listen(tester);
      await _seed3();
      await pumpGolpoApp(tester);
      expect(find.byKey(rowDragHandleKey), findsNWidgets(3));

      final handle = find.descendant(
        of: find.ancestor(
          of: bookRowFinder('Emma'),
          matching: find.byType(RowWithActions),
        ),
        matching: find.byKey(rowDragHandleKey),
      );
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 100));
      // Into the gap before Dune's tile, in the same line, to the left.
      final target = gapBefore(tester, 'Dune');
      final from = tester.getCenter(handle);
      for (var i = 1; i <= 8; i++) {
        await gesture.moveTo(Offset.lerp(from, target, i / 8)!);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(await _order(null), ['Emma', 'Dune', 'Ulysses']);
      expect(_spoken, contains('Moved Emma to position 1 of 3'));
      expect(bookRowFinder('Emma'), findsOneWidget);
      // In reading order: the same line, to the left.
      expect(
        tester.getTopLeft(bookRowFinder('Emma')).dx,
        lessThan(tester.getTopLeft(bookRowFinder('Dune')).dx),
      );
    });

    testWidgets('Move down, to top and to bottom', (tester) async {
      _listen(tester);
      await _seed3();
      await pumpGolpoApp(tester);

      await _openMenu(tester, 'Dune');
      await _tapEntry(tester, rowMoveDownKey);
      expect(await _order(null), ['Emma', 'Dune', 'Ulysses']);
      expect(_spoken.last, 'Moved Dune to position 2 of 3');

      await _openMenu(tester, 'Ulysses');
      await _tapEntry(tester, rowMoveTopKey);
      expect(await _order(null), ['Ulysses', 'Emma', 'Dune']);
      expect(_spoken.last, 'Moved Ulysses to position 1 of 3');

      await _openMenu(tester, 'Ulysses');
      await _tapEntry(tester, rowMoveBottomKey);
      expect(await _order(null), ['Emma', 'Dune', 'Ulysses']);
      expect(_spoken.last, 'Moved Ulysses to position 3 of 3');
    });

    testWidgets('the row exposes the actions to a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      _listen(tester);
      await _seed3();
      await pumpGolpoApp(tester);

      expect(_customActions(tester, bookRowFinder('Emma')), {
        moveToText,
        moveUpText,
        moveDownText,
        moveToTopText,
        moveToBottomText,
        selectText,
      });
      expect(_customActions(tester, bookRowFinder('Dune')), {
        moveToText,
        moveDownText,
        moveToBottomText,
        selectText,
      });

      _perform(tester, bookRowFinder('Emma'), moveUpText);
      await tester.pumpAndSettle();
      expect(await _order(null), ['Emma', 'Dune', 'Ulysses']);
      expect(_spoken, contains('Moved Emma to position 1 of 3'));
      // Still the same row, now first, and it still offers the actions.
      expect(
        _customActions(tester, bookRowFinder('Emma')),
        isNot(contains(moveUpText)),
      );
      handle.dispose();
    });

    testWidgets('folders can be moved too', (tester) async {
      await testLibrary.addFolder('Sci-fi');
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);
      await _openMenu(tester, 'Sci-fi');
      await _tapEntry(tester, rowMoveDownKey);
      expect(await _order(null), ['Dune', 'Sci-fi']);
    });

    testWidgets('not in manual order: a hint replaces the actions', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _seed3();
      await pumpGolpoApp(tester);
      await _container(tester)
          .read(librarySortProvider.notifier)
          .choose(LibrarySort.title);
      await tester.pumpAndSettle();

      expect(find.byKey(rowDragHandleKey), findsNothing);
      expect(_customActions(tester, bookRowFinder('Emma')), {
        moveToText,
        selectText,
      });
      await _openMenu(tester, 'Emma');
      expect(find.text(reorderHintText), findsOneWidget);
      expect(find.byKey(rowMoveUpKey), findsNothing);
      expect(find.text(moveToText), findsOneWidget);
      handle.dispose();
    });
  });

  group('reorder by drag', () {
    testWidgets('dragging a handle stores the new order', (tester) async {
      _listen(tester);
      await _seed3();
      await pumpGolpoApp(tester);
      expect(find.byKey(rowDragHandleKey), findsNWidgets(3));

      final handle = find.descendant(
        of: find.ancestor(
          of: bookRowFinder('Emma'),
          matching: find.byType(RowWithActions),
        ),
        matching: find.byKey(rowDragHandleKey),
      );
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 100));
      // Into the gap before Dune's tile, in the same line, to the left.
      final from = tester.getCenter(handle);
      final target = gapBefore(tester, 'Dune');
      for (var i = 1; i <= 8; i++) {
        await gesture.moveTo(Offset.lerp(from, target, i / 8)!);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(await _order(null), ['Emma', 'Dune', 'Ulysses']);
      expect(_spoken, contains('Moved Emma to position 1 of 3'));
    });

    testWidgets('dragging near the lower edge scrolls the shelf', (
      tester,
    ) async {
      await testLibrary.addBooks(40);
      await pumpGolpoApp(tester);
      final scrollable = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(libraryListKey),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(scrollable.position.pixels, 0);
      final handle = find.byKey(rowDragHandleKey).first;
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 100));
      final bottom =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      await gesture.moveTo(Offset(100, bottom - 20));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveBy(const Offset(0, 1));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(scrollable.position.pixels, greaterThan(100));
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('the handle is a 44 point target', (tester) async {
      await _seed3();
      await pumpGolpoApp(tester);
      final size = tester.getSize(find.byKey(rowDragHandleKey).first);
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
    });
  });

  group('move to a folder', () {
    testWidgets('the picker lists the tree and marks the current place', (
      tester,
    ) async {
      final scifi = await testLibrary.addFolder('Sci-fi');
      await testLibrary.addFolder('Classics', parentId: scifi.id);
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);
      await _openMenu(tester, 'Dune');
      await _tapEntry(tester, rowMoveToKey);

      expect(find.byKey(moveSheetKey), findsOneWidget);
      expect(find.byKey(moveRootTargetKey), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(moveSheetKey),
          matching: find.text(libraryRootText),
        ),
        findsOneWidget,
      );
      expect(find.text(currentLocationText), findsOneWidget);
      expect(find.byKey(moveTargetKey(scifi.id)), findsOneWidget);
      expect(find.text('Classics'), findsOneWidget);
      // The current place cannot be picked.
      await tester.tap(find.byKey(moveRootTargetKey));
      await tester.pumpAndSettle();
      expect(find.byKey(moveSheetKey), findsOneWidget);
    });

    testWidgets('picking a folder moves the book and confirms', (tester) async {
      final scifi = await testLibrary.addFolder('Sci-fi');
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);
      await _openMenu(tester, 'Dune');
      await _tapEntry(tester, rowMoveToKey);
      await tester.tap(find.byKey(moveTargetKey(scifi.id)));
      await tester.pumpAndSettle();

      expect(bookRowFinder('Dune'), findsNothing);
      expect(await _order(scifi.id), ['Dune']);
      expect(find.text('Moved "Dune" to "Sci-fi"'), findsOneWidget);
    });

    testWidgets('a folder cannot go into itself or its descendants', (
      tester,
    ) async {
      final scifi = await testLibrary.addFolder('Sci-fi');
      final classics = await testLibrary.addFolder(
        'Classics',
        parentId: scifi.id,
      );
      await pumpGolpoApp(tester);
      await _openMenu(tester, 'Sci-fi');
      await _tapEntry(tester, rowMoveToKey);

      expect(find.text(targetIsItselfText), findsOneWidget);
      expect(find.text(targetInsideItselfText), findsOneWidget);
      await tester.tap(find.byKey(moveTargetKey(classics.id)));
      await tester.pumpAndSettle();
      expect(find.byKey(moveSheetKey), findsOneWidget);
      expect(await _order(null), ['Sci-fi']);
    });

    testWidgets('a name clash is refused with a message and nothing moves', (
      tester,
    ) async {
      final scifi = await testLibrary.addFolder('Sci-fi');
      await testLibrary.addFolder('Classics', parentId: scifi.id);
      await testLibrary.addFolder('Classics');
      await pumpGolpoApp(tester);
      await _openMenu(tester, 'Classics');
      await _tapEntry(tester, rowMoveToKey);
      await tester.tap(find.byKey(moveTargetKey(scifi.id)));
      await tester.pumpAndSettle();

      expect(find.byKey(organizeFailureKey), findsOneWidget);
      expect(find.text(moveNameConflictText('Classics')), findsOneWidget);
      expect(await _order(null), ['Sci-fi', 'Classics']);
      expect(await _order(scifi.id), ['Classics']);
    });

    testWidgets('a book that vanished is reported, the list stays whole', (
      tester,
    ) async {
      final scifi = await testLibrary.addFolder('Sci-fi');
      final dune = await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);
      await _openMenu(tester, 'Dune');
      await _tapEntry(tester, rowMoveToKey);
      await testLibrary.repository.delete(dune.id);
      await tester.tap(find.byKey(moveTargetKey(scifi.id)));
      await tester.pumpAndSettle();

      expect(find.text(moveMissingText), findsOneWidget);
      expect(await _order(scifi.id), isEmpty);
    });

    testWidgets('Move to from the screen reader action opens the picker', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await testLibrary.addFolder('Sci-fi');
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);
      _perform(tester, bookRowFinder('Dune'), moveToText);
      await tester.pumpAndSettle();
      expect(find.byKey(moveSheetKey), findsOneWidget);
      handle.dispose();
    });

    testWidgets('targets are 44 points tall and the sheet holds at 200%', (
      tester,
    ) async {
      useDevice(tester, phone, textScale: 2);
      final scifi = await testLibrary.addFolder('Sci-fi');
      await testLibrary.addFolder('Classics', parentId: scifi.id);
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);
      await _openMenu(tester, 'Dune');
      await _tapEntry(tester, rowMoveToKey);

      for (final key in [moveRootTargetKey, moveTargetKey(scifi.id)]) {
        expect(
          tester.getSize(find.byKey(key)).height,
          greaterThanOrEqualTo(44),
        );
      }
      expect(
        tester.getSize(find.byKey(moveCancelKey)).height,
        greaterThanOrEqualTo(44),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('layout', () {
    testWidgets('in columns there is a handle too, and the actions remain', (
      tester,
    ) async {
      useDevice(tester, phone, landscape: true);
      await _seed3();
      await pumpGolpoApp(tester);
      expect(find.byKey(rowDragHandleKey), findsNWidgets(3));
      await _openMenu(tester, 'Emma');
      expect(_enabled(tester, rowMoveUpKey), isTrue);
    });

    testWidgets('rows with a handle hold at 200% text', (tester) async {
      useDevice(tester, phone, textScale: 2);
      await _seed3();
      await pumpGolpoApp(tester);
      expect(find.byKey(rowDragHandleKey), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('golden: a list in manual order with handles', (tester) async {
      await _seed3();
      await pumpGolpoApp(tester);
      await expectLater(
        find.byType(GolpoApp),
        matchesGoldenFile('goldens/library_manual_order.png'),
      );
    }, tags: ['golden']);
  });
}
