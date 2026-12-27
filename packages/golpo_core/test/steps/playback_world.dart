/// Real playback-engine steps on the playback fakes.
///
/// Each scenario gets a [PlaybackWorld]: a real [PlaybackEngine] on the fake
/// backend, store, book source and clock. No real time passes.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

import 'downloads_steps.dart'
    show expectDownloadNextFileStarted, hasDownloadManager;
import 'registry.dart';

/// The engine and fakes of one scenario, created on first use.
final class PlaybackWorld {
  PlaybackWorld._();

  /// The world of [ctx].
  static PlaybackWorld of(ScenarioContext ctx) =>
      (ctx.state['playbackWorld'] ??= PlaybackWorld._()) as PlaybackWorld;

  /// The world of [ctx] if a playback step already created it.
  static PlaybackWorld? existing(ScenarioContext ctx) =>
      ctx.state['playbackWorld'] as PlaybackWorld?;

  /// The book every step talks about.
  static const bookId = 'book';

  /// The scenario's clock; only [advance] moves it.
  final clock = FakeClock();

  /// The scenario's book source.
  final source = FakeBookSource();

  /// The scenario's play queue (given to the engine, so a step can queue a
  /// book before the engine exists).
  final queue = PlayQueue();

  /// The book the queue and end-of-book steps play; [bookId] unless a step
  /// names another.
  String currentId = bookId;

  /// The scenario's persisted playback settings.
  final settings = InMemoryPlaybackSettingsStore();

  /// The scenario's bookmarks (the book is known to the fake store); the
  /// engine adds its automatic bookmarks here.
  final bookmarkStore = FakeBookmarkStore([bookId]);

  /// The service over [bookmarkStore].
  late final bookmarks = BookmarkService(bookmarkStore, clock: clock);

  /// The scenario's platform audio session (the engine activates it before
  /// sound starts).
  final session = FakeAudioSessionPort();

  /// Whether the platform has volume boost (Android); steps set it before
  /// the book is defined.
  bool supportsBoost = true;

  /// Puts something between the engine and the fake player (the Cast
  /// scenarios: an `OutputAudioBackend`); set before the book is defined.
  AudioBackend Function(FakeAudioBackend player)? wrapBackend;

  final Map<String, Duration> _decodedDurations = {};

  FakeAudioBackend? _backend;
  FakePlaybackStore? _store;
  PlaybackEngine? _engine;
  bool _loaded = false;

  /// Positions reported by the engine since [record] was called.
  final List<Duration> recorded = [];

  /// A position remembered between steps.
  Duration? remembered;

  /// A file index remembered between steps.
  int? rememberedFile;

  /// The state speed and the backend speed seen while a book played.
  final Map<String, (double, double)> playedAt = {};

  /// The engine, or null before a book was defined.
  PlaybackEngine? get maybeEngine => _engine;

  /// The fake backend.
  FakeAudioBackend get backend => _need(_backend);

  /// The fake store.
  FakePlaybackStore get store => _need(_store);

  /// The engine under test.
  PlaybackEngine get engine => _need(_engine);

  /// The engine's current state.
  PlaybackState get state => engine.state;

  T _need<T>(T? value) {
    if (value == null) throw StateError('No book was set up.');
    return value;
  }

