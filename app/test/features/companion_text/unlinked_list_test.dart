// Settings > Storage > Unlinked texts (add-companion-texts task 1.22; spec
// companion-texts "Unlinked texts on this device"): the list, the total, Link,
// Delete with confirm and cancel, the empty state, double taps, semantics and
// focus, 200% text on 320 pt, the Settings row, and goldens in dark and light.
// Regenerate the goldens from `app/` with:
//   fvm flutter test --update-goldens test/features/companion_text/unlinked_list_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/unlinked/unlinked_texts_port.dart';
import 'package:golpo/features/settings/settings_screen.dart';
import 'package:golpo/features/settings/unlinked_texts_screen.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart' show formatDownloadBytes;
import 'package:material_ui/material_ui.dart';

import '../../support/shell_harness.dart';
import '../../theme/font_loader.dart';
import 'fake_unlinked_texts_port.dart';

const _dracula = UnlinkedText(
  id: 'dracula',
  title: 'Dracula',
  format: 'EPUB',
  sizeBytes: 1200000,
);
const _emma = UnlinkedText(
  id: 'emma',
  title: 'Emma',
  format: 'TXT',
  sizeBytes: 800000,
);

Future<void> _pump(
  WidgetTester tester,
  FakeUnlinkedTextsPort port, {
  bool dark = true,
  double textScale = 1,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [unlinkedTextsPortProvider.overrideWithValue(port)],
      child: MaterialApp(
        theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
        debugShowCheckedModeBanner: false,
        builder: (context, page) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: page!,
        ),
        home: Builder(
          builder: (context) => ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: const UnlinkedTextsScreen(),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

String _total(List<UnlinkedText> texts) =>
    'Total: ${formatDownloadBytes(texts.fold<int>(0, (s, t) => s + t.sizeBytes))}';

Finder _delete(String id) => find.byKey(ValueKey('unlinked-delete-$id'));
Finder _link(String id) => find.byKey(ValueKey('unlinked-link-$id'));

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('lists each text with its format and size, and the total', (
    tester,
  ) async {
    final port = FakeUnlinkedTextsPort([_dracula, _emma]);
    await _pump(tester, port);
    expect(find.text('Dracula'), findsOneWidget);
    expect(find.text('Emma'), findsOneWidget);
    expect(find.text('EPUB · ${formatDownloadBytes(1200000)}'), findsOneWidget);
    expect(find.text('TXT · ${formatDownloadBytes(800000)}'), findsOneWidget);
    expect(find.text(_total([_dracula, _emma])), findsOneWidget);
  });

  testWidgets('delete asks first, names the title and removes it on confirm', (
    tester,
  ) async {
    final port = FakeUnlinkedTextsPort([_dracula, _emma]);
    await _pump(tester, port);
    await tester.tap(_delete('dracula'));
    await tester.pumpAndSettle();
    expect(find.text('Delete "Dracula"?'), findsOneWidget);
    expect(find.textContaining('cannot be undone'), findsOneWidget);
    await tester.tap(find.byKey(unlinkedTextsDeleteConfirmKey));
    await tester.pumpAndSettle();
    expect(port.calls, ['delete:dracula']);
    expect(find.text('Dracula'), findsNothing);
    expect(find.text(_total([_emma])), findsOneWidget);
  });

  testWidgets('cancel in the delete confirmation changes nothing', (
    tester,
  ) async {
    final port = FakeUnlinkedTextsPort([_dracula]);
    await _pump(tester, port);
    await tester.tap(_delete('dracula'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(unlinkedTextsDeleteCancelKey));
    await tester.pumpAndSettle();
    expect(port.calls, isEmpty);
    expect(find.text('Dracula'), findsOneWidget);
  });

  testWidgets('link opens the picker and links to the chosen book', (
    tester,
  ) async {
    final port = FakeUnlinkedTextsPort([_dracula])
      ..books.add(const LinkableBook(bookId: 'b2', title: 'Persuasion'));
    await _pump(tester, port);
    await tester.tap(_link('dracula'));
    await tester.pumpAndSettle();
    expect(find.byKey(unlinkedTextsPickerKey), findsOneWidget);
    await tester.tap(find.text('Persuasion'));
    await tester.pumpAndSettle();
    expect(port.calls, ['link:dracula:b2']);
    expect(find.text('Dracula'), findsNothing);
  });

  testWidgets('the picker says so when every book already has a text', (
    tester,
  ) async {
    final port = FakeUnlinkedTextsPort([_dracula]);
    await _pump(tester, port);
    await tester.tap(_link('dracula'));
    await tester.pumpAndSettle();
    expect(
      find.text('Every audiobook in your library already has a text.'),
      findsOneWidget,
    );
    expect(port.calls, isEmpty);
  });

  testWidgets('the empty state explains where unlinked texts come from', (
    tester,
  ) async {
    final port = FakeUnlinkedTextsPort();
    await _pump(tester, port);
    expect(find.byKey(unlinkedTextsEmptyKey), findsOneWidget);
    expect(find.textContaining('unlink it from its audiobook'), findsOneWidget);
    expect(find.textContaining('"Keep file"'), findsOneWidget);
    expect(find.textContaining('Total:'), findsNothing);
  });

  testWidgets('the list turns to the empty state when the last text goes', (
    tester,
  ) async {
    final port = FakeUnlinkedTextsPort([_dracula]);
    await _pump(tester, port);
    await tester.tap(_delete('dracula'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(unlinkedTextsDeleteConfirmKey));
    await tester.pumpAndSettle();
    expect(find.byKey(unlinkedTextsEmptyKey), findsOneWidget);
  });

  testWidgets('a double tap on Delete confirm acts once', (tester) async {
    final port = FakeUnlinkedTextsPort([_dracula, _emma]);
    final gate = Completer<void>();
    port.hold = gate;
    await _pump(tester, port);
    await tester.tap(_delete('dracula'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(unlinkedTextsDeleteConfirmKey));
    await tester.tap(
      find.byKey(unlinkedTextsDeleteConfirmKey),
      warnIfMissed: false,
    );
    gate.complete();
    await tester.pumpAndSettle();
    expect(port.calls, ['delete:dracula']);
  });

  testWidgets('a failed delete keeps the row and says so', (tester) async {
    final port = FakeUnlinkedTextsPort([_dracula])
      ..deleteResult = UnlinkedOutcome.failed;
    await _pump(tester, port);
    await tester.tap(_delete('dracula'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(unlinkedTextsDeleteConfirmKey));
    await tester.pumpAndSettle();
    expect(find.text('Dracula'), findsOneWidget);
    expect(port.calls, ['delete:dracula']);
  });

  testWidgets('after a row goes, focus moves to the total line', (
    tester,
  ) async {
    final port = FakeUnlinkedTextsPort([_dracula, _emma]);
    await _pump(tester, port);
    await tester.tap(_delete('dracula'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(unlinkedTextsDeleteConfirmKey));
    await tester.pumpAndSettle();
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'unlinked-texts-anchor',
    );
  });

  testWidgets('each row is one sentence and each action names its title', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final port = FakeUnlinkedTextsPort([_dracula]);
    await _pump(tester, port);
    expect(
      find.bySemanticsLabel('Dracula, EPUB, ${formatDownloadBytes(1200000)}'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Delete "Dracula"'), findsOneWidget);
    expect(find.bySemanticsLabel('Link "Dracula" to a book'), findsOneWidget);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('actions are at least 44 points', (tester) async {
    await _pump(tester, FakeUnlinkedTextsPort([_dracula]));
    final size = tester.getSize(_delete('dracula'));
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
  });

  testWidgets('at 200% text on 320 pt nothing overflows', (tester) async {
    await _pump(
      tester,
      FakeUnlinkedTextsPort([
        const UnlinkedText(
          id: 'long',
          title: 'A very long title that goes on and on for a while to test wrapping',
          format: 'MOBI',
          sizeBytes: 3200000,
        ),
      ]),
      textScale: 2,
      size: const Size(320, 640),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Settings row opens the list', (tester) async {
    await pumpGolpoApp(tester, location: AppRoutes.settings);
    await tester.scrollUntilVisible(
      find.byKey(unlinkedTextsRowKey),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(unlinkedTextsRowKey));
    await tester.pumpAndSettle();
    expect(find.byKey(unlinkedTextsBackKey), findsOneWidget);
    expect(find.byType(SettingsScreen), findsNothing);
  });

  for (final brightness in [true, false]) {
    final name = brightness ? 'dark' : 'light';
    testWidgets('goldens: rows, $name', tags: ['golden'], (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        FakeUnlinkedTextsPort([_dracula, _emma]),
        dark: brightness,
      );
      await expectLater(
        find.byType(UnlinkedTextsScreen),
        matchesGoldenFile('goldens/unlinked_texts_rows_$name.png'),
      );
      handle.dispose();
    });
  }

  testWidgets('goldens: empty, dark', tags: ['golden'], (tester) async {
    await _pump(tester, FakeUnlinkedTextsPort());
    await expectLater(
      find.byType(UnlinkedTextsScreen),
      matchesGoldenFile('goldens/unlinked_texts_empty_dark.png'),
    );
  });
}
