/// The maps in the library database, `audio_text_map_books` and
/// `audio_text_maps` (schema v13), and the words heard in files beside it.
///
/// The cascades of the tables remove everything with the book, with the text
/// and, file by file, when the audio of a book is replaced. Any unlink removes
/// it through `PreservedBookData.dropAudioTextMaps`. What is left is found by
/// two fingerprints, made of what the library has anyway: of the text its
/// SHA-256 and the version of its converter, of an audio file its length and
/// its size.
///
/// The words heard of a file that is not done lie in a file of a directory that
/// the device's own backups leave out. The database decides what counts: the
/// row of the audio file has the random name of its file, a new row gets a new
/// name, and a file that no row names is never read. Names go away in the
/// database first and the files after it, when the store did it or hears of it;
/// [DriftAudioTextMapStore.cleanUp] removes what an app that was killed in
/// between, or a file that could not be deleted, left behind.
library;

import 'dart:async';
import 'dart:math';

import 'package:drift/drift.dart';

import '../../../library/db/library_database.dart';
import 'audio_text_map.dart';
import 'audio_text_map_codec.dart';
import 'audio_text_map_store.dart';
import 'book_audio_map.dart';
import 'heard_piece.dart';
import 'heard_piece_codec.dart';
import 'heard_word_files.dart';
import 'heard_word_log.dart';
import 'map_join.dart';
import 'map_result.dart';

/// See the library comment.
final class DriftAudioTextMapStore implements AudioTextMapStore {
  /// The store over [_db], with the words heard in [_words]. Only one store may
  /// use a database and its files at a time. [close] it when it is not needed
  /// any more but the database is.
  DriftAudioTextMapStore(this._db, this._words) {
    _gone = _db
        .tableUpdates(
          TableUpdateQuery.onTable(_files, limitUpdateKind: UpdateKind.delete),
        )
        .asyncMap((_) => _sweep())
        .listen(null);
  }

  final LibraryDatabase _db;
  final HeardWordFiles _words;
  late final HeardWordLog _log = HeardWordLog(_words);
  late final StreamSubscription<void> _gone;
  final Random _random = Random.secure();

  /// Told when a piece was kept. No table has this name.
  static const _heardUpdate = TableUpdate('heard_words');

  Future<void> _sweeping = Future.value();

  /// Ends the watch for rows that go away with a book or a text, and waits for
  /// the files that are being deleted.
  Future<void> close() async {
    await _gone.cancel();
    await _sweeping;
  }

  $AudioTextMapBooksTable get _books => _db.audioTextMapBooks;
  $AudioTextMapsTable get _files => _db.audioTextMaps;

  @override
  Stream<BookAudioMap?> watchMap(String bookId, {required int textWords}) {
    // Maps that did not change are neither read again nor told again.
    final known = <String, (Uint8List, AudioTextMap)>{};
    return _ticks()
        .asyncMap(
          (_) => _db.transaction(() async {
            final basis = await _clean(bookId);
            if (basis == null) return null;
            final maps = await _maps(basis, textWords, known);
            return maps.every((m) => m == null) ? null : BookAudioMap(maps);
          }),
        )
        .distinct(_same);
  }

  @override
  Stream<BookMapStatus> watchStatus(String bookId) => Stream<void>.multi((out) {
    final sources = [
      _ticks().listen(out.add, onError: out.addError, onDone: out.close),
      _db
          .tableUpdates(TableUpdateQuery.onTableName(_heardUpdate.table))
          .listen(out.add),
    ];
    out
      ..onPause = () {
        for (final s in sources) {
          s.pause();
        }
      }
      ..onResume = () {
        for (final s in sources) {
          s.resume();
        }
      }
      ..onCancel = () => [for (final s in sources) s.cancel()].wait;
  }).asyncMap((_) => status(bookId)).distinct();

  /// An event at once and after every change that can concern a map.
  Stream<void> _ticks() => _db
      .customSelect(
        'SELECT 1',
        readsFrom: {_books, _files, _db.companionTexts, _db.bookParts},
      )
      .watch();

  static bool _same(BookAudioMap? a, BookAudioMap? b) {
    if (a == null || b == null) return a == b;
    if (a.files.length != b.files.length) return false;
    for (var f = 0; f < a.files.length; f++) {
      if (!identical(a.files[f], b.files[f])) return false;
    }
    return true;
  }