  /// Sets up the book with [stored] file durations (the library's
  /// metadata). [decoded] overrides what the backend decodes per file.
  /// [ids] names more books of the same shape (the speed scenarios use two).
  void defineBook(
    List<Duration> stored, {
    Map<int, Duration> decoded = const {},
    List<PlayableChapter> chapters = const [],
    List<String> ids = const [bookId],
    Set<int>? available,
    String extension = 'mp3',
  }) {
    final durations = <String, Duration>{};
    for (final id in ids) {
      final files = [
        for (var i = 0; i < stored.length; i++)
          PlayableFile(
            index: i,
            location: '/books/$id/${i + 1}.$extension',
            duration: stored[i],
          ),
      ];
      source.add(
        PlayableBook(
          id: id,
          title: 'A book',
          author: 'Author',
          files: files,
          chapters: chapters,
        ),
        available: available,
      );
      for (final f in files) {
        durations[f.location] = decoded[f.index] ?? f.duration;
      }
    }
    _decodedDurations
      ..clear()
      ..addAll(durations);
    final total = stored.fold(Duration.zero, (a, b) => a + b).inMilliseconds;
    // Positions are durable only once flushed, like the library store.
    _store = FakePlaybackStore(clock, {
      for (final id in ids) id: total,
    }, deferPositions: true);
    _buildEngine();
  }

  /// A fresh backend and engine on the scenario's shared store, settings and
  /// source.
  void _buildEngine() {
    final backend = _backend = FakeAudioBackend(
      clock,
      durations: _decodedDurations,
      maxVolume: supportsBoost ? 3.0 : 1.0,
    );
    _engine = PlaybackEngine(
      backend: wrapBackend?.call(backend) ?? backend,
      store: store,
      source: source,
      clock: clock,
      settings: settings,
      bookmarks: bookmarks,
      queue: queue,
      capabilities: PlaybackCapabilities(supportsVolumeBoost: supportsBoost),
      activateSession: session.activate,
    );
  }

  /// Simulates an app restart: the engine and backend are new, the persisted
  /// store and settings are the same.
  Future<void> restart() async {
    await _engine?.dispose();
    _loaded = false;
    _buildEngine();
  }

  /// Simulates the death of the process: no timer of the old engine fires
  /// again, unflushed positions are lost, and a new engine and backend start
  /// over what was durable. The old engine is dropped without pause or
  /// dispose.
  void crash() {
    clock.cancelAllTimers();
    _store = store.afterCrash();
    _loaded = false;
    _buildEngine();
  }

  /// Defines a one-hour single-file book unless one exists.
  void ensureBook() {
    if (_engine == null) defineBook(const [Duration(hours: 1)]);
  }

  /// Loads the book once.
  Future<void> ensureLoaded() async {
    ensureBook();
    if (_loaded) return;
    _loaded = true;
    await engine.load(bookId);
    if (!openFails) expect(state.status, PlaybackStatus.ready);
  }

  /// Set by steps that make the first load end in an error state.
  bool openFails = false;

  /// Loads if needed and plays.
  Future<void> play() async {
    await ensureLoaded();
    await engine.play();
    await pumpEventQueue();
  }

  /// Pauses.
  Future<void> pause() async {
    await engine.pause();
    await pumpEventQueue();
  }

  /// Loads if needed and seeks to [to].
  Future<void> seek(Duration to) async {
    await ensureLoaded();
    await engine.seek(to);
    await pumpEventQueue();
  }

  /// Loads [id] (replacing the current book) and plays it.
  Future<void> playBook(String id) async {
    await engine.load(id);
    expect(state.status, PlaybackStatus.ready, reason: '$state');
    await engine.play();
    await pumpEventQueue();
  }

  /// Lets [by] of wall-clock time pass.
  Future<void> advance(Duration by) async {
    clock.advance(by);
    await pumpEventQueue();
  }

  /// Starts collecting every reported position into [recorded].
  void record() => engine.states.listen((s) => recorded.add(s.position));
}

/// Parses `m:ss` or `h:mm:ss`.
Duration parseClock(String text) {
  final parts = text.split(':').map(int.parse).toList();
  return switch (parts) {
    [final m, final s] => Duration(minutes: m, seconds: s),
    [final h, final m, final s] => Duration(hours: h, minutes: m, seconds: s),
    _ => throw FormatException('Not m:ss or h:mm:ss', text),
  };
}

PlaybackWorld _w(ScenarioContext ctx) => PlaybackWorld.of(ctx);

