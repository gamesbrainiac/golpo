/// "Find missing details" for one book, a selection or the whole library
/// (complete-book-details task 3.2; design D4 and D5).
///
/// Books are looked up one at a time, only with the plugins the user was told
/// about, and only after the user started it. A plugin that asks to wait is
/// waited for. The books and how far the search is are kept in the library's
/// `settings` table ([detailsSearchBooksKey], [detailsSearchProgressKey]; not
/// backed up), so a search goes on after a restart, unless the user stopped
/// it. The keys hold ids only, never a title.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/enrichment/details_lookup_port.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show BookLookup, BookLookupOutcome;

/// The setting with the books of the search and the plugins it may ask.
/// Written when a search starts or gets more books.
const detailsSearchBooksKey = 'details.search.books';

/// The setting with how far the search is. Written after every book.
const detailsSearchProgressKey = 'details.search.progress';

/// Rest between two books, so playback and the screen keep their turn.
const detailsSearchPause = Duration(milliseconds: 100);

/// Books in a row without any answer after which the search stops by itself
/// instead of going through the whole library without a connection.
const detailsSearchMaxFailures = 3;

/// How often in a row one plugin is waited for before it is left out for the
/// rest of the search.
const detailsSearchMaxWaits = 5;

enum DetailsSearchPhase {
  /// No search, or its result was closed.
  none,
  running,
  stopped,
  finished,
}

/// Why a search stopped before its end.
enum DetailsSearchStop {
  /// The user stopped it.
  user,

  /// No plugin answered for several books in a row.
  noAnswer,

  /// None of its plugins can be asked: turned off, removed, not signed in or
  /// asking to wait again and again.
  noSource,
}

@immutable
final class DetailsSearchState {
  const DetailsSearchState({
    this.phase = DetailsSearchPhase.none,
    this.books = const [],
    this.done = const [],
    this.sources = const {},
    this.signIn = const {},
    this.leftOut = const {},
    this.waiting,
    this.stop,
  });

  final DetailsSearchPhase phase;

  /// The ids of the books, in the order they are looked up.
  final List<String> books;

  /// How the first [done] of [books] ended.
  final List<BookLookupOutcome> done;

  /// The plugins the user was told about: display name by id.
  final Map<String, String> sources;

  /// Plugins of [sources] that need the user to sign in.
  final Set<String> signIn;

  /// Plugins of [sources] that asked to wait too often.
  final Set<String> leftOut;

  /// The plugin being waited for and until when.
  final ({String pluginId, DateTime until})? waiting;

  /// Set while [phase] is stopped.
  final DetailsSearchStop? stop;

  bool get running => phase == DetailsSearchPhase.running;

  String nameOf(String pluginId) => sources[pluginId] ?? pluginId;

  /// The books that ended with [outcome]. A book that is in the search twice
  /// counts once, as it ended last.
  List<String> withOutcome(BookLookupOutcome outcome) {
    final last = {for (var i = 0; i < done.length; i++) books[i]: done[i]};
    return [
      for (final MapEntry(:key, :value) in last.entries)
        if (value == outcome) key,
    ];
  }

  DetailsSearchState copyWith({
    DetailsSearchPhase? phase,
    List<String>? books,
    List<BookLookupOutcome>? done,
    Map<String, String>? sources,
    Set<String>? signIn,
    Set<String>? leftOut,
    ({String pluginId, DateTime until})? Function()? waiting,
    DetailsSearchStop? Function()? stop,
  }) => DetailsSearchState(
    phase: phase ?? this.phase,
    books: books ?? this.books,
    done: done ?? this.done,
    sources: sources ?? this.sources,
    signIn: signIn ?? this.signIn,
    leftOut: leftOut ?? this.leftOut,
    waiting: waiting == null ? this.waiting : waiting(),
    stop: stop == null ? this.stop : stop(),
  );
}

/// The search for missing details; there is one at a time.
final detailsSearchProvider =
    NotifierProvider<DetailsSearch, DetailsSearchState>(DetailsSearch.new);

class DetailsSearch extends Notifier<DetailsSearchState> {
  Future<void>? _loaded;
  bool _looping = false;
  Completer<void>? _wait;

  @override
  DetailsSearchState build() {
    ref.onDispose(_wake);
    return const DetailsSearchState();
  }

  /// Reads the search of the last run and goes on with it when it was neither
  /// finished nor stopped by the user. Called after the first frame; the
  /// database waits for that as well. Never throws.
  Future<void> resume() => _loaded ??= _load();

