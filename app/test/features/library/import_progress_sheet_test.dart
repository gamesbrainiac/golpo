import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/import/import_progress_sheet.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/import_harness.dart';
import '../../support/shell_harness.dart';

const _names = [
  'chapter-1.mp3',
  'chapter-2.mp3',
  'chapter-3.mp3',
  'chapter-4.mp3',
  'chapter-5.mp3',
];

/// A running app with five files being imported by a held importer.
class _Run {
  _Run(this.tester, this.importer, this.lifecycle);

  final WidgetTester tester;
  final HeldImporter importer;
  final FakeLifecycleSource lifecycle;

  ImportFlowState get state => appContainer(tester).read(importFlowProvider);

  /// File [done] (zero-based) is [inner] copied, of five.
  Future<void> at(int done, {double inner = 0, String? name}) async {
    importer.advance(
      total: 5,
      completed: done,
      name: name ?? _names[done],
      inner: inner,
    );
    await tester.pump();
  }
}

Future<_Run> _start(WidgetTester tester) async {
  final rig = ImportTestRig();
  rig.picker.nextFiles = [for (final n in _names) ('untagged.mp3', n)];
  final importer = HeldImporter();
  final lifecycle = FakeLifecycleSource();
  await pumpGolpoApp(
    tester,
    storagePath: rig.storage.path,
    overrides: [...rig.overrides, importer.asOverride, lifecycle.asOverride],
  );
  await tester.tap(find.byKey(importAddButtonKey));
  await tester.pump();
  await tester.pump();
  // Not pumpAndSettle: the bar is indeterminate (animating) until the first
  // progress event.
  await tester.pump(const Duration(milliseconds: 500));
  return _Run(tester, importer, lifecycle);
}

Finder get _sheet => find.byKey(importSheetKey);
Finder get _strip => find.byKey(importProgressKey);
Finder get _cancel => find.byKey(importSheetCancelKey);
Finder get _hide => find.byKey(importSheetHideKey);

double? _barValue(WidgetTester tester) =>
    tester.widget<LinearProgressIndicator>(find.byKey(importSheetBarKey)).value;

String _fileLine(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(importSheetFileKey)).data!;

Future<void> _finish(_Run run, {int done = 5}) async {
  if (done == _names.length) {
    run.importer.finish(
      ImportSummary(
        imported: [
          for (final (i, n) in _names.indexed)
            ImportedBookEntry(bookId: n, title: n, requestIndex: i),
        ],
      ),
    );
  } else {
    run.importer.finishCancelled(_names, done: done);
  }
  await run.tester.pump();
  await run.tester.pump();
  await run.tester.pumpAndSettle();
}