Duration _clockArg(List<Object?> args, [int i = 0]) =>
    parseClock(args[i]! as String);

void _expectPlaying(PlaybackWorld w) {
  expect(w.state.status, PlaybackStatus.playing);
  expect(w.backend.status.isSounding, isTrue);
}

void _expectPaused(PlaybackWorld w) {
  expect(w.state.status, PlaybackStatus.paused);
  expect(w.backend.status.playing, isFalse);
}

/// Play, pause, resume, seek and scrub.
void registerPlaybackTransportSteps(StepRegistry registry) {
  registry
    ..given('a book with a saved position of {string}', (ctx, args) async {
      final world = _w(ctx)..ensureBook();
      await world.store.savePosition(
        PlaybackWorld.bookId,
        _clockArg(args).inMilliseconds,
      );
    })
    ..given('a book that has never been played', (ctx, args) {
      _w(ctx).ensureBook();
    })
    ..given('a book is playing', (ctx, args) async {
      final world = _w(ctx);
      await world.play();
      await world.advance(const Duration(seconds: 3));
      _expectPlaying(world);
    })
    ..given('a book is paused', (ctx, args) async {
      final world = _w(ctx);
      await world.play();
      await world.advance(const Duration(seconds: 3));
      await world.pause();
      _expectPaused(world);
    })
    ..given('a book of duration {string}', (ctx, args) async {
      // Playing, so reaching the end shows the end-of-book behaviour.
      final world = _w(ctx)..defineBook([_clockArg(args)]);
      await world.play();
      expect(world.state.total, _clockArg(args));
    })
    ..when('the user taps play', (ctx, args) => _w(ctx).play())
    ..when('the user pauses', (ctx, args) async {
      final world = _w(ctx);
      world.remembered = world.state.position;
      await world.pause();
    })
    ..when(
      'the user drags the scrubber to {string}',
      (ctx, args) => _w(ctx).seek(_clockArg(args)),
    )
    ..when(
      'the user seeks to {string}',
      (ctx, args) => _w(ctx).seek(_clockArg(args)),
    )
    ..when(
      'a seek to {string} is requested',
      (ctx, args) => _w(ctx).seek(_clockArg(args)),
    )
    ..then('playback starts at {string}', (ctx, args) {
      final world = _w(ctx);
      _expectPlaying(world);
      expect(world.state.position, _clockArg(args));
    })
    ..then('playback continues from {string}', (ctx, args) async {
      final world = _w(ctx);
      final at = _clockArg(args);
      _expectPlaying(world);
      expect(world.state.position, at);
      await world.advance(const Duration(seconds: 1));
      expect(world.state.position, at + const Duration(seconds: 1));
    })
    ..then('playback stops', (ctx, args) {
      // Paused by the user, or stopped at the end of the book.
      final world = _w(ctx);
      if (world.state.status == PlaybackStatus.completed) {
        expect(world.backend.status.playing, isFalse);
      } else {
        _expectPaused(world);
      }
    })
    ..then('playback stays paused', (ctx, args) async {
      final world = _w(ctx);
      _expectPaused(world);
      final at = world.state.position;
      await world.advance(const Duration(seconds: 5));
      _expectPaused(world);
      expect(world.state.position, at);
    })
    ..then('the position is unchanged', (ctx, args) async {
      final world = _w(ctx);
      final at = world.remembered!;
      expect(world.state.position, at);
      await world.advance(const Duration(seconds: 5));
      expect(world.state.position, at);
      final saved = await world.store.load(PlaybackWorld.bookId);
      expect(saved!.positionMs, at.inMilliseconds);
    })
    ..then('the position becomes {string}', (ctx, args) {
      expect(_w(ctx).state.position, _clockArg(args));
    })
    ..then('the end-of-book behaviour applies', (ctx, args) async {
      // Playback stops at the end of the book. Marking the book finished
      // belongs to the end-of-book task (PLY-110).
      final world = _w(ctx);
      await world.advance(Duration.zero);
      expect(world.state.status, PlaybackStatus.completed);
      expect(world.state.position, world.state.total);
      expect(world.backend.status.playing, isFalse);
    });
}

