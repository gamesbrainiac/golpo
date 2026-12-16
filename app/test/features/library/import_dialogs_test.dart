import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_duplicate_dialog.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/import/import_progress_sheet.dart';
import 'package:golpo/features/library/import/import_summary_dialog.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/import_harness.dart';
import '../../support/shell_harness.dart';

const _names = ['one.mp3', 'two.mp3', 'three.mp3', 'four.mp3'];

/// The answer a scripted duplicate question got, once it has one.
class _Answer {
  DuplicateDecision? value;
  bool get done => value != null;
}

class _Run {
  _Run(this.tester, this.importer, this.lifecycle, this.said);

  final WidgetTester tester;
  final HeldImporter importer;
  final FakeLifecycleSource lifecycle;
  final List<String> said;

  ImportFlowState get state => appContainer(tester).read(importFlowProvider);

  /// The pipeline finds a duplicate of [existing] while importing [incoming].
  _Answer ask({
    String existing = 'Dune',
    String incoming = 'Dune (2021 rip)',
    List<String>? files,
  }) {
    final answer = _Answer();
    unawaited(
      importer
          .duplicate(
            DuplicateInfo(
              existing: LibraryBook(
                id: 'b-$existing',
                parentId: null,
                sortOrder: 0,
                title: existing,
                addedAt: DateTime(2026),
              ),
              incomingFileNames: files ?? ['$incoming.mp3'],
              incomingTitle: incoming,
            ),
          )
          .then((d) => answer.value = d),
    );
    return answer;
  }