  @override
  Future<BookMapStatus> status(String bookId) => _db.transaction(() async {
    final basis = await _clean(bookId);
    if (basis == null) return BookMapStatus();
    final book = await _bookRow(bookId);
    final rows = {
      for (final r in await _fileRows(bookId)) r.read(_files.partId): r,
    };
    final heard = {
      for (final file in basis.files)
        if (rows[file.id]?.read(_files.heardFile) case final name?)
          file.id: await _log.heardMs(name, durationMs: file.durationMs),
    };
    return BookMapStatus(
      refusal: MapRefusal.values.asNameMap()[book?.refusal],
      isStopped: book?.stopped ?? false,
      files: [
        for (final file in basis.files)
          if (file.durationMs == 0 ||
              (rows[file.id]?.read(_files.done) ?? false))
            FileMapStatus(
              durationMs: file.durationMs,
              heardMs: file.durationMs,
              isDone: true,
            )
          else
            FileMapStatus(
              durationMs: file.durationMs,
              heardMs: heard[file.id] ?? 0,
              isLeftOut: rows[file.id]?.read(_files.leftOut) ?? false,
            ),
      ],
    );
  });

  @override
  Future<MapBasis?> basisOf(String bookId) async {
    final text = await (_db.select(
      _db.companionTexts,
    )..where((t) => t.bookId.equals(bookId))).getSingleOrNull();
    if (text == null) return null;
    final parts =
        await (_db.select(_db.bookParts)
              ..where((t) => t.bookId.equals(bookId))
              ..orderBy([(t) => OrderingTerm.asc(t.partIndex)]))
            .get();
    if (parts.isEmpty) return null;
    return MapBasis(
      bookId: bookId,
      textId: text.id,
      textPrint: '${text.sha256}/${text.convertedVersion}',
      files: [
        for (final p in parts)
          (
            id: p.id,
            print: '${p.durationMs}/${p.sizeBytes}',
            durationMs: p.durationMs,
          ),
      ],
    );
  }

  @override
  Future<List<HeardPiece>> heard(MapBasis basis) => _db.transaction(() async {
    if (await _clean(basis.bookId) != basis) return const [];
    final names = {
      for (final r in await _fileRows(basis.bookId))
        r.read(_files.partId): r.read(_files.heardFile),
    };
    return [
      for (final (f, file) in basis.files.indexed)
        if (names[file.id] case final name?)
          ...await _log.read(name, file: f, durationMs: file.durationMs),
    ];
  });

  @override
  Future<bool> keepHeard(MapBasis basis, HeardPiece piece) async {
    final body = encodeHeardPiece(piece);
    final HeardPiece(:file, :fromMs, :toMs) = piece;
    if (fromMs < 0 || toMs <= fromMs || toMs > basis.files[file].durationMs) {
      throw ArgumentError.value(piece, 'piece', 'outside the audio');
    }
    HeardWordAppend? added;
    try {
      return await _write(basis, () async {
        final row = await _fileRow(basis, file);
        if (row.done) {
          throw ArgumentError.value(piece, 'piece', 'listened to twice');
        }
        final id = basis.files[file].id;
        final name = row.heardFile ?? _newName();
        if (row.heardFile == null || row.starts > 1) {
          await _update(
            id,
            AudioTextMapsCompanion(
              heardFile: Value(name),
              starts: Value(min(row.starts, 1)),
            ),
          );
        }
        // Last, so that after it only the commit can fail.
        added = await _log.append(
          name,
          piece,
          body,
          durationMs: basis.files[file].durationMs,
        );
        _db.notifyUpdates({_heardUpdate});
      });
    } on Object {
      if (added case final added?) {
        await _db.transaction(() => _log.takeBack(added));
      }
      rethrow;
    }
  }

  @override
  Future<bool> keepMap(
    MapBasis basis,
    BookAudioMap map, {
    Set<int> done = const {},
  }) async {
    if (map.files.length != basis.files.length) {
      throw ArgumentError.value(map, 'map', 'another number of files');
    }
    final kept = await _write(basis, () async {
      final old = {
        for (final r in await _rowsWithBody(basis.bookId)) r.partId: r,
      };
      final kept = await _maps(basis, map.textWords, {});
      final finished = [
        for (final (f, file) in basis.files.indexed)
          old[file.id]?.done ?? false ? kept[f] : null,
      ];
      final joined = joinMaps(finished, map.files);
      for (final (f, file) in basis.files.indexed) {
        if (finished[f] != null) continue;
        final next = joined[f];
        if (next == null) {
          if (done.contains(f)) {
            throw ArgumentError.value(f, 'done', 'a file without a map');
          }
          continue;
        }
        final body = encodeAudioTextMap(next);
        final isDone = done.contains(f);
        if (!isDone && _equal(body, old[file.id]?.body)) continue;
        await _fileRow(basis, f);
        await _update(
          file.id,
          AudioTextMapsCompanion(
            version: const Value(audioTextMapVersion),
            body: Value(body),
            done: Value(isDone),
            starts: isDone ? const Value(0) : const Value.absent(),
            heardFile: isDone ? const Value(null) : const Value.absent(),
          ),
        );
      }
    });
    if (done.isNotEmpty) await _sweep();
    return kept;
  }