/// Several files as one timeline.
void registerPlaybackMultiFileSteps(StepRegistry registry) {
  const tenMinutes = Duration(minutes: 10);
  const decoded = Duration(minutes: 10, seconds: 30);
  const tail = Duration(seconds: 2);

  Future<void> playNearEndOf(PlaybackWorld world, int fileIndex) async {
    await world.ensureLoaded();
    final timeline = world.state.timeline!;
    final end =
        timeline.fileStart(fileIndex) + timeline.fileDuration(fileIndex);
    await world.seek(end - tail);
    await world.play();
    world
      ..remembered = world.state.position
      ..rememberedFile = world.state.fileIndex
      ..record();
  }

  registry
    ..given('a book of {int} files', (ctx, args) {
      _w(ctx).defineBook(List.filled(args[0]! as int, tenMinutes));
    })
    ..given(
      'playback is near the end of file {int}',
      (ctx, args) => playNearEndOf(_w(ctx), (args[0]! as int) - 1),
    )
    ..when('file {int} ends', (ctx, args) async {
      final world = _w(ctx);
      expect(world.state.fileIndex, (args[0]! as int) - 1);
      await world.advance(tail * 2);
    })
    ..then('file {int} starts', (ctx, args) {
      final world = _w(ctx);
      final index = (args[0]! as int) - 1;
      _expectPlaying(world);
      expect(world.state.fileIndex, index);
      expect(world.backend.currentIndex, index);
    })
    ..then('the book position keeps increasing without reset', (ctx, args) {
      final world = _w(ctx);
      final seen = world.recorded;
      expect(seen, isNotEmpty);
      for (var i = 1; i < seen.length; i++) {
        expect(seen[i], greaterThanOrEqualTo(seen[i - 1]));
      }
      expect(world.state.position, world.remembered! + tail * 2);
    })
    ..given('a book whose second file starts at {string}', (ctx, args) async {
      final first = _clockArg(args);
      final world = _w(ctx)..defineBook([first, first]);
      await world.play();
      expect(world.state.timeline!.fileStart(1), first);
    })
    ..then('file {int} plays from its offset {string}', (ctx, args) {
      final world = _w(ctx);
      final index = (args[0]! as int) - 1;
      _expectPlaying(world);
      expect(world.state.fileIndex, index);
      expect(world.backend.currentIndex, index);
      expect(world.backend.position, _clockArg(args, 1));
    })
    ..given('a file whose decoded duration differs from its stored duration', (
      ctx,
      args,
    ) {
      _w(ctx).defineBook(
        const [tenMinutes, tenMinutes, tenMinutes],
        decoded: const {0: decoded},
      );
    })
    ..when('playback reaches the end of that file', (ctx, args) async {
      final world = _w(ctx);
      await playNearEndOf(world, 0);
      await world.advance(tail * 2);
    })
    ..then('the next file starts', (ctx, args) {
      if (hasDownloadManager(ctx)) return expectDownloadNextFileStarted(ctx);
      final world = _w(ctx);
      _expectPlaying(world);
      expect(world.state.fileIndex, world.rememberedFile! + 1);
      expect(world.backend.currentIndex, world.rememberedFile! + 1);
    })
    ..then('the timeline is corrected to the decoded duration', (ctx, args) {
      final world = _w(ctx);
      final timeline = world.state.timeline!;
      expect(timeline.fileDuration(0), decoded);
      expect(timeline.fileStart(1), decoded);
      expect(world.state.total, decoded + tenMinutes * 2);
      expect(world.state.position, decoded + tail);
    });
}

