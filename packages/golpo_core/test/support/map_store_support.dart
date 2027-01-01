/// Shared by the tests of the store of maps between audio and text (MAP-201).
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

/// A map of a file of [durationMs] to a text of [textWords] words, where words
/// [first] to [last] are read evenly up to [untilMs] and nobody listened to
/// the rest.
AudioTextMap evenMap(
  int first,
  int last, {
  int durationMs = 600000,
  int textWords = 1000,
  int? untilMs,
}) {
  final until = untilMs ?? durationMs;
  return AudioTextMap(
    durationMs: durationMs,
    textWords: textWords,
    zones: [
      MapZone(MapState.read, until, [0, first, until - 1, last]),
      if (until < durationMs) MapZone(MapState.notMapped, durationMs),
    ],
  );
}

/// Minute [minute] of [file], in which [text] was heard.
HeardPiece minuteOf(int file, int minute, [String text = 'word']) => HeardPiece(
  file: file,
  fromMs: minute * 60000,
  toMs: (minute + 1) * 60000,
  words: [
    for (final (i, w) in text.split(' ').indexed)
      HeardWord(w, minute * 60000 + i * 400, minute * 60000 + i * 400 + 300),
  ],
);

/// Gives [bookId] a row, audio files of [fileDurationsMs] and the linked text
/// [textId] (none when null), in place of what it had.
Future<void> putMapBook(
  LibraryDatabase db,
  String bookId, {
  required List<int> fileDurationsMs,
  String? textId = 'text',
}) => db.transaction(() async {
  await db
      .into(db.items)
      .insertOnConflictUpdate(
        ItemsCompanion.insert(
          id: bookId,
          kind: ItemKind.book,
          title: bookId,
          addedAt: DateTime.utc(2027),
        ),
      );
  final texts = await (db.select(
    db.companionTexts,
  )..where((t) => t.bookId.equals(bookId))).get();
  if (texts.firstOrNull?.id != textId) {
    await (db.delete(
      db.companionTexts,
    )..where((t) => t.bookId.equals(bookId))).go();
    if (textId != null) {
      await db
          .into(db.companionTexts)
          .insert(
            CompanionTextsCompanion.insert(
              id: textId,
              bookId: Value(bookId),
              format: 'epub',
              title: textId,
              sourceKind: 'device',
              size: 1,
              sha256: 'sha-$textId',
              convertedVersion: 1,
              importedAt: DateTime.utc(2027),
            ),
          );
    }
  }
  final parts = await (db.select(
    db.bookParts,
  )..where((t) => t.bookId.equals(bookId))).get();
  if (parts.map((p) => p.durationMs).join(' ') == fileDurationsMs.join(' ')) {
    return;
  }
  await (db.delete(db.bookParts)..where((t) => t.bookId.equals(bookId))).go();
  for (final (f, ms) in fileDurationsMs.indexed) {
    await db
        .into(db.bookParts)
        .insert(
          BookPartsCompanion.insert(
            id: '$bookId-$f',
            bookId: bookId,
            partIndex: f,
            relativePath: '$f.mp3',
            durationMs: Value(ms),
            sizeBytes: Value(ms * 8),
          ),
        );
  }
});

/// Files of words heard in a directory of its own, which goes with the test.
Directory heardWordsDirectory() {
  final dir = Directory.systemTemp.createTempSync('golpo_heard_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return Directory('${dir.path}/$heardWordsDirectoryName');
}

/// The files in [directory], by name.
Map<String, Uint8List> filesIn(Directory directory) => {
  if (directory.existsSync())
    for (final f in directory.listSync().whereType<File>())
      f.uri.pathSegments.last: f.readAsBytesSync(),
};
