import 'dart:async';

import '../../../playback/clock.dart';
import '../model/text_position.dart';
import 'reading_position_store.dart';

/// Why the reader asks for an immediate save.
enum ReadingSaveTrigger {
  /// A scroll came to rest.
  scrollEnd,

  /// The user left the Text tab.
  tabLeave,

  /// The app went to the background.
  background,

  /// The reader is closing.
  close,
}

/// Persists the reader's position for one (book, text) pair.
///
/// The reader reports every place it shows with [update]; a save follows
/// [debounce] after the last update. [flush] saves at once (scroll end, tab
/// leave, background, close). Nothing is written when the place equals the
/// last one saved. At most one write runs; a flush during a write waits for it
/// and then writes any newer place. A failed write is kept for the next event
/// and never throws into the UI. After [dispose] (which flushes) updates are
/// ignored.
final class ReadingPositionSaver {
  /// A saver for [textId] of [bookId]. [saved] is the place already stored
  /// (what [ReadingPositionStore.restore] returned), so showing it again
  /// writes nothing.
  ReadingPositionSaver({
    required this._store,
    required this._clock,
    required this.bookId,
    required this.textId,
    TextLocation? saved,
    this.debounce = const Duration(seconds: 2),
  }) : _written = saved;

  /// The audiobook.
  final String bookId;

  /// The linked text the positions belong to.
  final String textId;

  /// Quiet time after the last update before a save.
  final Duration debounce;

  final ReadingPositionStore _store;
  final Clock _clock;

  TextLocation? _latest;
  TextLocation? _written;
  Timer? _timer;
  Future<void>? _running;
  bool _closed = false;

  /// Reports the place the reader shows now.
  void update(TextLocation location) {
    if (_closed) return;
    _latest = location;
    _timer?.cancel();
    _timer = null;
    if (location == _written) return;
    _timer = _clock.schedule(debounce, () {
      _timer = null;
      unawaited(_flush());
    });
  }

  /// Saves the newest place now. Completes when it was written, found
  /// unchanged or failed; never throws.
  Future<void> flush(ReadingSaveTrigger trigger) => _flush();

  /// Saves the newest place, then ignores further updates. Idempotent.
  Future<void> dispose() {
    final done = _flush();
    _closed = true;
    return done;
  }

  Future<void> _flush() {
    _timer?.cancel();
    _timer = null;
    return _running ??= _drain();
  }

  Future<void> _drain() async {
    // Never finish synchronously: `_running` is assigned after this returns.
    await null;
    try {
      while (_latest != null && _latest != _written) {
        final target = _latest!;
        try {
          // False: the text is no longer linked; there is nothing to keep.
          await _store.write(bookId, textId, target);
        } on Object {
          return; // Written again by the next event.
        }
        _written = target;
      }
    } finally {
      _running = null;
    }
  }
}