/// Chapter navigation.
void registerPlaybackChapterSteps(StepRegistry registry) {
  const chapterLength = Duration(minutes: 10);

  /// A single 100-minute file with [count] chapters of ten minutes, playing
  /// [into] after the start of chapter [number] (1-based).
  Future<void> playInChapter(
    PlaybackWorld world,
    int number,
    int count,
    Duration into,
  ) async {
    world.defineBook(
      [chapterLength * count],
      chapters: [
        for (var i = 0; i < count; i++)
          PlayableChapter(
            index: i,
            title: 'Chapter ${i + 1}',
            start: chapterLength * i,
            end: chapterLength * (i + 1),
          ),
      ],
    );
    await world.ensureLoaded();
    await world.seek(chapterLength * (number - 1) + into);
    await world.play();
    expect(world.state.chapterIndex, number - 1);
    expect(world.state.positionInChapter, into);
    _expectPlaying(world);
  }

  void expectAtChapterStart(PlaybackWorld world, int number) {
    _expectPlaying(world);
    expect(world.state.chapterIndex, number - 1);
    expect(world.state.position, chapterLength * (number - 1));
    expect(world.state.positionInChapter, Duration.zero);
  }

  registry
    ..given(
      'playback is in chapter {int} of {int}',
      (ctx, args) => playInChapter(
        _w(ctx),
        args[0]! as int,
        args[1]! as int,
        const Duration(seconds: 30),
      ),
    )
    ..given(
      'playback is {int} seconds into chapter {int}',
      (ctx, args) => playInChapter(
        _w(ctx),
        args[1]! as int,
        10,
        Duration(seconds: args[0]! as int),
      ),
    )
    ..when('the user taps next chapter', (ctx, args) async {
      final world = _w(ctx);
      await world.engine.nextChapter();
      await pumpEventQueue();
    })
    ..when('the user taps previous chapter', (ctx, args) async {
      final world = _w(ctx);
      await world.engine.previousChapter();
      await pumpEventQueue();
    })
    ..then(
      'playback starts at the beginning of chapter {int}',
      (ctx, args) => expectAtChapterStart(_w(ctx), args[0]! as int),
    )
    ..then(
      'playback restarts at the beginning of chapter {int}',
      (ctx, args) => expectAtChapterStart(_w(ctx), args[0]! as int),
    )
    ..given('a book with no chapter metadata', (ctx, args) {
      _w(ctx).defineBook(List.filled(3, chapterLength));
    })
    ..when('the book is opened', (ctx, args) => _w(ctx).ensureLoaded())
    ..then(
      'each file is treated as a chapter named after the file, or the whole '
      'book is one chapter when it has a single file',
      (ctx, args) {
        final timeline = _w(ctx).state.timeline!;
        expect(timeline.usesFallbackChapters, isTrue);
        expect([for (final c in timeline.chapters) c.title], ['1', '2', '3']);
        expect(_w(ctx).state.chapterCount, 3);
        // The single-file case.
        final single = BookTimeline.fromBook(
          const PlayableBook(
            id: 'single',
            title: 'Only file',
            files: [
              PlayableFile(
                index: 0,
                location: '/books/single/1.mp3',
                duration: Duration(minutes: 30),
              ),
            ],
          ),
        );
        expect(single.usesFallbackChapters, isTrue);
        expect(single.chapters, hasLength(1));
        expect(single.chapters.single.start, Duration.zero);
        expect(single.chapters.single.end, const Duration(minutes: 30));
      },
    );
}

/// Formats [d] as `m:ss` (minutes are not wrapped into hours, so an hour is
/// `60:00`), rounded to the nearest second.
String formatClock(Duration d) {
  final seconds = (d.inMicroseconds / Duration.microsecondsPerSecond).round();
  final s = (seconds % 60).toString().padLeft(2, '0');
  return '${seconds ~/ 60}:$s';
}

const _speedBooks = ['A', 'B'];

void _defineSpeedBooks(PlaybackWorld w) {
  if (w.maybeEngine == null) {
    w.defineBook(const [Duration(hours: 1)], ids: _speedBooks);
  }
}

