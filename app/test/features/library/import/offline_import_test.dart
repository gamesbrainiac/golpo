@Timeout(Duration(seconds: 60))
library;

// LIB-215: importing with no network. The app runs on a connectivity source
// that reports no transport, every outbound seam a Dart test can see records
// what is asked of it, and a folder of local audio plus picked files are
// imported through the real pipeline. Runs inside `make check` as part of
// `flutter test` (app/test/features/library/import).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../support/import_harness.dart';
import '../../../support/library_checks.dart';
import '../../../support/library_harness.dart';
import '../../../support/outbound_requests.dart';
import '../../../support/shell_harness.dart';

List<String> _titles(WidgetTester tester) => [
  for (final r in tester.widgetList<BookRow>(find.byType(BookRow))) r.title,
];

/// Nothing on screen says anything about a network, an error or a wait.
void _expectQuiet(WidgetTester tester) {
  expect(tester.takeException(), isNull);
  expect(find.byType(CircularProgressIndicator), findsNothing);
  expect(find.byType(LinearProgressIndicator), findsNothing);
  expect(find.byType(MaterialBanner), findsNothing);
  for (final word in [
    'network',
    'internet',
    'connection',
    'offline',
    'error',
    'failed',
    'Could not',
  ]) {
    expect(
      find.textContaining(word, findRichText: true),
      findsNothing,
      reason: '"$word" is on screen',
    );
  }
}

void main() {
  testWidgets('offline, picked files and a folder of audio import, show up '
      'and open, and nothing asks the network', (tester) async {
    final recorder = OutboundRecorder();
    addTearDown(recorder.install());
    goOffline();
    final rig = ImportTestRig(folderSupported: true);
    await pumpGolpoApp(
      tester,
      storagePath: rig.storage.path,
      overrides: [
        ...rig.overrides,
        bookLauncherProvider.overrideWithValue(testLauncher),
      ],
    );
    expect(deviceOffline, isTrue);

    // Two picked files: one tagged m4b, one untagged mp3.
    rig.picker.nextFiles = [
      ('story.m4b', 'story.m4b'),
      ('untagged.mp3', 'plain.mp3'),
    ];
    await runImport(tester, () async {
      await tester.tap(find.byKey(importAddButtonKey));
      // The chooser sheet slides in over a few frames.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      // Not pumpAndSettle: the import's progress bar animates.
      await tester.tap(find.byKey(importChooseFilesKey));
      await tester.pump(const Duration(milliseconds: 100));
    });
    expect(rig.picker.filePickerOpened, 1);
    expect(_titles(tester)..sort(), ['plain', 'story']);
    expect(find.text('2 books imported'), findsOneWidget);

    // A folder of local audio becomes one book of three parts.
    final source = tempDir('golpo-offline-');
    final folder = Directory(p.join(source.path, 'My Book'))..createSync();
    for (final (fixture, name) in [
      ('tagged.mp3', 'Part 1.mp3'),
      ('untagged.mp3', 'Part 2.mp3'),
      ('albumartist-only.mp3', 'Part 3.mp3'),
    ]) {
      File(fixturePath(fixture)).copySync(p.join(folder.path, name));
    }
    rig.picker.nextFolder = folder.path;
    await tester.tap(find.byKey(importAddButtonKey));
    await tester.pumpAndSettle();
    await runImport(
      tester,
      () => tester.tap(find.byKey(importChooseFolderKey)),
    );
    expect(_titles(tester), hasLength(3));

    // They play: tapping a row opens it in the player.
    await tester.tap(bookRowFinder('story'));
    await tester.pump();
    final items = await tester.runAsync(
      () => testLibrary.repository.listChildren(null),
    );
    expect(testLauncher.opened, [
      items!.firstWhere((i) => i.title == 'story').id,
    ]);

    // The tags were read from the files, with no network.
    final story = tester.widget<BookRow>(bookRowFinder('story'));
    expect(story.author, 'Fixture Author');
    expect(recorder.requests, isEmpty, reason: '${recorder.requests}');
    _expectQuiet(tester);
  });
}
