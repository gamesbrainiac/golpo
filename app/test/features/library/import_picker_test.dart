import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_duplicate_dialog.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/import/import_progress_sheet.dart';
import 'package:golpo/features/library/import/import_summary_dialog.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo/features/library/library_folder_screen.dart';
import 'package:golpo/features/library/library_screen.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/device_fixtures.dart';
import '../../support/import_harness.dart';
import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/shell_harness.dart';

Finder get _addButton => find.byKey(importAddButtonKey);

List<String> _titles(WidgetTester tester) => [
  for (final r in tester.widgetList<BookRow>(find.byType(BookRow))) r.title,
];

Future<List<LibraryItem>> _rootItems(WidgetTester tester) async =>
    (await tester.runAsync(() => testLibrary.repository.listChildren(null)))!;

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump();
}

void main() {
  testWidgets('two picked files become two books with titles from tags', (
    tester,
  ) async {
    final rig = ImportTestRig();
    rig.picker.nextFiles = [
      ('tagged.mp3', 'tagged.mp3'),
      ('untagged.mp3', 'story.mp3'),
    ];
    await pumpGolpoApp(
      tester,
      storagePath: rig.storage.path,
      overrides: rig.overrides,
    );
    expect(find.byKey(libraryEmptyStateKey), findsOneWidget);

    await runImport(tester, () => tester.tap(_addButton));

    expect(_titles(tester)..sort(), ['Fixture Title', 'story']);
    expect(rig.picker.filePickerOpened, 1);
    expect(rig.storedFiles, hasLength(2));
    // The summary is shown and says what happened.
    expect(find.text('2 books imported'), findsOneWidget);
    // Nothing is left of the picker's cached copies.
    expect(rig.picker.released, 1);
    expect(rig.stagedLeft, isEmpty);
    expect(find.byKey(importProgressKey), findsNothing);
  });

  testWidgets('stale imports are cleaned up once, after the first frame', (
    tester,
  ) async {
    final rig = ImportTestRig();
    final importer = HeldImporter();
    await pumpGolpoApp(
      tester,
      storagePath: rig.storage.path,
      overrides: [...rig.overrides, importer.asOverride],
    );
    expect(importer.cleanups, 1);
    await tester.pumpAndSettle();
    expect(importer.cleanups, 1);
  });

  testWidgets('the empty state button opens the picker too', (tester) async {
    final rig = ImportTestRig();
    rig.picker.nextFiles = [('untagged.mp3', 'story.mp3')];
    await pumpGolpoApp(
      tester,
      storagePath: rig.storage.path,
      overrides: rig.overrides,
    );

    await runImport(tester, () => tester.tap(find.text('Import audiobooks')));

    expect(_titles(tester), ['story']);
    // Focus is back on the add button, not lost with the empty state.
    final focus = tester.widget<IconButton>(_addButton).focusNode!;
    expect(focus.hasFocus, isTrue);
  });

  testWidgets('cancelling the picker changes nothing and says nothing', (
    tester,
  ) async {
    final rig = ImportTestRig();
    await testLibrary.addBook('Existing');
    await pumpGolpoApp(
      tester,
      storagePath: rig.storage.path,
      overrides: rig.overrides,
    );
    expect(_titles(tester), ['Existing']);

    await _tap(tester, _addButton);
    await tester.pumpAndSettle();

    expect(rig.picker.filePickerOpened, 1);
    expect(_titles(tester), ['Existing']);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byKey(importProgressKey), findsNothing);
    expect(
      appContainer(tester).read(importFlowProvider).phase,
      ImportPhase.idle,
    );
    expect(appContainer(tester).read(importFlowProvider).report, isNull);
    // The button is usable again and holds focus.
    expect(tester.widget<IconButton>(_addButton).onPressed, isNotNull);
    expect(tester.widget<IconButton>(_addButton).focusNode!.hasFocus, isTrue);
  });

  testWidgets('good and unsupported files give a summary with the problems', (
    tester,
  ) async {
    final rig = ImportTestRig();
    rig.picker.nextFiles = [
      ('tagged.mp3', 'good.mp3'),
      ('tagged.mp3', 'notes.txt'),
      ('corrupt.mp3', 'broken.mp3'),
    ];
    await pumpGolpoApp(
      tester,
      storagePath: rig.storage.path,
      overrides: rig.overrides,
    );

    await runImport(tester, () => tester.tap(_addButton));

    expect(_titles(tester), ['Fixture Title']);
    // Problems are reported in the summary dialog, not a snackbar.
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byKey(summaryDialogKey), findsOneWidget);
    expect(
      find.text('1 book imported, 2 files could not be imported'),
      findsOneWidget,
    );
    expect(find.textContaining('notes.txt'), findsOneWidget);
    expect(find.textContaining('broken.mp3'), findsOneWidget);
    // Failed files are cleaned up as well.
    expect(rig.picker.released, 1);
    expect(rig.stagedLeft, isEmpty);
    expect(rig.storedFiles, hasLength(1));
  });

  testWidgets('a duplicate pauses the real import on the dialog', (
    tester,
  ) async {
    final rig = ImportTestRig();
    rig.picker.nextFiles = [('tagged.mp3', 'one.mp3')];
    await pumpGolpoApp(
      tester,
      storagePath: rig.storage.path,
      overrides: rig.overrides,
    );
    await runImport(tester, () => tester.tap(_addButton));
    rig.picker.nextFiles = [('tagged.mp3', 'again.mp3')];

    await tester.tap(_addButton);
    final container = appContainer(tester);
    for (var i = 0; i < 1000; i++) {
      if (container.read(importFlowProvider).duplicate != null) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(duplicateDialogKey), findsOneWidget);
    expect(find.text('Fixture Title'), findsWidgets);

    await runImport(tester, () async {
      await tester.ensureVisible(find.byKey(duplicateSkipKey));
      await tester.pump();
      await tester.tap(find.byKey(duplicateSkipKey));
    });

    expect(_titles(tester), ['Fixture Title']);
    expect(rig.storedFiles, hasLength(1));
    expect(find.text('0 books imported, 1 duplicate skipped'), findsOneWidget);
  });

  testWidgets('a folder pick becomes one book with parts in natural order', (
    tester,
  ) async {
    final rig = ImportTestRig(folderSupported: true);
    final folder = tempDir('golpo-source-');
    final book = Directory(p.join(folder.path, 'My Book'))..createSync();
    File(fixturePath('tagged.mp3')).copySync(p.join(book.path, 'Part 2.mp3'));
    File(fixturePath('untagged.mp3'))
        .copySync(p.join(book.path, 'Part 10.mp3'));
    File(fixturePath('albumartist-only.mp3'))
        .copySync(p.join(book.path, 'Part 1.mp3'));
    rig.picker.nextFolder = book.path;
    await pumpGolpoApp(
      tester,
      storagePath: rig.storage.path,
      overrides: rig.overrides,
    );

    await _tap(tester, _addButton);
    await tester.pumpAndSettle();
    // Two clearly labelled options.
    expect(find.text('Files'), findsOneWidget);
    expect(find.text('Folder'), findsOneWidget);
    await runImport(
      tester,
      () => tester.tap(find.byKey(importChooseFolderKey)),
    );

    final items = await _rootItems(tester);
    expect(items, hasLength(1));
    final details = await tester.runAsync(
      () => testLibrary.repository.getBook(items.single.id),
    );
    expect(details!.files, hasLength(3));
    final names = [for (final f in details.files) p.basename(f.relativePath)];
    // Natural order, not text order (which would put Part 10 second).
    expect(names, ['Part 1.mp3', 'Part 2.mp3', 'Part 10.mp3']);
    expect(rig.picker.folderPickerOpened, 1);
    expect(rig.picker.filePickerOpened, 0);
  });

  testWidgets('without folder support the button opens the file picker', (
    tester,
  ) async {
    final rig = ImportTestRig();
    await pumpGolpoApp(
      tester,
      storagePath: rig.storage.path,
      overrides: rig.overrides,
    );

    await _tap(tester, _addButton);
    await tester.pumpAndSettle();

    expect(find.byKey(importChooseFolderKey), findsNothing);
    expect(rig.picker.filePickerOpened, 1);
  });

  testWidgets('imports from inside a folder go into that folder', (
    tester,
  ) async {
    final rig = ImportTestRig();
    final folder = await testLibrary.addFolder('Sci-fi');
    rig.picker.nextFiles = [('untagged.mp3', 'story.mp3')];
    await pumpGolpoApp(
      tester,
      storagePath: rig.storage.path,
      overrides: rig.overrides,
    );
    await tester.tap(folderRowFinder('Sci-fi'));
    await tester.pumpAndSettle();
    expect(find.byKey(folderEmptyStateKey), findsOneWidget);

    await runImport(tester, () => tester.tap(_addButton));

    expect(_titles(tester), ['story']);
    expect(await _rootItems(tester), hasLength(1));
    final children = (await tester.runAsync(
      () => testLibrary.repository.listChildren(folder.id),
    ))!;
    expect(children.map((c) => c.title), ['story']);
    // One summary, from the screen on top.
    expect(find.text('1 book imported'), findsOneWidget);
  });

  testWidgets('a second start while the first is running is ignored', (
    tester,
  ) async {
    final rig = ImportTestRig();
    rig.picker.holdFilePick = Completer<void>();
    rig.picker.nextFiles = [('untagged.mp3', 'story.mp3')];
    await pumpGolpoApp(
      tester,
      storagePath: rig.storage.path,
      overrides: rig.overrides,
    );

    await _tap(tester, _addButton);
    expect(appContainer(tester).read(importFlowProvider).busy, isTrue);
    // The button is disabled meanwhile; a tap does nothing.
    expect(tester.widget<IconButton>(_addButton).onPressed, isNull);
    await tester.tap(_addButton, warnIfMissed: false);
    // And a start from elsewhere is ignored too.
    final second = appContainer(tester)
        .read(importFlowProvider.notifier)
        .start(ImportSource.files);
    await second;
    expect(rig.picker.filePickerOpened, 1);

    await runImport(tester, () async {
      rig.picker.holdFilePick!.complete();
    });
    expect(_titles(tester), ['story']);
    expect(rig.picker.filePickerOpened, 1);
  });

  testWidgets('a picker that fails shows a message and frees the button', (
    tester,
  ) async {
    final rig = ImportTestRig();
    rig.picker.failWith = StateError('no picker');
    await pumpGolpoApp(
      tester,
      storagePath: rig.storage.path,
      overrides: rig.overrides,
    );

    await _tap(tester, _addButton);
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not import'), findsOneWidget);
    expect(tester.widget<IconButton>(_addButton).onPressed, isNotNull);
  });

  group('accessibility', () {
    testWidgets('the add button is labelled and at least 44 by 44', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final rig = ImportTestRig();
      await pumpGolpoApp(
        tester,
        storagePath: rig.storage.path,
        overrides: rig.overrides,
      );

      expect(
        tester.getSemantics(_addButton),
        matchesSemantics(
          label: 'Add books',
          isButton: true,
          isEnabled: true,
          hasEnabledState: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
          tooltip: 'Add books',
        ),
      );
      final size = tester.getSize(_addButton);
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
      handle.dispose();
    });

    testWidgets('the progress strip is a button labelled with the percent', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final rig = ImportTestRig();
      rig.picker.nextFiles = [('untagged.mp3', 'story.mp3')];
      final importer = HeldImporter();
      await pumpGolpoApp(
        tester,
        storagePath: rig.storage.path,
        overrides: [...rig.overrides, importer.asOverride],
      );

      await _tap(tester, _addButton);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      // The progress sheet opens by itself; hide it to see the strip.
      await tester.tap(find.byKey(importSheetHideKey));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(importProgressKey), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(importProgressKey),
          matching: find.text('Getting ready…'),
        ),
        findsOneWidget,
      );
      // The button is disabled while importing and still labelled.
      expect(tester.widget<IconButton>(_addButton).onPressed, isNull);

      importer.progress(0.4);
      await tester.pump();
      expect(find.text('Importing… 40%'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.byKey(importProgressKey)),
        matchesSemantics(
          label: 'Importing, 40 percent complete',
          hint: 'Show import progress',
          isButton: true,
          hasTapAction: true,
        ),
      );

      importer.finish(ImportSummary());
      await tester.pump();
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byKey(importProgressKey), findsNothing);
      expect(find.text('0 books imported'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('the add button, chooser and summary work at 200% text', (
      tester,
    ) async {
      useDevice(tester, phone, textScale: 2);
      final rig = ImportTestRig(folderSupported: true);
      rig.picker.nextFiles = [('untagged.mp3', 'story.mp3')];
      await pumpGolpoApp(
        tester,
        storagePath: rig.storage.path,
        overrides: rig.overrides,
      );
      expect(tester.takeException(), isNull);

      await _tap(tester, _addButton);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(importChooseFilesKey), findsOneWidget);
      for (final key in [importChooseFilesKey, importChooseFolderKey]) {
        expect(
          tester.getSize(find.byKey(key)).height,
          greaterThanOrEqualTo(44),
        );
      }
      await runImport(
        tester,
        () => tester.tap(find.byKey(importChooseFilesKey)),
      );

      expect(tester.takeException(), isNull);
      expect(_titles(tester), ['story']);
      expect(find.text('1 book imported'), findsOneWidget);
    });

    testWidgets('the layout holds on a tablet in landscape', (tester) async {
      useDevice(tester, tablet, landscape: true);
      final rig = ImportTestRig();
      await pumpGolpoApp(
        tester,
        storagePath: rig.storage.path,
        overrides: rig.overrides,
      );

      expect(tester.takeException(), isNull);
      expect(tester.getSize(_addButton).width, greaterThanOrEqualTo(44));
      // The button sits at the trailing edge of the header, inside the window.
      expect(
        tester.getRect(_addButton).right,
        lessThanOrEqualTo(tester.view.physicalSize.width),
      );
    });
  });
}