/// Speed and remaining time.
void registerPlaybackSpeedSteps(StepRegistry registry) {
  void expectSpeed(PlaybackWorld w, String text) {
    final speed = double.parse(text);
    expect(w.state.speed, speed);
    expect(w.backend.speed, speed);
  }

  Future<void> setSpeed(PlaybackWorld w, String text) async {
    await w.ensureLoaded();
    await w.engine.setSpeed(double.parse(text));
    await pumpEventQueue();
  }

  Future<void> bookAt(
    PlaybackWorld w,
    List<Duration> files,
    Duration at,
  ) async {
    w.defineBook(files);
    await w.ensureLoaded();
    await w.seek(at);
  }

  registry
    ..given('{string} remain in the book', (ctx, args) async {
      final w = _w(ctx);
      await bookAt(w, [
        const Duration(minutes: 90),
      ], const Duration(minutes: 30));
      expect(w.state.remainingInBook, _clockArg(args));
    })
    ..given('{string} remain in the chapter', (ctx, args) async {
      // Two files, so the second is a chapter of its own, 10 minutes in.
      final w = _w(ctx);
      await bookAt(w, [
        const Duration(minutes: 20),
        const Duration(minutes: 40),
      ], const Duration(minutes: 30));
      expect(w.state.remainingInChapter, _clockArg(args));
    })
    ..given('the speed is {string}', (ctx, args) async {
      await setSpeed(_w(ctx), args[0]! as String);
    })
    ..when('the remaining time is shown', (ctx, args) async {
      await pumpEventQueue();
    })
    ..then('the remaining time reads {string}', (ctx, args) {
      expect(formatClock(_w(ctx).state.remainingInBook), args[0]);
    })
    ..then('the remaining chapter time reads {string}', (ctx, args) {
      expect(formatClock(_w(ctx).state.remainingInChapter), args[0]);
    })
    ..when('the user sets speed to {string}', (ctx, args) async {
      await setSpeed(_w(ctx), args[0]! as String);
    })
    ..when('a speed of {string} is requested', (ctx, args) async {
      await setSpeed(_w(ctx), args[0]! as String);
    })
    ..then('playback runs at speed {string}', (ctx, args) {
      expectSpeed(_w(ctx), args[0]! as String);
    })
    ..then('speed becomes {string}', (ctx, args) {
      expectSpeed(_w(ctx), args[0]! as String);
    })
    ..given('the global default speed is {string}', (ctx, args) async {
      final w = _w(ctx);
      _defineSpeedBooks(w);
      await w.engine.setDefaultSpeed(double.parse(args[0]! as String));
    })
    ..given('book {string} is set to speed {string}', (ctx, args) async {
      final w = _w(ctx);
      _defineSpeedBooks(w);
      await w.engine.load(args[0]! as String);
      await w.engine.setSpeed(double.parse(args[1]! as String));
      await pumpEventQueue();
    })
    ..given('book {string} has no own speed', (ctx, args) async {
      final w = _w(ctx);
      _defineSpeedBooks(w);
      expect((await w.store.load(args[0]! as String))!.speed, isNull);
    })
    ..when('book {string} is played and then book {string}', (ctx, args) async {
      final w = _w(ctx);
      for (final id in [args[0]! as String, args[1]! as String]) {
        await w.playBook(id);
        w.playedAt[id] = (w.state.speed, w.backend.speed);
      }
    })
    ..when('the user sets the global default to {string}', (ctx, args) async {
      await _w(ctx).engine.setDefaultSpeed(double.parse(args[0]! as String));
      await pumpEventQueue();
    })
    ..then('book {string} plays at speed {string}', (ctx, args) async {
      final w = _w(ctx);
      final id = args[0]! as String;
      if (!w.playedAt.containsKey(id)) {
        await w.playBook(id);
        w.playedAt[id] = (w.state.speed, w.backend.speed);
      }
      final speed = double.parse(args[1]! as String);
      expect(w.playedAt[id], (speed, speed));
    });
}