void main() {
  testWidgets('the sheet opens when the import starts and follows progress', (
    tester,
  ) async {
    final run = await _start(tester);
    expect(_sheet, findsOneWidget);
    expect(_fileLine(tester), 'Getting ready…');
    expect(find.text('0 of 5 files done'), findsOneWidget);
    expect(_barValue(tester), isNull);
    expect(find.byType(BottomSheet), findsOneWidget);

    await run.at(0, inner: 0.5);
    expect(_fileLine(tester), 'chapter-1.mp3');
    expect(find.text('0 of 5 files done'), findsOneWidget);
    expect(_barValue(tester), closeTo(0.1, 1e-9));
    expect(find.text('10% · 2.0 MB of 4.0 MB'), findsOneWidget);

    await run.at(2);
    expect(_fileLine(tester), 'chapter-3.mp3');
    expect(find.text('2 of 5 files done'), findsOneWidget);
    expect(_barValue(tester), closeTo(0.4, 1e-9));
    expect(find.text('40% · 0 KB of 4.0 MB'), findsOneWidget);
  });

  testWidgets('the file name is shortened in the middle and is never a path', (
    tester,
  ) async {
    final run = await _start(tester);
    final long = '${'a' * 60}.m4b';
    await run.at(1, name: '/data/user/0/app/cache/$long');
    final shown = _fileLine(tester);
    expect(shown, contains('…'));
    expect(shown, endsWith('.m4b'));
    expect(shown.length, lessThanOrEqualTo(36));
    expect(shown, isNot(contains('/')));
  });

  testWidgets('hide keeps the import running; the strip reopens the sheet', (
    tester,
  ) async {
    final run = await _start(tester);
    await run.at(1, inner: 0.5);

    await tester.tap(_hide);
    await tester.pumpAndSettle();
    expect(_sheet, findsNothing);
    expect(_strip, findsOneWidget);
    expect(run.state.importing, isTrue);
    expect(run.importer.token!.isCancelled, isFalse);
    expect(find.text('Importing… 30%'), findsOneWidget);

    // Still progressing behind the hidden sheet; the listener keeps using the
    // app (the header button is there, disabled).
    await run.at(3);
    expect(find.text('Importing… 60%'), findsOneWidget);

    await tester.tap(_strip);
    await tester.pumpAndSettle();
    expect(_sheet, findsOneWidget);
    expect(_barValue(tester), closeTo(0.6, 1e-9));

    // A swipe down hides it as well, without cancelling.
    await tester.drag(find.byType(BottomSheet), const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(_sheet, findsNothing);
    expect(run.state.importing, isTrue);
    expect(run.importer.token!.isCancelled, isFalse);

    // Tapping the strip twice quickly stacks nothing.
    await tester.tap(_strip);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(_sheet, findsOneWidget);
  });

  testWidgets('cancel during a file: Cancelling shows until the summary', (
    tester,
  ) async {
    final run = await _start(tester);
    await run.at(2, inner: 0.4);

    await tester.tap(_cancel);
    await tester.pump();
    expect(run.importer.token!.isCancelled, isTrue);
    expect(run.state.cancelling, isTrue);
    // The status line, the disabled button and the strip behind the sheet.
    expect(find.text('Cancelling…'), findsNWidgets(3));
    expect(tester.widget<FilledButton>(_cancel).onPressed, isNull);

    // Idempotent: more cancels change nothing.
    final notifier = appContainer(tester).read(importFlowProvider.notifier)
      ..cancel()
      ..cancel();
    expect(notifier, isNotNull);
    expect(run.state.cancelling, isTrue);

    // Closing the sheet while cancelling is safe, the strip says so.
    await tester.tap(_hide);
    await tester.pumpAndSettle();
    expect(_strip, findsOneWidget);
    expect(find.text('Cancelling…'), findsOneWidget);
    expect(run.state.importing, isTrue);

    await _finish(run, done: 2);
    expect(run.state.phase, ImportPhase.idle);
    expect(_strip, findsNothing);
    expect(_sheet, findsNothing);
    expect(
      find.text(
        '2 books imported, 3 files not imported because the import was '
        'cancelled',
      ),
      findsOneWidget,
    );
    expect(run.state.report!.id, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancel between files keeps the finished books in the summary', (
    tester,
  ) async {
    final run = await _start(tester);
    await run.at(3);
    await tester.tap(_cancel);
    await tester.pump();
    await _finish(run, done: 3);
    expect(
      find.text(
        '3 books imported, 2 files not imported because the import was '
        'cancelled',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the sheet closes by itself when the import finishes', (
    tester,
  ) async {
    final run = await _start(tester);
    await run.at(4, inner: 0.9);
    await _finish(run);
    expect(_sheet, findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('5 books imported'), findsOneWidget);
    expect(
      tester.widget<IconButton>(find.byKey(importAddButtonKey)).onPressed,
      isNotNull,
    );
  });

  group('background', () {
    testWidgets('still running on return: the true progress is shown', (
      tester,
    ) async {
      final run = await _start(tester);
      await run.at(1);

      run.lifecycle.go(AppLifecycleState.paused);
      await tester.pump();
      await run.at(2, inner: 0.5);
      await run.at(3);
      run.lifecycle.go(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(run.state.importing, isTrue);
      expect(_sheet, findsOneWidget);
      expect(_fileLine(tester), 'chapter-4.mp3');
      expect(find.text('3 of 5 files done'), findsOneWidget);
      expect(run.importer.importCalls, 1);
      expect(run.importer.lastPaths, hasLength(5));
    });

    testWidgets('hidden sheet: the strip shows the state on return', (
      tester,
    ) async {
      final run = await _start(tester);
      await run.at(0);
      await tester.tap(_hide);
      await tester.pumpAndSettle();
      run.lifecycle.go(AppLifecycleState.paused);
      await run.at(2);
      run.lifecycle.go(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(_sheet, findsNothing);
      expect(find.text('Importing… 40%'), findsOneWidget);
    });

    testWidgets('finished in the background: the summary shows once', (
      tester,
    ) async {
      final run = await _start(tester);
      await run.at(2);
      run.lifecycle.go(AppLifecycleState.paused);
      await tester.pump();
      await _finish(run);
      run.lifecycle.go(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      run.lifecycle.go(AppLifecycleState.paused);
      run.lifecycle.go(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(run.state.importing, isFalse);
      expect(_sheet, findsNothing);
      expect(find.text('5 books imported'), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(run.state.report!.id, 1);
    });

    testWidgets('the real binding drives the same state', (tester) async {
      final rig = ImportTestRig();
      rig.picker.nextFiles = [('untagged.mp3', 'a.mp3')];
      final importer = HeldImporter();
      await pumpGolpoApp(
        tester,
        storagePath: rig.storage.path,
        overrides: [...rig.overrides, importer.asOverride],
      );
      final captured = captureAnnouncements(tester);
      await tester.tap(find.byKey(importAddButtonKey));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      importer.advance(total: 1, completed: 0, name: 'a.mp3', inner: 0.6);
      await tester.pump();
      expect(captured, ['Getting ready to import']);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(captured.last, 'Importing, 60 percent complete');
    });
  });

  group('announcements', () {
    testWidgets('start, quarters, cancel: a handful, never per chunk', (
      tester,
    ) async {
      final said = captureAnnouncements(tester);
      final run = await _start(tester);
      const ready = 'Getting ready to import';
      expect(said, [ready]);

      // The first file starting says what the import is, once; hundreds of
      // chunk-sized ticks inside the first fifth say nothing more.
      for (var i = 1; i <= 100; i++) {
        await run.at(0, inner: i / 500);
      }
      expect(said, [ready, 'Importing 5 files']);

      await run.at(1, inner: 0.5);
      await run.at(2);
      for (var i = 0; i < 50; i++) {
        await run.at(2, inner: i / 1000);
      }
      expect(said, [ready, 'Importing 5 files', '30 percent complete']);
      // The next quarter is announced once, however many ticks follow.
      await run.at(2, inner: 0.9);
      await run.at(3);
      expect(said, [...said.take(3), '58 percent complete']);
      await run.at(3, inner: 0.75);
      expect(said.last, '75 percent complete');
      expect(said, hasLength(5));

      await tester.tap(_cancel);
      await tester.pump();
      await tester.tap(_cancel, warnIfMissed: false);
      expect(said.last, 'Cancelling import');
      expect(said.where((s) => s == 'Cancelling import'), hasLength(1));
      // No progress is spoken while cancelling.
      await run.at(4);
      expect(said.last, 'Cancelling import');

      await _finish(run, done: 4);
      // The final sentence is the summary dialog's, spoken once.
      const sentence =
          '4 books imported, 1 file not imported because the import was '
          'cancelled';
      expect(find.text(sentence), findsOneWidget);
      expect(said, hasLength(7));
      expect(said.last, sentence);
    });

    testWidgets('a second import announces again from the start', (
      tester,
    ) async {
      final said = captureAnnouncements(tester);
      final run = await _start(tester);
      await _finish(run);
      expect(said, ['Getting ready to import']);
    });
  });

  group('semantics and focus', () {
    testWidgets('the bar exposes the percent, the title is a header', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final run = await _start(tester);
      await run.at(2);
      final bar = tester.getSemantics(find.byKey(importSheetBarKey));
      expect(bar.label, '40 percent complete');
      expect(bar.value, '40');
      await run.at(3, inner: 0.5);
      final later = tester.getSemantics(find.byKey(importSheetBarKey));
      expect(later.label, '70 percent complete');
      expect(later.value, '70');
      final title = tester.getSemantics(find.text('Importing books'));
      expect(title.flagsCollection.isHeader, isTrue);
      expect(tester.getSize(_cancel).height, greaterThanOrEqualTo(44));
      expect(tester.getSize(_hide).height, greaterThanOrEqualTo(44));
      handle.dispose();
    });

    testWidgets('focus goes to the title, then back to the strip', (
      tester,
    ) async {
      final run = await _start(tester);
      await run.at(0);
      Finder titleFocus() => find.byWidgetPredicate(
        (w) => w is Focus && w.focusNode?.debugLabel == 'import sheet title',
      );
      expect(tester.widget<Focus>(titleFocus()).focusNode!.hasFocus, isTrue);

      Finder stripInk() =>
          find.descendant(of: _strip, matching: find.byType(InkWell));
      await tester.tap(_hide);
      await tester.pumpAndSettle();
      expect(tester.widget<InkWell>(stripInk()).focusNode!.hasFocus, isTrue);

      await tester.tap(_strip);
      await tester.pumpAndSettle();
      expect(tester.widget<Focus>(titleFocus()).focusNode!.hasFocus, isTrue);
    });

    testWidgets('the strip is a button that opens the sheet', (tester) async {
      final handle = tester.ensureSemantics();
      final run = await _start(tester);
      await run.at(2);
      await tester.tap(_hide);
      await tester.pumpAndSettle();
      final node = tester.getSemantics(_strip);
      expect(node.label, 'Importing, 40 percent complete');
      expect(node.hint, 'Show import progress');
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.flagsCollection.isLiveRegion, isFalse);
      handle.dispose();
    });
  });

  group('layouts at 200% text', () {
    for (final (name, model, landscape, sheetKind) in [
      ('phone portrait', phone, false, 'bottom'),
      ('phone landscape', phone, true, 'card'),
      ('tablet landscape', tablet, true, 'card'),
    ]) {
      testWidgets(name, (tester) async {
        useDevice(tester, model, landscape: landscape, textScale: 2);
        final run = await _start(tester);
        await run.at(
          2,
          inner: 0.4,
          name: 'very long chapter title ' * 4 + '.m4b',
        );
        expect(tester.takeException(), isNull);
        expect(_sheet, findsOneWidget);
        expect(
          find.byType(BottomSheet),
          sheetKind == 'bottom' ? findsOneWidget : findsNothing,
        );
        final window = tester.view.physicalSize;
        for (final button in [_cancel, _hide]) {
          final rect = tester.getRect(button);
          expect(rect.height, greaterThanOrEqualTo(44));
          expect(rect.bottom, lessThanOrEqualTo(window.height));
          expect(rect.right, lessThanOrEqualTo(window.width));
        }
        if (sheetKind == 'card') {
          expect(
            tester.getSize(_sheet).width,
            lessThanOrEqualTo(importSheetMaxWidth),
          );
        }

        await tester.tap(_cancel);
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.tap(_hide);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(_strip, findsOneWidget);
        await _finish(run, done: 2);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