  Future<void> settle() async {
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> tapChoice(Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pump();
    await tester.tap(find.byKey(key));
    await settle();
  }

  Future<void> finish(ImportSummary summary) async {
    importer.finish(summary);
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();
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
  final said = captureAnnouncements(tester);
  await tester.tap(find.byKey(importAddButtonKey));
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  importer.advance(total: 4, completed: 1, name: _names[1]);
  await tester.pump();
  return _Run(tester, importer, lifecycle, said);
}

Finder get _dialog => find.byKey(duplicateDialogKey);
Finder get _sheet => find.byKey(importSheetKey);
Finder get _summary => find.byKey(summaryDialogKey);

ImportedBookEntry _book(String title, int i, {String? duplicateOf}) =>
    ImportedBookEntry(
      bookId: 'id-$i',
      title: title,
      requestIndex: i,
      duplicateOfTitle: duplicateOf,
    );

ImportSummary _mixed() => ImportSummary(
  imported: [
    _book('Emma', 0),
    _book('Dune (2)', 1, duplicateOf: 'Dune'),
  ],
  replaced: [_book('Ulysses', 2)],
  rejected: const [
    RejectedFile(
      fileName: 'notes.txt',
      reason: RejectionReason.unsupportedFormat,
      requestIndex: 3,
    ),
    RejectedFile(
      fileName: 'broken.mp3',
      reason: RejectionReason.unreadableAudio,
      requestIndex: 4,
    ),
  ],
  skipped: const [
    SkippedItem(
      fileName: 'again.mp3',
      reason: 'duplicate',
      requestIndex: 5,
      existingTitle: 'Persuasion',
    ),
  ],
  notAttempted: const ['last.mp3'],
  cancelled: true,
);

void main() {
  group('duplicate dialog', () {
    testWidgets('pauses the import, names both books and never a path', (
      tester,
    ) async {
      final run = await _start(tester);
      final answer = run.ask(
        files: ['/data/user/0/app/cache/Dune (2021 rip).mp3'],
      );
      await run.settle();

      expect(_dialog, findsOneWidget);
      expect(answer.done, isFalse);
      expect(run.state.importing, isTrue);
      expect(find.text(duplicateDialogTitle), findsOneWidget);
      expect(find.text('Dune (2021 rip)'), findsOneWidget);
      expect(find.text('Dune'), findsOneWidget);
      expect(find.textContaining('/'), findsNothing);
      expect(find.textContaining('progress'), findsOneWidget);
      // The progress sheet stays underneath.
      expect(_sheet, findsOneWidget);
      expect(
        find.text('Waiting for your choice on a duplicate'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Skip answers skip and returns to the progress sheet', (
      tester,
    ) async {
      final run = await _start(tester);
      final answer = run.ask();
      await run.settle();
      await run.tapChoice(duplicateSkipKey);

      expect(answer.value, const DuplicateDecision(DuplicateChoice.skip));
      expect(_dialog, findsNothing);
      expect(run.state.duplicate, isNull);
      expect(_sheet, findsOneWidget);
      expect(run.state.importing, isTrue);
    });

    testWidgets('Keep both answers keepBoth', (tester) async {
      final run = await _start(tester);
      final answer = run.ask();
      await run.settle();
      await run.tapChoice(duplicateKeepBothKey);
      expect(answer.value, const DuplicateDecision(DuplicateChoice.keepBoth));
      expect(_dialog, findsNothing);
    });

    testWidgets('Replace answers replace at once, without a confirmation', (
      tester,
    ) async {
      final run = await _start(tester);
      final answer = run.ask();
      await run.settle();
      await run.tapChoice(duplicateReplaceKey);
      expect(answer.value, const DuplicateDecision(DuplicateChoice.replace));
      expect(_dialog, findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('Cancel import cancels the batch', (tester) async {
      final run = await _start(tester);
      final answer = run.ask();
      await run.settle();
      await run.tapChoice(duplicateCancelKey);

      expect(answer.value?.choice, DuplicateChoice.cancel);
      expect(run.importer.token!.isCancelled, isTrue);
      expect(run.state.cancelling, isTrue);
      expect(_dialog, findsNothing);
      expect(_sheet, findsOneWidget);
      expect(find.text('Cancelling…'), findsWidgets);
    });

    testWidgets('a cancel from elsewhere closes the dialog', (tester) async {
      final run = await _start(tester);
      final answer = run.ask();
      await run.settle();
      appContainer(tester).read(importFlowProvider.notifier).cancel();
      await run.settle();
      expect(_dialog, findsNothing);
      expect(answer.value?.choice, DuplicateChoice.cancel);
      expect(run.importer.token!.isCancelled, isTrue);
    });

    testWidgets('apply to all answers once; later duplicates are not asked', (
      tester,
    ) async {
      final run = await _start(tester);
      final first = run.ask();
      await run.settle();
      await tester.ensureVisible(find.byKey(duplicateApplyAllKey));
      await tester.tap(find.byKey(duplicateApplyAllKey));
      await tester.pump();
      await run.tapChoice(duplicateSkipKey);
      expect(
        first.value,
        const DuplicateDecision(DuplicateChoice.skip, applyToAll: true),
      );

      final second = run.ask(existing: 'Emma', incoming: 'Emma (copy)');
      final third = run.ask(existing: 'Ulysses', incoming: 'Ulysses (copy)');
      await run.settle();
      expect(_dialog, findsNothing);
      expect(second.value?.choice, DuplicateChoice.skip);
      expect(third.value?.choice, DuplicateChoice.skip);
      expect(run.importer.asked, 1);
    });

    testWidgets('without apply to all the second duplicate asks again', (
      tester,
    ) async {
      final run = await _start(tester);
      run.ask();
      await run.settle();
      await run.tapChoice(duplicateKeepBothKey);
      expect(_dialog, findsNothing);

      final second = run.ask(existing: 'Emma', incoming: 'Emma (copy)');
      await run.settle();
      expect(_dialog, findsOneWidget);
      expect(find.text('Emma (copy)'), findsOneWidget);
      expect(second.done, isFalse);
      await run.tapChoice(duplicateReplaceKey);
      expect(second.value?.choice, DuplicateChoice.replace);
      expect(run.importer.asked, 2);
    });

    testWidgets('a pending decision survives leaving and returning', (
      tester,
    ) async {
      final run = await _start(tester);
      final answer = run.ask();
      await run.settle();
      final id = run.state.duplicate!.id;
      final spoken = run.said.length;

      run.lifecycle.go(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 30));
      expect(run.state.duplicate?.id, id);
      run.lifecycle.go(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(_dialog, findsOneWidget);
      expect(answer.done, isFalse);
      expect(run.state.duplicate?.id, id);
      // Nothing is read out about progress while a question waits.
      expect(run.said.length, spoken);
      await run.tapChoice(duplicateSkipKey);
      expect(answer.value?.choice, DuplicateChoice.skip);
    });

    testWidgets('a duplicate that arrives while away opens on return', (
      tester,
    ) async {
      final run = await _start(tester);
      run.lifecycle.go(AppLifecycleState.paused);
      await tester.pump();
      final answer = run.ask();
      await run.settle();
      run.lifecycle.go(AppLifecycleState.resumed);
      await run.settle();
      expect(_dialog, findsOneWidget);
      await run.tapChoice(duplicateSkipKey);
      expect(answer.done, isTrue);
    });

    testWidgets('system back is Skip for this one duplicate, not all', (
      tester,
    ) async {
      final run = await _start(tester);
      final first = run.ask();
      await run.settle();
      await tester.ensureVisible(find.byKey(duplicateApplyAllKey));
      await tester.tap(find.byKey(duplicateApplyAllKey));
      await tester.pump();

      await tester.binding.handlePopRoute();
      await run.settle();
      expect(
        first.value,
        const DuplicateDecision(DuplicateChoice.skip),
        reason: 'back is a plain skip even with apply to all switched on',
      );
      expect(_dialog, findsNothing);
      expect(run.importer.token!.isCancelled, isFalse);

      // The next duplicate asks again.
      run.ask(existing: 'Emma', incoming: 'Emma (copy)');
      await run.settle();
      expect(_dialog, findsOneWidget);
    });

    testWidgets('it cannot be dismissed by a tap outside or a swipe', (
      tester,
    ) async {
      final run = await _start(tester);
      final answer = run.ask();
      await run.settle();
      await tester.tapAt(const Offset(195, 20));
      await run.settle();
      expect(_dialog, findsOneWidget);
      await tester.drag(
        find.byKey(duplicateDialogKey),
        const Offset(0, 600),
        warnIfMissed: false,
      );
      await run.settle();
      expect(_dialog, findsOneWidget);
      expect(answer.done, isFalse);
    });

    testWidgets('with the progress sheet hidden it opens on its own', (
      tester,
    ) async {
      final run = await _start(tester);
      await tester.tap(find.byKey(importSheetHideKey));
      await tester.pumpAndSettle();
      expect(_sheet, findsNothing);

      final answer = run.ask();
      await run.settle();
      expect(_dialog, findsOneWidget);
      await run.tapChoice(duplicateSkipKey);
      expect(answer.done, isTrue);
      // The listener hid the sheet on purpose: it stays hidden, the strip
      // is the way back.
      expect(_sheet, findsNothing);
      expect(find.byKey(importProgressKey), findsOneWidget);
    });

    testWidgets('the import ending closes the dialog and shows the summary', (
      tester,
    ) async {
      final run = await _start(tester);
      run.ask();
      await run.settle();
      await run.finish(ImportSummary(cancelled: true));
      expect(_dialog, findsNothing);
      expect(_summary, findsOneWidget);
    });
  });

  group('summary dialog', () {
    testWidgets('a mixed batch lists counts, rejects and skipped titles', (
      tester,
    ) async {
      final run = await _start(tester);
      await run.finish(_mixed());

      expect(find.byType(SnackBar), findsNothing);
      expect(_summary, findsOneWidget);
      expect(find.text(summaryDialogTitle), findsOneWidget);
      for (final text in [
        'Imported: 1',
        'Kept both: 1',
        'Replaced: 1',
        'Skipped duplicates: 1',
        'Could not import: 2',
        'Not imported (cancelled): 1',
        'notes.txt: unsupported',
        'broken.mp3: unreadable audio',
        'again.mp3: already in your library as "Persuasion"',
        'last.mp3',
      ]) {
        await tester.scrollUntilVisible(
          find.text(text),
          100,
          scrollable: find.descendant(
            of: find.byKey(summaryListKey),
            matching: find.byType(Scrollable),
          ),
        );
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.text('Done'), findsOneWidget);
      expect(find.byType(TextButton), findsNothing);
      expect(run.state.importing, isFalse);
      expect(_sheet, findsNothing);
    });

    testWidgets('Done closes it and it is not shown again', (tester) async {
      final run = await _start(tester);
      await run.finish(_mixed());
      await tester.tap(find.byKey(summaryDoneKey));
      await tester.pumpAndSettle();
      expect(_summary, findsNothing);
      run.lifecycle.go(AppLifecycleState.paused);
      run.lifecycle.go(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(_summary, findsNothing);
      expect(run.state.report!.id, 1);
    });

    testWidgets('a plain success stays a snackbar', (tester) async {
      final run = await _start(tester);
      await run.finish(
        ImportSummary(imported: [_book('A', 0), _book('B', 1), _book('C', 2)]),
      );
      expect(_summary, findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('3 books imported'), findsOneWidget);
      // The snackbar speaks for itself; the announcer adds nothing.
      expect(run.said.where((s) => s.contains('imported')), isEmpty);
    });

    testWidgets('a copied document is named, also at 200% text', (
      tester,
    ) async {
      useDevice(tester, phone, textScale: 2);
      final run = await _start(tester);
      await run.finish(
        ImportSummary(
          imported: const [
            ImportedBookEntry(
              bookId: 'id-0',
              title: 'Remote',
              requestIndex: 0,
              copiedFileNames: ['remote-with-a-rather-long-name.m4b'],
            ),
          ],
        ),
      );
      expect(tester.takeException(), isNull);
      // A plain success with a copied document still opens the dialog.
      expect(_summary, findsOneWidget);
      final note = find.text(
        '"remote-with-a-rather-long-name.m4b" was copied because it is not '
        'stored on this device',
      );
      await tester.scrollUntilVisible(
        note,
        100,
        scrollable: find.descendant(
          of: find.byKey(summaryListKey),
          matching: find.byType(Scrollable),
        ),
      );
      expect(note, findsOneWidget);
      // The note wraps to several lines instead of being cut off.
      expect(
        tester.getSize(note).height,
        greaterThan(tester.getSize(find.text('Done')).height),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('replaced alone, skipped alone and keep-both each get one', (
      tester,
    ) async {
      for (final summary in [
        ImportSummary(replaced: [_book('Ulysses', 0)]),
        ImportSummary(
          skipped: const [
            SkippedItem(
              fileName: 'a.mp3',
              reason: 'duplicate',
              requestIndex: 0,
              existingTitle: 'A',
            ),
          ],
        ),
        ImportSummary(imported: [_book('A (2)', 0, duplicateOf: 'A')]),
      ]) {
        expect(
          ImportReport(
            id: 1,
            announcement: summary.announcement,
            problems: const [],
            summary: summary,
          ).showsDialog,
          isTrue,
          reason: summary.announcement,
        );
      }
    });

    testWidgets('the summary sentence is spoken once', (tester) async {
      final run = await _start(tester);
      await run.finish(_mixed());
      final sentence = _mixed().announcement;
      expect(run.said.where((s) => s == sentence), hasLength(1));
      run.lifecycle.go(AppLifecycleState.paused);
      run.lifecycle.go(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(run.said.where((s) => s == sentence), hasLength(1));
    });

    testWidgets('finished while away: spoken on return, once', (tester) async {
      final run = await _start(tester);
      run.lifecycle.go(AppLifecycleState.paused);
      await tester.pump();
      await run.finish(_mixed());
      final sentence = _mixed().announcement;
      expect(run.said.where((s) => s == sentence), isEmpty);
      run.lifecycle.go(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(run.said.where((s) => s == sentence), hasLength(1));
      expect(_summary, findsOneWidget);
    });
  });

  group('accessibility', () {
    testWidgets('labels, header, focus, switch state and tap targets', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final run = await _start(tester);
      run.ask();
      await run.settle();

      expect(
        find.bySemanticsLabel('Replace existing book Dune'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Skip, keep existing book Dune'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'Keep both, import as a second book next to Dune',
        ),
        findsOneWidget,
      );
      final title = tester.getSemantics(find.text(duplicateDialogTitle));
      expect(title.flagsCollection.isHeader, isTrue);

      // Focus starts on the title, never on Replace.
      final titleFocus = find.byWidgetPredicate(
        (w) =>
            w is Focus && w.focusNode?.debugLabel == 'duplicate dialog title',
      );
      expect(tester.widget<Focus>(titleFocus).focusNode!.hasFocus, isTrue);
      expect(
        tester
                .widget<FilledButton>(find.byKey(duplicateReplaceKey))
                .focusNode
                ?.hasFocus ??
            false,
        isFalse,
      );

      for (final key in [
        duplicateSkipKey,
        duplicateKeepBothKey,
        duplicateReplaceKey,
        duplicateCancelKey,
        duplicateApplyAllKey,
      ]) {
        await tester.ensureVisible(find.byKey(key));
        await tester.pump();
        expect(
          tester.getSize(find.byKey(key)).height,
          greaterThanOrEqualTo(44),
          reason: '$key',
        );
      }

      // The apply-to-all control states its state, and the labels follow.
      final off = tester.getSemantics(find.byKey(duplicateApplyAllKey));
      expect(off.label, contains('Apply to all remaining duplicates'));
      expect(
        off.getSemanticsData().flagsCollection.isToggled,
        Tristate.isFalse,
      );
      await tester.tap(find.byKey(duplicateApplyAllKey));
      await tester.pump();
      final on = tester.getSemantics(find.byKey(duplicateApplyAllKey));
      expect(on.getSemanticsData().flagsCollection.isToggled, Tristate.isTrue);
      expect(
        find.bySemanticsLabel(
          'Replace existing book Dune, for all remaining duplicates',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('the summary has a header, focus on it, a 44 high Done', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final run = await _start(tester);
      await run.finish(_mixed());
      final title = tester.getSemantics(find.text(summaryDialogTitle));
      expect(title.flagsCollection.isHeader, isTrue);
      final focus = find.byWidgetPredicate(
        (w) => w is Focus && w.focusNode?.debugLabel == 'import summary title',
      );
      expect(tester.widget<Focus>(focus).focusNode!.hasFocus, isTrue);
      expect(
        tester.getSize(find.byKey(summaryDoneKey)).height,
        greaterThanOrEqualTo(44),
      );
      expect(find.bySemanticsLabel(_mixed().announcement), findsOneWidget);
      handle.dispose();
    });
  });

  group('layouts at 200% text', () {
    final cases = <(String, DeviceModel, bool)>[
      ('phone portrait', phone, false),
      ('phone landscape', phone, true),
      ('tablet landscape', tablet, true),
    ];
    for (final (name, model, landscape) in cases) {
      testWidgets('duplicate dialog on $name', (tester) async {
        useDevice(
          tester,
          model,
          landscape: landscape,
          cutout: true,
          textScale: 2,
        );
        final run = await _start(tester);
        run.ask(
          existing: 'The Hitchhiker\'s Guide to the Galaxy, Complete Edition',
          incoming: 'The Hitchhiker\'s Guide to the Galaxy (2021 remaster)',
          files: ['a.mp3', 'b.mp3'],
        );
        await run.settle();
        expect(tester.takeException(), isNull);

        final inDialog = find.ancestor(
          of: _dialog,
          matching: find.byType(Dialog),
        );
        final inSheet = find.ancestor(
          of: _dialog,
          matching: find.byType(BottomSheet),
        );
        if (landscape) {
          expect(inDialog, findsOneWidget);
          expect(
            tester.getSize(_dialog).width,
            lessThanOrEqualTo(importSheetMaxWidth + 1),
          );
        } else {
          expect(inSheet, findsOneWidget);
        }

        final screen = Offset.zero & tester.view.physicalSize / 1;
        for (final key in [
          duplicateApplyAllKey,
          duplicateSkipKey,
          duplicateKeepBothKey,
          duplicateReplaceKey,
          duplicateCancelKey,
        ]) {
          await tester.ensureVisible(find.byKey(key));
          await tester.pump();
          final rect = tester.getRect(find.byKey(key));
          expect(screen.contains(rect.center), isTrue, reason: '$name $key');
          expect(rect.height, greaterThanOrEqualTo(44), reason: '$name $key');
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(screen.right));
        }
        // The last button can actually be tapped.
        await tester.tap(find.byKey(duplicateCancelKey));
        await run.settle();
        expect(tester.takeException(), isNull);
        expect(_dialog, findsNothing);
      });

      testWidgets('summary dialog on $name', (tester) async {
        useDevice(
          tester,
          model,
          landscape: landscape,
          cutout: true,
          textScale: 2,
        );
        final run = await _start(tester);
        await run.finish(_mixed());
        expect(tester.takeException(), isNull);
        expect(_summary, findsOneWidget);
        // Done is always on screen (it is outside the scrolling list).
        final done = tester.getRect(find.byKey(summaryDoneKey));
        final screen = Offset.zero & tester.view.physicalSize / 1;
        expect(screen.contains(done.center), isTrue);
        expect(done.height, greaterThanOrEqualTo(44));
        // The list scrolls and ends with the last entry.
        await tester.scrollUntilVisible(
          find.text('last.mp3'),
          100,
          scrollable: find.descendant(
            of: find.byKey(summaryListKey),
            matching: find.byType(Scrollable),
          ),
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(summaryDoneKey));
        await tester.pumpAndSettle();
        expect(_summary, findsNothing);
      });
    }
  });
}