/// Volume boost.
void registerPlaybackBoostSteps(StepRegistry registry) {
  /// Two books so "later books" can be played.
  void ensureBoostBooks(PlaybackWorld w) {
    if (w.maybeEngine == null) {
      w.defineBook(
        const [Duration(hours: 1)],
        ids: [PlaybackWorld.bookId, 'later'],
      );
    }
  }

  registry
    ..given('boost is off', (ctx, args) async {
      final w = _w(ctx);
      ensureBoostBooks(w);
      expect(w.engine.volumeBoost, isFalse);
      expect(await w.settings.volumeBoost(), isFalse);
    })
    ..given('boost is on', (ctx, args) async {
      final w = _w(ctx);
      ensureBoostBooks(w);
      await w.engine.setVolumeBoost(on: true);
      expect(await w.settings.volumeBoost(), isTrue);
    })
    ..when('the user turns boost on', (ctx, args) async {
      final w = _w(ctx);
      ensureBoostBooks(w);
      await w.ensureLoaded();
      expect(w.backend.volume, 1.0);
      await w.engine.setVolumeBoost(on: true);
      await pumpEventQueue();
    })
    ..then('output gain increases for the current and later books', (
      ctx,
      args,
    ) async {
      final w = _w(ctx);
      expect(w.engine.volumeBoost, isTrue);
      expect(w.backend.volume, greaterThan(1.0));
      expect(w.backend.volume, lessThanOrEqualTo(w.backend.maxVolume));
      await w.playBook('later');
      expect(w.backend.volume, greaterThan(1.0));
    })
    ..given('the app runs on iOS', (ctx, args) {
      final w = _w(ctx);
      expect(w.maybeEngine, isNull, reason: 'the platform comes first');
      w.supportsBoost = false;
    })
    ..when('the playback settings are opened', (ctx, args) async {
      _w(ctx).ensureBook();
    })
    ..then('no volume boost setting is shown', (ctx, args) async {
      final w = _w(ctx);
      expect(w.engine.volumeBoostAvailable, isFalse);
      // Even a stored "on" is never applied.
      await w.settings.setVolumeBoost(on: true);
      await w.engine.setVolumeBoost(on: true);
      await w.play();
      expect(w.engine.volumeBoost, isFalse);
      expect(w.backend.volume, 1.0);
      expect(w.backend.callsNamed('setVolume'), isEmpty);
    })
    ..then('boost is still on', (ctx, args) {
      final w = _w(ctx);
      expect(w.engine.volumeBoostAvailable, isTrue);
      expect(w.engine.volumeBoost, isTrue);
      expect(w.backend.volume, greaterThan(1.0));
    });
}