  /// Looks up [bookIds] with [sources]. While a search runs they are added to
  /// it; otherwise they replace the last one.
  Future<void> start(
    List<String> bookIds,
    List<DetailSourcePlugin> sources,
  ) async {
    await resume();
    if (!ref.mounted || bookIds.isEmpty) return;
    final names = {for (final s in sources) s.id: s.name};
    if (state.running) {
      final waiting = state.books.skip(state.done.length).toSet();
      state = state.copyWith(
        books: [
          ...state.books,
          for (final id in bookIds)
            if (!waiting.contains(id)) id,
        ],
        sources: {...state.sources, ...names},
      );
    } else {
      state = DetailsSearchState(
        phase: DetailsSearchPhase.running,
        books: [...bookIds],
        sources: names,
      );
    }
    await _saveBooks();
    await _saveProgress();
    _loop();
  }

  /// Looks up no further book. What was found stays, also what the lookup
  /// that is on its way still finds.
  Future<void> stop() => _stop(DetailsSearchStop.user);

  /// Goes on with a stopped search, asking every plugin again.
  Future<void> goOn() async {
    if (state.phase != DetailsSearchPhase.stopped) return;
    state = state.copyWith(
      phase: DetailsSearchPhase.running,
      stop: () => null,
      signIn: const {},
      leftOut: const {},
    );
    _loop();
    await _saveProgress();
  }

  /// Looks the books up again that got no answer.
  Future<void> tryFailedAgain() => start(
    state.withOutcome(BookLookupOutcome.failed),
    [for (final s in state.sources.entries) (id: s.key, name: s.value)],
  );

  /// Forgets a search that is not running.
  Future<void> close() async {
    if (state.running) return;
    state = const DetailsSearchState();
    await _write((settings) async {
      await settings.remove(detailsSearchBooksKey);
      await settings.remove(detailsSearchProgressKey);
    });
  }

  /// The user chose a match for [bookId].
  Future<void> chosen(String bookId) async {
    state = state.copyWith(
      done: [
        for (var i = 0; i < state.done.length; i++)
          state.books[i] == bookId ? BookLookupOutcome.filled : state.done[i],
      ],
    );
    await _saveProgress();
  }

  // One loop at most: a search that is stopped and started again while a
  // lookup is on its way is carried on by the same one.
  void _loop() {
    if (_looping) return;
    _looping = true;
    unawaited(
      _run().then(
        (_) {
          _looping = false;
          // Started again while the last step was being written down.
          if (ref.mounted && state.running) _loop();
        },
        onError: (Object _) {
          _looping = false;
          if (ref.mounted) unawaited(_stop(DetailsSearchStop.noSource));
        },
      ),
    );
  }

  Future<void> _run() async {
    var failures = 0;
    var waits = 0;
    while (ref.mounted && state.running) {
      final at = state.done.length;
      if (at >= state.books.length) {
        state = state.copyWith(phase: DetailsSearchPhase.finished);
        return;
      }
      final id = state.books[at];
      final BookLookup result;
      try {
        final port = await readyDetailsLookupPort(ref);
        final usable = {for (final s in await port.sources()) s.id};
        if (!ref.mounted || !state.running) return;
        final ask = usable
            .intersection(state.sources.keys.toSet())
            .difference(state.signIn)
            .difference(state.leftOut);
        if (ask.isEmpty) return await _stop(DetailsSearchStop.noSource);
        result = await port.findMissing(id, only: ask);
      } on Object {
        if (!ref.mounted) return;
        return _stop(DetailsSearchStop.noSource);
      }
      if (!ref.mounted) return;
      // Closed, or another search was started, while the lookup was on its way.
      if (state.done.length != at || state.books.elementAtOrNull(at) != id) {
        continue;
      }
      if (result.signInNeeded.isNotEmpty) {
        state = state.copyWith(
          signIn: {...state.signIn, ...result.signInNeeded},
        );
      }
      if (result.wait case (:final pluginId, :final time)) {
        if (++waits > detailsSearchMaxWaits) {
          waits = 0;
          state = state.copyWith(leftOut: {...state.leftOut, pluginId});
        } else if (state.running) {
          await _waitFor(pluginId, time);
        }
        continue;
      }
      waits = 0;
      final outcome = result.outcome!;
      failures = outcome == BookLookupOutcome.failed ? failures + 1 : 0;
      state = state.copyWith(done: [...state.done, outcome]);
      if (failures >= detailsSearchMaxFailures &&
          state.running &&
          state.done.length < state.books.length) {
        // Going on starts with the books that got no answer.
        state = state.copyWith(
          done: state.done.sublist(0, state.done.length - failures),
        );
        return _stop(DetailsSearchStop.noAnswer);
      }
      if (state.done.length == state.books.length) {
        state = state.copyWith(
          phase: DetailsSearchPhase.finished,
          stop: () => null,
        );
      }
      await _saveProgress();
      if (ref.mounted && state.running) {
        await Future<void>.delayed(detailsSearchPause);
      }
    }
  }