  @override
  Future<int?> begin(MapBasis basis, int file) async {
    int? before;
    await _write(basis, () async {
      final starts = (await _fileRow(basis, file)).starts;
      await _update(
        basis.files[file].id,
        AudioTextMapsCompanion(starts: Value(starts + 1)),
      );
      before = starts;
    });
    return before;
  }

  @override
  Future<bool> paused(MapBasis basis, int file) => _write(basis, () async {
    await _fileRow(basis, file);
    await _update(
      basis.files[file].id,
      const AudioTextMapsCompanion(starts: Value(0)),
    );
  });

  @override
  Future<bool> leaveOut(MapBasis basis, int file) => _write(basis, () async {
    await _fileRow(basis, file);
    await _update(
      basis.files[file].id,
      const AudioTextMapsCompanion(leftOut: Value(true)),
    );
  });

  @override
  Future<bool> refuse(MapBasis basis, MapRefusal why) async {
    final kept = await _write(basis, () async {
      await (_db.delete(
        _files,
      )..where((t) => t.bookId.equals(basis.bookId))).go();
      await _updateBook(
        basis.bookId,
        AudioTextMapBooksCompanion(
          refusal: Value(why.name),
          refusedAudio: Value(basis.audioPrint),
        ),
      );
    });
    await _sweep();
    return kept;
  }

  @override
  Future<void> stop(String bookId) => _db.transaction(() async {
    final basis = await _clean(bookId);
    if (basis == null) return;
    await _write(
      basis,
      () => _updateBook(
        bookId,
        const AudioTextMapBooksCompanion(stopped: Value(true)),
      ),
    );
  });

  @override
  Future<void> askAgain(String bookId) => _db.transaction(() async {
    await _updateBook(
      bookId,
      const AudioTextMapBooksCompanion(
        stopped: Value(false),
        refusal: Value(null),
        refusedAudio: Value(null),
      ),
    );
    await (_db.update(_files)..where((t) => t.bookId.equals(bookId))).write(
      const AudioTextMapsCompanion(leftOut: Value(false), starts: Value(0)),
    );
  });

  @override
  Future<void> forgetUnfinished() async {
    await (_db.delete(_files)..where((t) => t.done.not())).go();
    await _sweep();
  }

  @override
  Future<void> cleanUp() async {
    final ids = _db.selectOnly(_books)..addColumns([_books.bookId]);
    for (final row in await ids.get()) {
      await _db.transaction(() => _clean(row.read(_books.bookId)!));
    }
    await _sweep();
  }

  /// Deletes the files that no row names. In a transaction, so that nobody
  /// makes a file meanwhile. What cannot be deleted now is never read and goes
  /// at the next time.
  Future<void> _sweep() {
    final sweep = _deleteUnnamed();
    _sweeping = [_sweeping, sweep].wait;
    return sweep;
  }

  Future<void> _deleteUnnamed() async {
    try {
      if ((await _words.names()).isEmpty) return;
      await _db.transaction(() async {
        final rows = _db.selectOnly(_files)
          ..addColumns([_files.heardFile])
          ..where(_files.heardFile.isNotNull());
        final named = {
          for (final r in await rows.get()) r.read(_files.heardFile)!,
        };
        _log.keepOnly(named);
        for (final name in await _words.names()) {
          if (named.contains(name)) continue;
          try {
            await _words.delete(name);
          } on Object {
            continue;
          }
        }
      });
    } on Object {
      return;
    }
  }

