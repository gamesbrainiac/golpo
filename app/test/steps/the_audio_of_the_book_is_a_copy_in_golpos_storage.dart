import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/import_harness.dart';
import '../support/library_harness.dart';

/// Usage: the audio of the book {'chapter'} is a copy in Golpo's storage
///
/// The book is a copied one: its file lies inside the storage root, nothing
/// links to the sender's document, and Golpo holds no persisted permission.
Future<void> theAudioOfTheBookIsACopyInGolposStorage(
  WidgetTester tester,
  String title,
) async {
  final rig = importRig();
  final book = await tester.runAsync(() async {
    final items = await testLibrary.repository.listChildren(null);
    final item = items.firstWhere((i) => i.title == title);
    return testLibrary.repository.getBook(item.id);
  });
  expect(book, isNotNull, reason: 'no book titled "$title"');
  expect(book!.book.isLinked, isFalse);
  expect(book.files, isNotEmpty);
  for (final file in book.files) {
    expect(file.link, isNull);
  }
  final stored = rig.storedFiles;
  expect(stored, hasLength(book.files.length));
  for (final path in stored) {
    expect(p.isWithin(rig.storage.path, path), isTrue);
    expect(File(path).existsSync(), isTrue);
  }
  final grants = await tester.runAsync(rig.documents.persistedGrants);
  expect(grants, isEmpty);
}
