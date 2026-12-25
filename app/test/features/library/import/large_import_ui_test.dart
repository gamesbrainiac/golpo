@Timeout(Duration(seconds: 30))
library;

// LIB-215: the UI while a 3 GB file is being imported. The app is real; the
// import is a scripted one (a held importer) that reports a 3 GiB file the
// way the pipeline does, because a real 3 GB copy is neither wanted on the
// test machine's disk nor part of what the UI is accountable for: the
// pipeline's own handling of 3 GiB (chunks, bounded buffers, cancel within a
// chunk, progress past 2^31, the event loop of the main isolate staying free
// while a real isolate copies) is tested in
// `packages/golpo_core/test/library/large_import_test.dart`.
//
// Runs inside `make check` as part of `flutter test` (app/test/features/
// library/import). Fake time: nothing here waits on the clock, every check
// is "within the next frame".
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/import/import_progress_sheet.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo/features/library/library_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/import_harness.dart';
import '../../../support/library_harness.dart';
import '../../../support/shell_harness.dart';

const _gib = 1024 * 1024 * 1024;
const _threeGib = 3 * _gib;

class _Run {
  _Run(this.tester, this.importer);

  final WidgetTester tester;
  final HeldImporter importer;

  ImportFlowState get state => appContainer(tester).read(importFlowProvider);

  /// The one file is [copied] bytes into [total].
  Future<void> at(int copied, {int total = _threeGib}) async {
    importer.advance(
      total: 1,
      completed: 0,
      name: 'story.m4b',
      inner: copied / total,
      fileBytes: total,
    );
    // One frame of the app's time: the update must show by then.
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<_Run> _start(WidgetTester tester) async {
  final rig = ImportTestRig();
  rig.picker.nextFiles = [('untagged.mp3', 'story.m4b')];
  final importer = HeldImporter();
  await pumpGolpoApp(
    tester,
    storagePath: rig.storage.path,
    overrides: [
      ...rig.overrides,
      importer.asOverride,
      FakeLifecycleSource().asOverride,
    ],
  );
  await tester.tap(find.byKey(importAddButtonKey));
  await tester.pump();
  await tester.pump();
  // Not pumpAndSettle: the bar is indeterminate (animating) until the first
  // progress event.
  await tester.pump(const Duration(milliseconds: 500));
  return _Run(tester, importer);
}

Finder get _bar => find.byKey(importSheetBarKey);
Finder get _cancel => find.byKey(importSheetCancelKey);

double? _barValue(WidgetTester tester) =>
    tester.widget<LinearProgressIndicator>(_bar).value;

/// Every text inside the progress sheet.
List<String> _sheetTexts(WidgetTester tester) => [
  for (final t in tester.widgetList<Text>(
    find.descendant(
      of: find.byKey(importSheetKey),
      matching: find.byType(Text),
    ),
  ))
    ?t.data,
];

/// No text of the sheet is negative, wrapped, not-a-number or cut off.
void _expectSensibleTexts(WidgetTester tester) {
  expect(tester.takeException(), isNull, reason: 'layout overflow');
  for (final text in _sheetTexts(tester)) {
    expect(text, isNot(contains('-')), reason: text);
    expect(text, isNot(contains('NaN')), reason: text);
    expect(text, isNot(contains('Infinity')), reason: text);
  }
}

void main() {
  testWidgets(
    'the sheet shows 3 GB totals and follows every update in the next '
    'frame',
    (tester) async {
      final run = await _start(tester);

      var previous = -1.0;
      for (var step = 0; step <= 20; step++) {
        final copied = _threeGib * step ~/ 20;
        await run.at(copied);
        final value = _barValue(tester)!;
        expect(value, closeTo(step / 20, 1e-6), reason: 'step $step');
        expect(value, greaterThan(previous), reason: 'the bar moved');
        previous = value;
        expect(
          find.textContaining('of 3.0 GB'),
          findsOneWidget,
          reason: 'step $step',
        );
        _expectSensibleTexts(tester);
      }
      expect(find.text('100% · 3.0 GB of 3.0 GB'), findsOneWidget);
    },
  );

  testWidgets('sizes either side of 2 GiB and 4 GiB are not wrapped', (
    tester,
  ) async {
    final run = await _start(tester);
    for (final (copied, total, shown) in [
      (_gib, 2 * _gib - 1, '1.0 GB of 2.0 GB'),
      (2 * _gib - 1, 2 * _gib - 1, '2.0 GB of 2.0 GB'),
      (2 * _gib, 2 * _gib + 1, '2.0 GB of 2.0 GB'),
      (2 * _gib + 1, 2 * _gib + 1, '2.0 GB of 2.0 GB'),
      (3 * _gib ~/ 2, 3 * _gib, '1.5 GB of 3.0 GB'),
      (4 * _gib, 4 * _gib + 1, '4.0 GB of 4.0 GB'),
      (_threeGib + 1, _threeGib + 1, '3.0 GB of 3.0 GB'),
    ]) {
      await run.at(copied, total: total);
      expect(
        find.textContaining(shown),
        findsOneWidget,
        reason: '$copied of $total',
      );
      final bar = _barValue(tester)!;
      expect(bar, inInclusiveRange(0, 1), reason: '$copied of $total');
      _expectSensibleTexts(tester);
    }
  });

  testWidgets('the totals fit at 200 percent text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final run = await _start(tester);
    await run.at(_threeGib ~/ 2);
    expect(find.text('50% · 1.5 GB of 3.0 GB'), findsOneWidget);
    _expectSensibleTexts(tester);
    expect(tester.getRect(_cancel).height, greaterThanOrEqualTo(44));
  });

  testWidgets('cancel at 3 GB answers in the frame it is tapped', (
    tester,
  ) async {
    final run = await _start(tester);
    await run.at(_threeGib ~/ 3);

    await tester.tap(_cancel);
    await tester.pump(const Duration(milliseconds: 16));
    expect(run.importer.token!.isCancelled, isTrue);
    expect(run.state.cancelling, isTrue);
    expect(find.text('Cancelling…'), findsWidgets);

    // The pipeline answers (the real one stops within a chunk, tested in the
    // core test) and the app returns to idle with nothing left on screen.
    run.importer.finishCancelled(['story.m4b'], done: 0);
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(run.state.phase, ImportPhase.idle);
    expect(find.byKey(importSheetKey), findsNothing);
    expect(find.byKey(importProgressKey), findsNothing);
  });

  testWidgets('the app stays usable and progress keeps arriving behind '
      'another tab', (tester) async {
    await testLibrary.addBooks(40);
    final run = await _start(tester);
    await run.at(_threeGib ~/ 10);
    await tester.tap(find.byKey(importSheetHideKey));
    await tester.pumpAndSettle();
    expect(find.text('Importing… 10%'), findsOneWidget);

    // Switch tabs while the import runs.
    await tester.tap(destinationLabel('Settings'));
    await tester.pumpAndSettle();
    expect(screenHeading('Settings'), findsOneWidget);
    expect(run.state.importing, isTrue);

    await run.at(_threeGib * 6 ~/ 10);
    await tester.tap(destinationLabel('Library'));
    await tester.pumpAndSettle();
    expect(find.byKey(libraryListKey), findsOneWidget);
    expect(find.text('Importing… 60%'), findsOneWidget);
    // The list scrolls while the import runs.
    final before = libraryScrollOffset(tester);
    await tester.drag(find.byKey(libraryListKey), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(libraryScrollOffset(tester), greaterThan(before));
    expect(tester.takeException(), isNull);
  });
}