  /// 128 random bits.
  String _newName() => [
    for (var i = 0; i < 16; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();

  /// Removes what is out of date of [bookId] and gives what it has now. Reads
  /// no map and no words.
  Future<MapBasis?> _clean(String bookId) async {
    final basis = await basisOf(bookId);
    final book = await _bookRow(bookId);
    if (book == null) return basis;
    if (basis == null ||
        book.textId != basis.textId ||
        book.textPrint != basis.textPrint) {
      await (_db.delete(_books)..where((t) => t.bookId.equals(bookId))).go();
      return basis;
    }
    if (book.refusedAudio != null && book.refusedAudio != basis.audioPrint) {
      await _updateBook(
        bookId,
        const AudioTextMapBooksCompanion(
          refusal: Value(null),
          refusedAudio: Value(null),
        ),
      );
    }
    final prints = {for (final f in basis.files) f.id: f.print};
    for (final row in await _fileRows(bookId)) {
      final id = row.read(_files.partId)!;
      final version = row.read(_files.version);
      if (prints[id] != row.read(_files.audioPrint)) {
        await _deleteFile(id);
      } else if (version != null && version != audioTextMapVersion) {
        await _dropMap(id, done: row.read(_files.done)!);
      }
    }
    return basis;
  }

  /// The maps of [basis], null where there is none or a damaged one, which is
  /// removed. [known] has those read before, by file.
  Future<List<AudioTextMap?>> _maps(
    MapBasis basis,
    int textWords,
    Map<String, (Uint8List, AudioTextMap)> known,
  ) async {
    final rows = {
      for (final r in await _rowsWithBody(basis.bookId)) r.partId: r,
    };
    final maps = List<AudioTextMap?>.filled(basis.files.length, null);
    var last = 0;
    for (final (f, file) in basis.files.indexed) {
      final row = rows[file.id];
      if (row == null) continue;
      final body = row.body!;
      AudioTextMap? map;
      if (known[file.id] case (final bytes, final before)
          when before.textWords == textWords && _equal(bytes, body)) {
        map = before;
      } else {
        try {
          map = decodeAudioTextMap(
            body,
            textWords: textWords,
            durationMs: file.durationMs,
          );
        } on MapFormatException {
          map = null;
        }
      }
      if (map == null || (firstWordOf(map) ?? last + 1) <= last) {
        await _dropMap(file.id, done: row.done);
        continue;
      }
      last = lastWordOf(map) ?? last;
      known[file.id] = (body, map);
      maps[f] = map;
    }
    return maps;
  }

  /// A file that was done is listened to again; of one in part the words heard
  /// stay, and its map is made from them.
  Future<void> _dropMap(String id, {required bool done}) => done
      ? _deleteFile(id)
      : _update(
          id,
          const AudioTextMapsCompanion(version: Value(null), body: Value(null)),
        );

  /// Runs [write] when the book still is what [basis] says.
  Future<bool> _write(MapBasis basis, Future<void> Function() write) =>
      _db.transaction(() async {
        if (await _clean(basis.bookId) != basis) return false;
        if (await _bookRow(basis.bookId) == null) {
          await _db
              .into(_books)
              .insert(
                AudioTextMapBooksCompanion.insert(
                  bookId: basis.bookId,
                  textId: basis.textId,
                  textPrint: basis.textPrint,
                ),
              );
        }
        await write();
        return true;
      });

  Future<AudioTextMapBookRow?> _bookRow(String bookId) => (_db.select(
    _books,
  )..where((t) => t.bookId.equals(bookId))).getSingleOrNull();

  Future<void> _updateBook(String bookId, AudioTextMapBooksCompanion to) =>
      (_db.update(_books)..where((t) => t.bookId.equals(bookId))).write(to);

  /// The rows of the files of [bookId] without their maps.
  Future<List<TypedResult>> _fileRows(String bookId) =>
      (_db.selectOnly(_files)
            ..addColumns([
              _files.partId,
              _files.audioPrint,
              _files.done,
              _files.leftOut,
              _files.version,
              _files.heardFile,
            ])
            ..where(_files.bookId.equals(bookId)))
          .get();

  Future<List<AudioTextMapRow>> _rowsWithBody(String bookId) => (_db.select(
    _files,
  )..where((t) => t.bookId.equals(bookId) & t.body.isNotNull())).get();

  /// How often file [file] was begun, whether it is done and where its words
  /// are; its row is made when there is none.
  Future<({int starts, bool done, String? heardFile})> _fileRow(
    MapBasis basis,
    int file,
  ) async {
    final (:id, :print, durationMs: _) = basis.files[file];
    final row =
        await (_db.selectOnly(_files)
              ..addColumns([_files.starts, _files.done, _files.heardFile])
              ..where(_files.partId.equals(id)))
            .getSingleOrNull();
    if (row != null) {
      return (
        starts: row.read(_files.starts)!,
        done: row.read(_files.done)!,
        heardFile: row.read(_files.heardFile),
      );
    }
    await _db
        .into(_files)
        .insert(
          AudioTextMapsCompanion.insert(
            partId: id,
            bookId: basis.bookId,
            audioPrint: print,
          ),
        );
    return (starts: 0, done: false, heardFile: null);
  }

  Future<void> _update(String id, AudioTextMapsCompanion to) =>
      (_db.update(_files)..where((t) => t.partId.equals(id))).write(to);

  Future<void> _deleteFile(String id) =>
      (_db.delete(_files)..where((t) => t.partId.equals(id))).go();

  static bool _equal(Uint8List a, Uint8List? b) {
    if (b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
