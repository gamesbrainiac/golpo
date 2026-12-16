import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/linked_file_picker.dart';
import 'package:golpo/features/library/relocate_flow.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/platform/documents/document_access_provider.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';

import 'library_harness.dart';
import 'relocate_harness.dart';
import 'shell_harness.dart';

/// A [LinkedFilePicker] that hands out the documents the test chooses.
final class FakeLinkedPicker implements LinkedFilePicker {
  /// The documents the next pick returns; null means the user cancels.
  List<String>? nextDocuments;

  /// The tree the next folder pick returns; null means the user cancels.
  String? nextTree;

  /// When set, a pick that chose something waits for this after the picker
  /// closed (the grant check); `onPicked` has been called by then.
  Completer<void>? holdGrants;

  @override
  Future<List<String>?> pickDocuments({void Function()? onPicked}) async {
    final picked = nextDocuments;
    nextDocuments = null;
    if (picked != null) {
      onPicked?.call();
      await holdGrants?.future;
    }
    return picked;
  }

  @override
  Future<String?> pickTree({void Function()? onPicked}) async {
    final picked = nextTree;
    nextTree = null;
    if (picked != null) {
      onPicked?.call();
      await holdGrants?.future;
    }
    return picked;
  }
}

FakeDocumentAccess? _documents;
FakeLinkedPicker? _picker;
FakeLinkedDocumentReader? _reader;

/// The fake document access of the running test.
FakeDocumentAccess get testDocuments {
  if (_documents == null) {
    _documents = FakeDocumentAccess();
    addTearDown(() => _documents = null);
  }
  return _documents!;
}

/// The fake linking picker of the running test.
FakeLinkedPicker get linkedPicker {
  if (_picker == null) {
    _picker = FakeLinkedPicker();
    addTearDown(() => _picker = null);
  }
  return _picker!;
}

FakeLinkedDocumentReader get _testLinkedReader {
  if (_reader == null) {
    _reader = FakeLinkedDocumentReader(access: testDocuments);
    addTearDown(() => _reader = null);
  }
  return _reader!;
}

/// The old and the new place of the linked book of the scenarios.
const oldLinkedUri = 'content://old/dune.m4b';
const newLinkedUri = 'content://new/dune.m4b';

/// The overrides of linked "Find the file": fake documents, picker, reader.
List<Override> linkedRelocateOverrides() => [
  documentAccessProvider.overrideWithValue(testDocuments),
  linkedFilePickerProvider.overrideWithValue(linkedPicker),
  relocateLinkedReaderProvider.overrideWithValue(_testLinkedReader),
];

/// The library of the linked missing-file scenario: "Dune" linked to a
/// document that is gone, at 40 percent, flagged by the background check on
/// the Library tab. Does nothing when a step already pumped the app.
Future<void> ensureMissingLinkedBookLibrary(WidgetTester tester) async {
  if (golpoAppPumped) return;
  testDocuments
    ..addDocument(oldLinkedUri, displayName: 'dune.m4b', sizeBytes: 1000)
    ..seedGrant(oldLinkedUri)
    ..removeDocument(oldLinkedUri);
  final book = await testLibrary.repository.createBook(
    NewBook(
      title: missingBookTitle,
      author: 'Frank Herbert',
      files: [
        NewBookFile(
          relativePath: 'dune.m4b',
          durationMs: 3600000,
          sizeBytes: 1000,
          link: LinkedLocation(
            documentUri: oldLinkedUri,
            grantUri: oldLinkedUri,
            displayName: 'dune.m4b',
            modifiedAt: DateTime.utc(2026),
          ),
        ),
      ],
    ),
  );
  await testLibrary.progress.setPosition(book.id, 3600000 * 40 ~/ 100);
  await testLibrary.progress.flush();
  testLibrary.bookIds[missingBookTitle] = book.id;
  testLibrary.seeded[missingBookTitle] = (
    author: 'Frank Herbert',
    source: null,
    percent: 40,
  );
  await pumpLibraryForLinked(tester);
}

/// Pumps the app with the fake player and the linked relocate overrides.
Future<void> pumpLibraryForLinked(WidgetTester tester) => pumpGolpoApp(
  tester,
  overrides: [
    bookLauncherProvider.overrideWithValue(testLauncher),
    ...relocateOverrides(),
    ...linkedRelocateOverrides(),
  ],
);

/// Chooses "Find the file" in the actions menu of the row [title]; the
/// linking picker answers with [documents] (null cancels it).
Future<void> chooseLocateLinked(
  WidgetTester tester,
  String title,
  List<String>? documents,
) async {
  linkedPicker.nextDocuments = documents;
  await openRowActions(tester, title);
  await tester.tap(find.byKey(rowLocateKey));
  await tester.pumpAndSettle();
}
