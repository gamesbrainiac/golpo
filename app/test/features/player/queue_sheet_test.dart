// Goldens are regenerated from the `app/` directory with:
//   fvm flutter test --update-goldens --tags golden \
//     test/features/player/queue_sheet_test.dart
@Tags(['player-ui'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/queue_sheet.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/player_ui_harness.dart';
import '../../support/queue_harness.dart';
import '../../theme/font_loader.dart';

Future<List<LibraryBook>> _three(WidgetTester tester) async {
  final books = await queueBooks(tester, ['Emma', 'Persuasion', 'Ulysses']);
  await openQueueSheet(tester);
  return books;
}

Future<void> _choose(WidgetTester tester, String id, Key entry) async {
  await tester.tap(find.byKey(queueRowActionsKey(id)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(entry));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('the sheet lists the queue in order', (tester) async {
    final books = await _three(tester);
    final rows = [
      for (final b in books)
        tester.getTopLeft(find.byKey(queueRowKey(b.id))).dy,
    ];
    expect(rows, orderedEquals([...rows]..sort()));
    expect(find.text('Emma'), findsOneWidget);
  });

  testWidgets('Move up and Move down reorder; ends are disabled', (
    tester,
  ) async {
    final books = await _three(tester);
    final engine = appEngine(tester);
    await _choose(tester, books[1].id, queueMoveUpKey);
    expect(engine.queue.ids, [books[1].id, books[0].id, books[2].id]);
    // At the head already: Move up is disabled.
    await tester.tap(find.byKey(queueRowActionsKey(books[1].id)));
    await tester.pumpAndSettle();
    expect(
      tester.widget<PopupMenuItem<void>>(find.byKey(queueMoveUpKey)).enabled,
      isFalse,
    );
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    await _choose(tester, books[0].id, queueMoveDownKey);
    expect(engine.queue.ids, [books[1].id, books[2].id, books[0].id]);
    await tester.tap(find.byKey(queueRowActionsKey(books[0].id)));
    await tester.pumpAndSettle();
    final down = tester.widget<PopupMenuItem<void>>(
      find.byKey(queueMoveDownKey),
    );
    expect(down.enabled, isFalse);
  });

  testWidgets('Remove takes one book out', (tester) async {
    final books = await _three(tester);
    await _choose(tester, books[0].id, queueRemoveKey);
    expect(appEngine(tester).queue.ids, [books[1].id, books[2].id]);
  });

  testWidgets('the player adds its own book to the queue', (tester) async {
    await queueBooks(tester, []);
    await openQueueSheet(tester);
    expect(find.byKey(queueEmptyKey), findsOneWidget);
    await tester.tap(find.byKey(queueAddCurrentKey));
    await tester.pumpAndSettle();
    expect(appEngine(tester).queue.ids, hasLength(1));
    expect(find.byKey(queueAddCurrentKey), findsNothing);
  });

  testWidgets('Clear names the count; Cancel keeps the queue', (tester) async {
    await _three(tester);
    await tester.tap(find.byKey(queueClearKey));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'This removes 3 books from the queue. '
        'The books stay in your library.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(queueClearCancelKey));
    await tester.pumpAndSettle();
    expect(appEngine(tester).queue.ids, hasLength(3));
    await tester.tap(find.byKey(queueClearKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(queueClearConfirmKey));
    await tester.pumpAndSettle();
    expect(appEngine(tester).queue.isEmpty, isTrue);
  });

  testWidgets('the player control and sheet targets are 48 points', (
    tester,
  ) async {
    final books = await _three(tester);
    for (final key in [
      playerQueueKey,
      queueClearKey,
      queueRowActionsKey(books[0].id),
    ]) {
      final size = tester.getSize(find.byKey(key));
      expect(size.width, greaterThanOrEqualTo(48), reason: '$key');
      expect(size.height, greaterThanOrEqualTo(48), reason: '$key');
    }
  });

  testWidgets('a row reads as one node with its position and actions', (
    tester,
  ) async {
    ensureScreenReader(tester);
    final books = await _three(tester);
    final data = nodeOf(tester, queueRowKey(books[1].id)).getSemanticsData();
    expect(data.label, 'Persuasion, position 2 of 3');
    final labels = [
      for (final id in data.customSemanticsActionIds!)
        CustomSemanticsAction.getAction(id)!.label,
    ];
    expect(
      labels,
      unorderedEquals(['Move up', 'Move down', 'Remove from queue']),
    );
    releaseScreenReader();
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('no overflow at ${scale}x text on a phone', (tester) async {
      useDevice(tester, phone, textScale: scale);
      await _three(tester);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(queueClearKey));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('landscape tablet has no overflow', (tester) async {
    useDevice(tester, tablet, landscape: true);
    await _three(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('queue sheet, light theme', tags: ['golden'], (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await _three(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/queue_sheet_light.png'),
    );
  });

  testWidgets('queue sheet at 200% text', tags: ['golden'], (tester) async {
    useDevice(tester, phone, textScale: 2);
    await _three(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/queue_sheet_text_200.png'),
    );
  });

  testWidgets('queue sheet empty', tags: ['golden'], (tester) async {
    await queueBooks(tester, []);
    await openQueueSheet(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/queue_sheet_empty.png'),
    );
  });
}