  /// Waits [time] for [pluginId], or until the search is stopped.
  Future<void> _waitFor(String pluginId, Duration time) async {
    final length = time > Duration.zero ? time : const Duration(seconds: 1);
    state = state.copyWith(
      waiting: () => (pluginId: pluginId, until: DateTime.now().add(length)),
    );
    final wait = _wait = Completer<void>();
    final timer = Timer(length, _wake);
    await wait.future;
    timer.cancel();
    if (ref.mounted) state = state.copyWith(waiting: () => null);
  }

  void _wake() {
    final wait = _wait;
    _wait = null;
    wait?.complete();
  }

  Future<void> _stop(DetailsSearchStop reason) async {
    if (!state.running) return;
    state = state.copyWith(
      phase: DetailsSearchPhase.stopped,
      stop: () => reason,
    );
    _wake();
    await _saveProgress();
  }

  Future<void> _load() async {
    try {
      final settings = await _settings();
      final books = await settings.getString(detailsSearchBooksKey);
      final progress = await settings.getString(detailsSearchProgressKey);
      if (!ref.mounted || books == null) return;
      final saved = _decode(books, progress);
      if (saved == null || saved.books.isEmpty) return;
      state = saved;
      if (state.running) _loop();
    } on Object {
      // Without the library there is nothing to look up either.
      _loaded = null;
    }
  }

  // One letter a book: this is written after every one of them.
  static const _letters = {
    BookLookupOutcome.filled: 'f',
    BookLookupOutcome.needsChoice: 'c',
    BookLookupOutcome.nothingFound: 'n',
    BookLookupOutcome.nothingMissing: 'k',
    BookLookupOutcome.failed: 'x',
    BookLookupOutcome.gone: 'g',
  };

  static DetailsSearchState? _decode(String books, String? progress) {
    try {
      final b = jsonDecode(books) as Map<String, Object?>;
      final p = progress == null
          ? const <String, Object?>{}
          : jsonDecode(progress) as Map<String, Object?>;
      final ids = (b['books']! as List<Object?>).cast<String>().toList();
      final done = [
        for (final letter in (p['done'] as String? ?? '').split(''))
          _letters.keys.firstWhere((o) => _letters[o] == letter),
      ];
      if (done.length > ids.length) return null;
      final stopped = p['stopped'] == true;
      return DetailsSearchState(
        phase: done.length == ids.length
            ? DetailsSearchPhase.finished
            : stopped
            ? DetailsSearchPhase.stopped
            : DetailsSearchPhase.running,
        stop: stopped ? DetailsSearchStop.user : null,
        books: ids,
        done: done,
        sources: (b['sources']! as Map<String, Object?>).cast<String, String>(),
        signIn: {...(p['signIn'] as List<Object?>? ?? const []).cast<String>()},
      );
    } on Object {
      // Written by another version, or damaged.
      return null;
    }
  }

  Future<void> _saveBooks() {
    final text = jsonEncode({'books': state.books, 'sources': state.sources});
    return _write((s) => s.setString(detailsSearchBooksKey, text));
  }

  Future<void> _saveProgress() {
    if (state.phase == DetailsSearchPhase.none) return Future.value();
    final text = jsonEncode({
      'done': [for (final o in state.done) _letters[o]].join(),
      'signIn': [...state.signIn],
      // Any other reason is tried again on the next start.
      'stopped': state.stop == DetailsSearchStop.user,
    });
    return _write((s) => s.setString(detailsSearchProgressKey, text));
  }

  // Writes one after the other, in the order they were asked for.
  Future<void> _writes = Future.value();

  Future<void> _write(Future<void> Function(SettingsStore) write) =>
      _writes = _writes.then((_) async {
        if (!ref.mounted) return;
        try {
          await write(await _settings());
        } on Object {
          // The search goes on; only a restart would not know how far it is.
        }
      });

  Future<SettingsStore> _settings() async =>
      DriftSettingsStore(await ref.read(libraryDatabaseProvider.future));
}

/// The ids of [items] that are books and of all books in those that are
/// folders, in order.
Future<List<String>> booksAmong(
  LibraryRepository library,
  Iterable<LibraryItem> items,
) async => [
  for (final item in items)
    if (item is LibraryBook)
      item.id
    else
      ...await booksAmong(library, await library.listChildren(item.id)),
];