/// Smart rewind.
void registerPlaybackSmartRewindSteps(StepRegistry registry) {
  /// A one-hour book paused at [at] for [pause] of wall time.
  Future<void> pausedFor(PlaybackWorld w, Duration pause, Duration at) async {
    w.ensureBook();
    await w.seek(at);
    await w.play();
    await w.pause();
    expect(w.state.position, at);
    w.remembered = at;
    await w.advance(pause);
  }

  Future<void> expectRewoundTo(PlaybackWorld w, Duration at) async {
    _expectPlaying(w);
    expect(w.state.position, at);
    // The sound started at the target: seek first, then play.
    final names = [for (final c in w.backend.calls) c.name];
    expect(names.lastIndexOf('play'), greaterThan(names.lastIndexOf('seek')));
    await w.advance(const Duration(seconds: 1));
    expect(w.state.position, at + const Duration(seconds: 1));
  }

  registry
    ..given(
      'playback was paused for {int} seconds at {string}',
      (ctx, args) => pausedFor(
        _w(ctx),
        Duration(seconds: args[0]! as int),
        _clockArg(args, 1),
      ),
    )
    ..given(
      'playback was paused for {int} hours at {string}',
      (ctx, args) => pausedFor(
        _w(ctx),
        Duration(hours: args[0]! as int),
        _clockArg(args, 1),
      ),
    )
    ..given(
      'a pause of {int} hours at position {string}',
      (ctx, args) => pausedFor(
        _w(ctx),
        Duration(hours: args[0]! as int),
        _clockArg(args, 1),
      ),
    )
    ..given('smart rewind is turned off', (ctx, args) async {
      final w = _w(ctx)..ensureBook();
      await w.engine.setSmartRewind(
        SmartRewindPolicy.standard().withEnabled(false),
      );
      expect(w.engine.smartRewind.enabled, isFalse);
    })
    ..when('the user resumes after a {int} hour pause', (ctx, args) async {
      final w = _w(ctx);
      await pausedFor(
        w,
        Duration(hours: args[0]! as int),
        const Duration(minutes: 10),
      );
      await w.play();
    })
    ..when('the user resumes', (ctx, args) => _w(ctx).play())
    ..then('playback restarts at {string}', (ctx, args) {
      return expectRewoundTo(_w(ctx), _clockArg(args));
    })
    ..then('playback continues at the paused position', (ctx, args) {
      final w = _w(ctx);
      return expectRewoundTo(w, w.remembered!);
    });
}

/// Position persistence.
void registerPlaybackPersistenceSteps(StepRegistry registry) {
  int durableMs(PlaybackWorld w) =>
      w.store.durablePositions[PlaybackWorld.bookId] ?? 0;

  registry
    ..when('{int} seconds of audio pass', (ctx, args) async {
      final w = _w(ctx);
      final audio = Duration(seconds: args[0]! as int);
      final start = w.state.position;
      await w.advance(
        Duration(microseconds: (audio.inMicroseconds / w.state.speed).round()),
      );
      expect(w.state.position, start + audio);
    })
    ..then(
      'the stored position is within {int} seconds of the current position',
      (ctx, args) {
        final w = _w(ctx);
        // Durable, not merely pending: what a kill now would keep.
        final stored = Duration(milliseconds: durableMs(w));
        final now = w.state.position;
        expect(stored, lessThanOrEqualTo(now));
        expect(
          now - stored,
          lessThanOrEqualTo(Duration(seconds: args[0]! as int)),
        );
        expect(stored, greaterThan(Duration.zero), reason: 'nothing saved');
      },
    )
    ..then('the stored position equals the paused position', (ctx, args) async {
      final w = _w(ctx);
      _expectPaused(w);
      expect(w.state.position, w.remembered);
      expect(durableMs(w), w.remembered!.inMilliseconds);
      final saved = await w.store.load(PlaybackWorld.bookId);
      expect(saved!.lastPauseAt, w.clock.now());
    })
    ..when('the process is killed', (ctx, args) async {
      final w = _w(ctx);
      // Just before the next periodic save (at 10 s of audio), the worst
      // moment: 4.9 s were played since the last save.
      await w.advance(const Duration(milliseconds: 6900));
      _expectPlaying(w);
      w
        ..remembered = w.state.position
        ..crash();
    })
    ..then(
      'the next start resumes at most {int} seconds before the kill position',
      (ctx, args) async {
        final w = _w(ctx);
        final kill = w.remembered!;
        final bound = Duration(seconds: args[0]! as int);
        await w.ensureLoaded();
        final start = w.state.position;
        expect(start, lessThanOrEqualTo(kill));
        expect(kill - start, lessThanOrEqualTo(bound));
        // Resuming right away: the stored pause time is the last save, not a
        // stale pause from before, so smart rewind sees a pause shorter than
        // the interval and does not move the start.
        await w.play();
        _expectPlaying(w);
        expect(w.state.position, start);
      },
    );
}
