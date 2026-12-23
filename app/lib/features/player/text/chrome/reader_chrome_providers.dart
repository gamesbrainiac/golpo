import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/text/reader/reader_source.dart';
import 'package:golpo_core/golpo_core.dart';

// What the composed reader (add-companion-texts task 2.14) reads from the app,
// each behind a provider tests replace: the book's linked text, the function
// that opens it and the reading position store.

/// The text linked to a book, as the reader needs it.
final class ReaderLink {
  const ReaderLink({required this.textId, required this.title});

  final String textId;
  final String title;

  @override
  bool operator ==(Object other) =>
      other is ReaderLink && other.textId == textId && other.title == title;

  @override
  int get hashCode => Object.hash(textId, title);
}

/// The text linked to the book [bookId], live; null when there is none (also
/// when the companion text service cannot be built).
final readerLinkProvider = StreamProvider.autoDispose
    .family<ReaderLink?, String>((ref, bookId) async* {
      final CompanionTextComposition composition;
      try {
        composition = await ref.watch(companionTextCompositionProvider.future);
      } on Object {
        yield null;
        return;
      }
      Future<ReaderLink?> read() async {
        final link = await composition.service.linkOf(bookId);
        return link == null
            ? null
            : ReaderLink(textId: link.id, title: link.title);
      }

      var last = await read();
      yield last;
      await for (final _ in composition.changes) {
        final next = await read();
        if (next == last) continue;
        last = next;
        yield next;
      }
    });

/// Builds the [ReaderOpen] of a text id: the real opener's.
final readerOpenFactoryProvider =
    FutureProvider<ReaderOpen Function(String textId)>((ref) async {
      final opener = await ref.watch(companionTextOpenerProvider.future);
      return (String textId) => readerOpenWith(opener, textId);
    });

/// Where a book's reading position is kept.
abstract interface class ReaderPositions {
  /// The place to open [textId] of [bookId] at, fitted to [source].
  Future<TextLocation> restore(
    String bookId,
    String textId,
    ReaderTextSource source,
  );

  /// Whether the place saved for [bookId] was saved while the reader was not
  /// following the audio (task 3.11).
  Future<bool> savedWhileFree(String bookId);

  /// Records whether the place being saved for [bookId] is a free one.
  Future<void> setSavedWhileFree(String bookId, {required bool free});

  /// A saver for the text, which starts from [restored].
  ReaderPositionSession session(
    String bookId,
    String textId,
    TextLocation restored,
  );
}

/// Saves the places one open reader reports.
abstract interface class ReaderPositionSession {
  /// The reader shows [location] now.
  void update(TextLocation location);

  /// Saves the newest place now.
  Future<void> flush(ReadingSaveTrigger trigger);

  /// Saves the newest place and ignores further updates.
  Future<void> close();
}

/// [ReaderPositions] over the library database.
final class StoreReaderPositions implements ReaderPositions {
  StoreReaderPositions(this._store, [this._clock = const SystemClock()]);

  final ReadingPositionStore _store;
  final Clock _clock;

  @override
  Future<TextLocation> restore(
    String bookId,
    String textId,
    ReaderTextSource source,
  ) => _store.restore(
    bookId,
    textId,
    manifest: source.manifest,
    loadChapter: source.loadChapter,
  );

  @override
  Future<bool> savedWhileFree(String bookId) => _store.savedWhileFree(bookId);

  @override
  Future<void> setSavedWhileFree(String bookId, {required bool free}) =>
      _store.setSavedWhileFree(bookId, free: free);

  @override
  ReaderPositionSession session(
    String bookId,
    String textId,
    TextLocation restored,
  ) => _StoreSession(
    ReadingPositionSaver(
      store: _store,
      clock: _clock,
      bookId: bookId,
      textId: textId,
      saved: restored,
    ),
  );
}

final class _StoreSession implements ReaderPositionSession {
  _StoreSession(this._saver);

  final ReadingPositionSaver _saver;

  @override
  void update(TextLocation location) => _saver.update(location);

  @override
  Future<void> flush(ReadingSaveTrigger trigger) => _saver.flush(trigger);

  @override
  Future<void> close() => _saver.dispose();
}

/// The reading positions of this scope.
final readerPositionsProvider = FutureProvider<ReaderPositions>((ref) async {
  final database = await ref.watch(libraryDatabaseProvider.future);
  return StoreReaderPositions(ReadingPositionStore(database: database));
});
