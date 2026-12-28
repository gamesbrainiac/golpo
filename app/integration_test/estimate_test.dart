// Integration journey of the estimated reading position (add-companion-texts
// task 3.25, design D16).
//
// One audiobook of three chapters with known durations and a companion text
// with known word counts, linked chapter to chapter, played through the REAL
// code path on the host: a real library database FILE and real storage
// folders in a temp directory, the real companion text service (TXT ingest in
// its worker isolate, chapter matcher, word index, correction point store),
// the real playback engine and providers, the real reader with auto-scroll,
// marker and paragraph actions, and the real backup export and import. Only
// the platform parts are fakes: the audio backend with its clock, the audio
// session and media controls (none), the file picker, the plugin host and
// connectivity.
//
// The file is under `integration_test/` as the task names it, but it is a
// plain widget test (fake time, no real sleeps, no emulator, no simulator).
// `flutter test integration_test/...` would take a connected phone for it and
// build an app, and with `-d flutter-tester` the integration runner never
// finishes it, so it runs on the host through the thin wrapper
// `test/features/player/text/estimate_journey_test.dart`, which `make test`
// and the gate pick up:
//
//   cd app && fvm flutter test test/features/player/text/estimate_journey_test.dart
//
// On a device it is the journey "estimate" of `make e2e-android`
// (docs/device-tests.md), with the same fakes.
//
// How the expected values are made. Every expected paragraph below is worked
// out by hand from the design's rule (D16): the estimated word of an audio
// position is `ceil(ms * words / durationMs)` of the chapter, at least 1
// (between correction points: linear in words through them, same rounding),
// and the paragraph is the block holding that counted word, the heading
// counting its own words. The test never calls the production estimator to
// get an expected value; `_handWord` and `_handBlock` below are a second,
// independent statement of the rule, and each step also carries the literal
// word and paragraph.
//
// "No audio drift" means, here: (1) using the estimate (following it, tapping
// a paragraph, "I'm hearing this") sends the audio backend no command, so the
// audio position, state and speed are exactly what they were; (2) while
// playing, the audio position advances by exactly the simulated wall time
// times the speed (to the backend's reporting resolution of 200 ms), never
// more or less; (3) the speed set by the user is the speed the backend runs.
@Tags(['text-reader'])
@Timeout(Duration(seconds: 90))
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/library/delete_book.dart'
    show libraryFileSystemProvider;
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/text/auto_scroll/auto_scroll_providers.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo/features/player/text/reader/reader_marker.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/features/settings/app_info.dart' show appInfoProvider;
import 'package:golpo/features/settings/backup/backup_gateway.dart';
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/features/settings/theme_mode_store.dart';
import 'package:golpo/platform/storage/backup_exclusion.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo/platform/text_picker/fake_text_file_picker.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;

import '../test/support/backup_rules.dart';
import '../test/support/device_fixtures.dart';
import '../test/support/external_link_launcher_override.dart';
import '../test/support/fake_connectivity_source.dart';
import '../test/support/library_harness.dart';
import '../test/support/player_harness.dart';
import '../test/support/shell_harness.dart';

// ------------------------------------------------------------------ fixture

const _bookTitle = 'Estimate Journey';

/// How long [_Run.waitFor] waits for what the journey expects.
const _waitLimit = Duration(seconds: 15);

/// The three audio chapters, in milliseconds: chapter metadata of one
/// one-hour file (the length the library fixtures give a file), titled like
/// the text's headings so the matcher pairs them by title.
const _audioMs = [1200000, 800000, 1600000];

/// Where each audio chapter starts on the book's timeline.
const _audioStart = [0, 1200000, 2000000];

/// The counted words of every block of every text chapter: the heading first,
/// then the paragraphs. Chapter 1: 2+30+40+25+45+30+40+35+53 = 300 words in
/// 1,200 s; chapter 2: 2+28+22+40+18+30+60 = 200 words in 800 s; chapter 3:
/// 2+50+60+40+55+45+70+78 = 400 words in 1,600 s. All three run at exactly a
/// quarter of a word per second of audio, so the word at `ms` is
/// `ceil(ms / 4000)`.
const _blockWords = [
  [2, 30, 40, 25, 45, 30, 40, 35, 53],
  [2, 28, 22, 40, 18, 30, 60],
  [2, 50, 60, 40, 55, 45, 70, 78],
];

/// The fixture text, generated (so no binary or long text is committed): a
/// heading `Chapter N`, then paragraphs that each start with their own name
/// (`C2P3`, one counted word) and are filled up with plain words to the exact
/// count. The chapters are found by the TXT converter's heading detector.
String _fixtureText() {
  const fill = ['sea', 'wind', 'salt', 'rope', 'sail', 'tide', 'gull', 'foam'];
  final out = StringBuffer();
  for (var c = 0; c < _blockWords.length; c++) {
    out.write('Chapter ${c + 1}\n\n');
    for (var p = 1; p < _blockWords[c].length; p++) {
      final words = [
        'C${c + 1}P$p',
        for (var i = 1; i < _blockWords[c][p]; i++) fill[(i + p) % fill.length],
      ];
      out.write('${words.join(' ')}\n\n');
    }
  }
  return out.toString();
}

// ------------------------------------------------- the rule, stated by hand

/// The word (1-based) the audio is at [ms] into a chapter: linear in words
/// through [anchors] (pairs of audio ms and words narrated by then, from
/// `(0, 0)` to `(duration, total)`), the ceiling of the exact value, at least
/// one.
int _handWord(int ms, List<(int, int)> anchors) {
  var s = 0;
  while (s + 2 < anchors.length && anchors[s + 1].$1 <= ms) {
    s++;
  }
  final (t0, w0) = anchors[s];
  final (t1, w1) = anchors[s + 1];
  final word = (w0 + (ms - t0) * (w1 - w0) / (t1 - t0)).ceil();
  return word < 1 ? 1 : (word > anchors.last.$2 ? anchors.last.$2 : word);
}

/// The block (0 is the heading) of text chapter [c] holding the 1-based
/// counted [word].
int _handBlock(int c, int word) {
  var before = 0;
  for (var b = 0; b < _blockWords[c].length; b++) {
    before += _blockWords[c][b];
    if (word <= before) return b;
  }
  throw StateError('word $word is past chapter $c');
}

List<(int, int)> _plain(int c) => [
  (0, 0),
  (_audioMs[c], _blockWords[c].reduce((a, b) => a + b)),
];

// ----------------------------------------------------------------- the rig

/// One run of the app over one library folder: [open] starts the app (a
/// fresh provider scope, as after a kill), [close] ends it.
final class _Run {
  _Run(this.tester, this.root);

  final WidgetTester tester;
  final Directory root;
  FakeTextFilePicker? picker;

  late LibraryDatabase db;
  late FakeClock clock;
  late FakeAudioBackend backend;
  late String bookId;

  /// The scroll policy's clock: moves with the simulated time.
  Duration sim = Duration.zero;

  ProviderContainer get container =>
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));

  PlaybackEngine get engine =>
      container.read(playbackEngineProvider).requireValue;

  /// Runs [body] in real time (files, isolates).
  Future<T> real<T>(Future<T> Function() body) async =>
      (await tester.runAsync(body)) as T;

  /// Opens the database file of [root] with a foreground executor (queries
  /// then finish in the fake-async zone) after the real migration runner has
  /// prepared it in real time.
  Future<LibraryDatabase> openDatabase() => real(() async {
    final registry = ProviderContainer();
    final features = registry.read(libraryFeatureRegistryProvider);
    registry.dispose();
    final db = openLibraryDatabase(
      '${root.path}/${AppStorageRoot.databaseFileName}',
      features: features,
      executor: NativeDatabase.new,
    );
    await db.customSelect('SELECT 1').get();
    return db;
  });

  /// Starts the app on [root] over the database file: the real stores, the
  /// audio fakes of the test player (a backend and its clock) and the player.
  Future<void> open({bool reuseDatabase = false}) async {
    if (!reuseDatabase) db = await openDatabase();
    clock = testPlayer.clock;
    backend = testPlayer.backend;
    device.model = tablet;
    applyDevice(tester);
    final store = themeStore();
    final initialMode = await loadThemeMode(store);
    final overrides = [
      ...libraryOverrides(
        database: libraryDatabaseProvider.overrideWith((ref) async => db),
        storagePath: root.path,
        // The real file system: the text is stored, stat-ed and read for real.
      ).where((o) => o.origin != libraryFileSystemProvider),
      libraryFileSystemProvider.overrideWithValue(const IoImportFileSystem()),
      autoScrollClockProvider.overrideWithValue(() => sim),
      // No platform audio session or media controls, as on the host. On a
      // device both exist and answer through the real event loop, which
      // [command] never turns: play would wait for the audio focus, and every
      // later command behind it (test/e2e/simulated_time_platform_test.dart).
      audioSessionPortProvider.overrideWithValue(null),
      mediaSessionConnectorProvider.overrideWithValue((_) async => null),
      textFilePickerProvider.overrideWithValue(picker ?? FakeTextFilePicker()),
      companionTextOptionsProvider.overrideWithValue(
        CompanionTextOptions(freeSpaceBytes: () async => null),
      ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          themeModeStoreProvider.overrideWithValue(store),
          initialThemeModeProvider.overrideWithValue(initialMode),
          appInfoProvider.overrideWithValue(testAppInfo),
          quietConnectivityOverride(),
          quietExternalLinkLauncherOverride(),
          ...overrides,
        ],
        child: const GolpoApp(),
      ),
    );
    await settle(4);
  }

  Future<void> close() async {
    // The companion text worker is shut down in real time, as the app does.
    final composition = container.read(companionTextCompositionProvider).value;
    if (composition != null) await drive(composition.dispose);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    clock.cancelAllTimers();
    await real(db.close);
  }

  /// Real time for files and isolates, then frames.
  Future<void> settle([int rounds = 4]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      sim += const Duration(seconds: 1);
      await tester.pump(const Duration(seconds: 1));
    }
  }

  /// Waits, one [settle] round at a time, until [done] holds: for what the app
  /// does through files, a database and isolates, which takes as long as the
  /// machine needs. A fixed number of rounds is not a wait. When [what] has
  /// not come after [_waitLimit] of real time the test fails with "gave up
  /// waiting: [what]".
  Future<void> waitFor(String what, bool Function() done) async {
    final watch = Stopwatch()..start();
    while (!done()) {
      if (watch.elapsed > _waitLimit) fail('gave up waiting: $what');
      await settle(1);
    }
  }

  /// Whether the engine is up and holds the book [bookId].
  bool get bookLoaded {
    final state = container.read(playbackEngineProvider).value?.state;
    return state != null && state.bookId == bookId;
  }

  /// Whether a widget with [key] is on the screen.
  bool shows(Key key) => find.byKey(key).evaluate().isNotEmpty;

  /// [seconds] of simulated wall time with the audio running: the backend
  /// clock, the scroll policy clock and the frames move together, a second at
  /// a time.
  Future<void> advance(int seconds) async {
    for (var i = 0; i < seconds; i++) {
      clock.advance(const Duration(seconds: 1));
      sim += const Duration(seconds: 1);
      await tester.pump(const Duration(seconds: 1));
    }
  }

  /// Plays [seconds] of wall time at the current speed and asserts the audio
  /// advanced by exactly that time times the speed (no audio drift).
  Future<void> play(int seconds, {double speed = 1}) async {
    final from = engine.state.position;
    await command((e) => e.play());
    await advance(seconds);
    await command((e) => e.pause());
    final moved = engine.state.position - from;
    final expected = Duration(milliseconds: (seconds * 1000 * speed).round());
    expect(
      (moved - expected).inMilliseconds.abs(),
      lessThanOrEqualTo(200),
      reason:
          '$seconds s at ${speed}x moved the audio by $moved, not $expected',
    );
    await settle(2);
  }

  /// Awaits [body] while frames and real time both move (files and isolates
  /// answer in real time, the providers waiting for them in fake time).
  Future<T> drive<T>(Future<T> Function() body) async {
    T? value;
    Object? error;
    var done = false;
    unawaited(
      body().then<void>(
        (v) {
          value = v;
          done = true;
        },
        onError: (Object e) {
          error = e;
          done = true;
        },
      ),
    );
    for (var i = 0; i < 1000 && !done; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(done, isTrue, reason: 'finished in time');
    if (error != null) throw error!;
    return value as T;
  }

  /// Runs an engine command, pumping until it is done.
  Future<void> command(Future<void> Function(PlaybackEngine e) body) async {
    var done = false;
    unawaited(body(engine).whenComplete(() => done = true));
    for (var i = 0; i < 200 && !done; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(done, isTrue, reason: 'the engine command finished');
  }

  /// Seeks to [ms] inside audio chapter [chapter] (the engine's own position
  /// API, which keeps playing or paused as it was) and lets the reader land.
  Future<void> seekIn(int chapter, int ms) async {
    await command(
      (e) => e.seek(Duration(milliseconds: _audioStart[chapter] + ms)),
    );
    await settle();
  }

  // ---- what the player and the reader say

  /// The audio chapter (zero-based) and the milliseconds in it.
  (int, int) get audioAt {
    final s = engine.state;
    return (s.chapterIndex!, s.positionInChapter.inMilliseconds);
  }

  /// The paragraph that carries "Audio is about here": text chapter and block
  /// (0 is the heading), read from the semantics tree. Exactly one.
  (int, int) labelled() {
    final nodes = _labelNodes();
    expect(
      nodes,
      hasLength(1),
      reason: 'the label is on exactly one paragraph',
    );
    return _parse(nodes.single);
  }

  List<SemanticsNode> _labelNodes() {
    final nodes = <SemanticsNode>[];
    void walk(SemanticsNode n) {
      if (n.getSemanticsData().label.contains(readerMarkerLabel)) nodes.add(n);
      n.visitChildren((c) {
        walk(c);
        return true;
      });
    }

    walk(
      tester
          .binding
          .renderViews
          .first
          .owner!
          .semanticsOwner!
          .rootSemanticsNode!,
    );
    return nodes;
  }

  (int, int) _parse(SemanticsNode node) {
    final label = node.getSemanticsData().label;
    final p = RegExp(r'C(\d)P(\d+) ').firstMatch(label);
    if (p != null) return (int.parse(p.group(1)!) - 1, int.parse(p.group(2)!));
    final h = RegExp(r'Chapter (\d)').firstMatch(label)!;
    return (int.parse(h.group(1)!) - 1, 0);
  }

  /// The tappable text of block [block] (0 is the heading) of text chapter
  /// [chapter].
  Finder paragraph(int chapter, int block) => find.byWidgetPredicate(
    (w) =>
        w is RichText &&
        w.text.toPlainText().startsWith(
          block == 0 ? 'Chapter ${chapter + 1}' : 'C${chapter + 1}P$block ',
        ),
  );

  /// The paragraph labelled "Audio is about here" (the row it is in).
  (int, int)? markerRow() {
    final label = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == readerMarkerLabel,
    );
    if (label.evaluate().isEmpty) return null;
    final row = find
        .ancestor(
          of: label,
          matching: find.byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith('reader-block-'),
          ),
        )
        .first;
    for (var c = 0; c < _blockWords.length; c++) {
      for (var b = 0; b < _blockWords[c].length; b++) {
        final here = find.descendant(of: row, matching: paragraph(c, b));
        if (here.evaluate().isNotEmpty) return (c, b);
      }
    }
    return null;
  }

  /// Whether the labelled paragraph is on the page: the middle of its text is
  /// inside the reader, not only a row that is built above or below it.
  bool get markerOnPage {
    final at = markerRow();
    if (at == null) return false;
    final page = tester.getRect(find.byType(ReaderView));
    final text = tester.getRect(
      find
          .descendant(
            of: find.byType(ReaderView),
            matching: paragraph(at.$1, at.$2),
          )
          .first,
    );
    return text.center.dy >= page.top && text.center.dy <= page.bottom;
  }

  /// The text chapter and block at the top of the page: the place the reader
  /// saves. The estimate is put lower down the page (30 percent), so this is
  /// often an earlier paragraph; how much earlier depends on the window and
  /// the font.
  (int, int) topOfPage() {
    final reader = find.byType(ReaderView);
    final page = tester.getRect(reader);
    (int, int)? top;
    var topY = double.infinity;
    for (var c = 0; c < _blockWords.length; c++) {
      for (var b = 0; b < _blockWords[c].length; b++) {
        final row = find.descendant(of: reader, matching: paragraph(c, b));
        if (row.evaluate().isEmpty) continue;
        final rect = tester.getRect(row.first);
        if (rect.bottom <= page.top + 0.5 || rect.top >= topY) continue;
        topY = rect.top;
        top = (c, b);
      }
    }
    return top!;
  }

  /// The reader saved the place that is at the top of the page now.
  Future<void> expectPlaceSaved(String step) async {
    await settle(6); // the reader's and the saver's debounce
    final watch = Stopwatch()..start();
    while (true) {
      final saved = [for (final r in await reading()) (r.$2, r.$3)];
      if (saved.length == 1 && saved.single == topOfPage()) break;
      if (watch.elapsed > _waitLimit) {
        fail(
          'gave up waiting: $step: the saved place to be the top of the page',
        );
      }
      await settle(1);
    }
    expect(
      [for (final r in await reading()) (r.$2, r.$3)],
      [topOfPage()],
      reason: '$step: the saved place is the top of the page',
    );
  }

  /// Whether the follow indicator says that the text follows the audio.
  bool get following => tester
      .getSemantics(find.byKey(followIndicatorKey))
      .label
      .contains('Estimated position, on');

  /// The reader's scroll offset.
  double scrollOffset() => tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byType(ReaderView),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position
      .pixels;

  /// Backend calls that move or change the audio, so far.
  int get audioCalls => backend.calls
      .where(
        (c) => const {
          'seek',
          'setSpeed',
          'play',
          'pause',
          'load',
        }.contains(c.name),
      )
      .length;

  /// Where the reader is in the text, as stored: chapter and block (the
  /// character offset is the reader's own and is saved again on every landing).
  Future<List<(String, int, int)>> reading() => real(() async {
    final rows = await db.select(db.textReadingPositions).get();
    return [for (final r in rows) (r.bookId, r.textChapter, r.blockIndex)];
  });

  /// Imports the backup at [path] into this run's library through the app's
  /// own backup gateway, on a scope over this library.
  Future<BackupImported> importBackup(
    String path,
    BackupImportMode mode,
  ) async {
    final scope = ProviderContainer(
      overrides: [
        storageRootProvider.overrideWith(
          (ref) async => AppStorageRoot(root.path),
        ),
        libraryDatabaseProvider.overrideWith((ref) async => db),
        appInfoProvider.overrideWithValue(testAppInfo),
      ],
    );
    try {
      final result = await drive(
        () => scope.read(backupGatewayProvider).import(path, mode),
      );
      return result as BackupImported;
    } finally {
      scope.dispose();
    }
  }

  Future<List<TextCorrectionPointRow>> points() =>
      real(() => db.select(db.textCorrectionPoints).get());

  /// One step of the journey: the audio is at [ms] of audio chapter
  /// [chapter] (exactly: every step lands on a seek or a whole simulated
  /// second), the hand rule over [anchors] gives [word] and [block], and the
  /// reader shows exactly that: "Audio is about here" on one paragraph and
  /// the same paragraph on the page, with nothing drawn beside it.
  Future<void> expectAt(
    int chapter,
    int block, {
    required int ms,
    required int word,
    List<(int, int)>? anchors,
    required String step,
  }) async {
    // chapter loads and landings take real time: wait for the label and the page
    await waitFor(
      '$step: the label "$readerMarkerLabel" and its paragraph on the page',
      () => _labelNodes().isNotEmpty && markerRow() != null && markerOnPage,
    );
    expect(audioAt, (chapter, ms), reason: '$step: the audio position');
    final handWord = _handWord(ms, anchors ?? _plain(chapter));
    expect(handWord, word, reason: '$step: the worked-out word');
    expect(
      _handBlock(chapter, handWord),
      block,
      reason: '$step: the worked-out paragraph',
    );
    expect(labelled(), (chapter, block), reason: '$step: "$readerMarkerLabel"');
    expect(markerRow(), (chapter, block), reason: '$step: the labelled row');
    expect(markerOnPage, isTrue, reason: '$step: the paragraph is on the page');
  }
}

/// After the file is added again: the link, its correction point and the
/// reading position are those that were backed up (nothing was lost on the way).
Future<void> _expectArrivedAfterReattach(_Run next) async {
  expect(await next.points(), hasLength(1));
  expect((await next.points()).single.wordOffset, 248);
}

void main() {
  testWidgets('the estimated paragraph through playback, seeks, speed, pause, '
      'a correction point, a restart and a backup restore', (tester) async {
    // The test library of the shared harness is a second (in-memory) database.
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final handle = tester.ensureSemantics();
    final root = Directory.systemTemp.createTempSync('golpo-estimate-');
    addTearDown(() => root.deleteSync(recursive: true));
    final picks = Directory.systemTemp.createTempSync('golpo-estimate-picks-');
    addTearDown(() => picks.deleteSync(recursive: true));
    final textFile = File('${picks.path}/Journey.txt')
      ..writeAsStringSync(_fixtureText());

    final run = _Run(tester, root);
    // The book first (real time, its own short-lived handle on the file).
    run.db = await run.openDatabase();
    run.bookId = await run.real(() async {
      final container = ProviderContainer();
      final repository = DriftLibraryRepository(
        run.db,
        features: container.read(libraryFeatureRegistryProvider),
      );
      container.dispose();
      final book = await repository.createBook(
        NewBook(
          title: _bookTitle,
          files: const [
            NewBookFile(relativePath: 'a.mp3', durationMs: 3600000),
          ],
          chapters: [
            for (var i = 0; i < _audioMs.length; i++)
              NewBookChapter(
                title: 'Chapter ${i + 1}',
                startMs: _audioStart[i],
                endMs: _audioStart[i] + _audioMs[i],
              ),
          ],
        ),
      );
      await run.db.close();
      return book.id;
    });

    // ---- start, link the text through the card, open the player's Text tab
    run.picker = FakeTextFilePicker(
      PickedTextFile(
        name: 'Journey.txt',
        sizeBytes: textFile.lengthSync(),
        path: textFile.path,
      ),
    );
    await run.open();
    final card = run.container.read(companionTextCardPortProvider);
    final linked = card
        .watch(run.bookId)
        .firstWhere((s) => s is CardLinked)
        .timeout(const Duration(seconds: 20));
    final result = await run.drive(() => card.addFile(run.bookId));
    await run.drive(() => linked);
    expect(result, CardActionResult.done);

    await run.waitFor(
      'the book "$_bookTitle" in the library list',
      () => find.text(_bookTitle).evaluate().isNotEmpty,
    );
    await tester.tap(find.text(_bookTitle));
    await run.settle();
    await run.waitFor('the player to hold the book', () => run.bookLoaded);
    await run.command((e) => e.pause());
    await run.command(
      (e) => e.setSmartRewind(SmartRewindPolicy.standard().withEnabled(false)),
    );
    await run.seekIn(0, 0);
    await run.waitFor(
      'the Text tab of the player',
      () => run.shows(playerTabTextKey),
    );
    await tester.tap(find.byKey(playerTabTextKey));
    await run.settle(30);
    await run.expectAt(0, 0, ms: 0, word: 1, step: 'start');

    // ---- play at 1x
    await run.play(200);
    await run.expectAt(0, 2, ms: 200000, word: 50, step: 'played 200 s');
    await run.play(100);
    await run.expectAt(0, 3, ms: 300000, word: 75, step: 'played 300 s');

    // ---- seek forward and back inside the chapter
    await run.seekIn(0, 800000);
    await run.expectAt(0, 6, ms: 800000, word: 200, step: 'seek forward');
    await run.seekIn(0, 40000);
    await run.expectAt(0, 1, ms: 40000, word: 10, step: 'seek back');

    // ---- across the chapter boundary, both ways, and onto it
    await run.seekIn(1, 300000);
    await run.expectAt(1, 3, ms: 300000, word: 75, step: 'seek into chapter 2');
    await run.seekIn(1, 0);
    await run.expectAt(1, 0, ms: 0, word: 1, step: 'chapter 2 start');
    await run.seekIn(0, 1199999);
    await run.expectAt(
      0,
      8,
      ms: 1199999,
      word: 300,
      step: '1 ms before the boundary',
    );
    await run.seekIn(2, 500000);
    await run.expectAt(
      2,
      3,
      ms: 500000,
      word: 125,
      step: 'seek into chapter 3',
    );

    // ---- speed does not move the paragraph
    await run.seekIn(0, 600000);
    await run.expectAt(0, 5, ms: 600000, word: 150, step: 'before the speed');
    await run.command((e) => e.setSpeed(1.5));
    await run.settle();
    await run.expectAt(0, 5, ms: 600000, word: 150, step: 'speed 1.5');
    await run.command((e) => e.setSpeed(2));
    await run.settle();
    expect(run.backend.speed, 2.0, reason: 'the audio runs at the set speed');
    await run.expectAt(0, 5, ms: 600000, word: 150, step: 'speed 2.0');
    // 60 s of wall time at 2x is 120 s of audio: word 180, paragraph 6 (at
    // 1x it would be word 165, paragraph 5)
    await run.play(60, speed: 2);
    await run.expectAt(0, 6, ms: 720000, word: 180, step: '60 s at 2x');
    await run.command((e) => e.setSpeed(1));

    // ---- a long pause does not creep
    final scroll = run.scrollOffset();
    final before = run.audioAt;
    final calls = run.audioCalls;
    for (var h = 0; h < 3; h++) {
      run.clock.advance(const Duration(hours: 1));
      run.sim += const Duration(hours: 1);
      await tester.pump(const Duration(hours: 1));
    }
    expect(run.audioAt, before, reason: 'paused for 3 hours: the audio stays');
    expect(run.audioCalls, calls);
    expect(run.scrollOffset(), scroll, reason: 'and the text does not scroll');
    await run.expectAt(0, 6, ms: 720000, word: 180, step: 'paused 3 hours');

    // ---- a correction point: "I'm hearing this" on paragraph 8 while the
    // estimate says paragraph 6 (paragraph 8 starts at word 248)
    final callsBeforeTap = run.audioCalls;
    // the user's hand, whether or not paragraph 8 is built already: it ends
    // following
    expect(run.following, isTrue);
    await tester.drag(find.byType(ReaderView), const Offset(0, -60));
    await run.settle(3);
    expect(run.following, isFalse, reason: 'a scroll by hand ends following');
    await tester.scrollUntilVisible(
      run.paragraph(0, 8),
      100,
      scrollable: find
          .descendant(
            of: find.byType(ReaderView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await run.settle(3);
    await tester.tap(run.paragraph(0, 8));
    await run.settle(3);
    await tester.tap(find.byKey(readerHearingThisKey));
    await run.settle();
    expect(run.audioCalls, callsBeforeTap, reason: 'correcting moves no audio');
    // following is off until the toggle is tapped, which also moves no audio
    expect(run.following, isFalse);
    await tester.tap(find.byKey(followIndicatorKey));
    await run.settle();
    expect(run.following, isTrue);
    expect(run.audioCalls, callsBeforeTap, reason: 'following moves no audio');
    final stored = await run.points();
    expect(stored, hasLength(1));
    expect(
      (
        stored.single.audioChapterId,
        stored.single.audioMs,
        stored.single.textBlock,
        stored.single.wordOffset,
      ),
      ('0', 720000, 8, 248),
    );
    final corrected = [(0, 0), (720000, 248), (1200000, 300)];
    await run.expectAt(
      0,
      8,
      ms: 720000,
      word: 248,
      anchors: corrected,
      step: 'the point is set',
    );

    // later positions follow the corrected map, also after more seeks
    await run.seekIn(0, 300000);
    await run.expectAt(
      0,
      4,
      ms: 300000,
      word: 104,
      anchors: corrected,
      step: 'seek back after the point',
    );
    await run.seekIn(0, 560000);
    await run.expectAt(
      0,
      6,
      ms: 560000,
      word: 193,
      anchors: corrected,
      step: 'seek before the point',
    );
    await run.seekIn(0, 960000);
    await run.expectAt(
      0,
      8,
      ms: 960000,
      word: 274,
      anchors: corrected,
      step: 'seek past the point',
    );
    await run.seekIn(1, 300000);
    await run.expectAt(
      1,
      3,
      ms: 300000,
      word: 75,
      step: 'another chapter keeps the plain map',
    );
    await run.seekIn(0, 560000);
    await run.expectAt(
      0,
      6,
      ms: 560000,
      word: 193,
      anchors: corrected,
      step: 'before the restart',
    );
    expect(run.backend.speed, 1.0);

    // ---- restart: the same database file, a new process. The stored place
    // is changed in between, so that only a new save can make it right again.
    await run.expectPlaceSaved('before the restart');
    await run.close();
    run.db = await run.openDatabase();
    await run.real(
      () => run.db
          .update(run.db.textReadingPositions)
          .write(
            const TextReadingPositionsCompanion(
              blockIndex: Value(1),
              charOffset: Value(0),
            ),
          ),
    );
    await run.open(reuseDatabase: true);
    await run.waitFor(
      'the resume card (mini player) after the restart',
      () => run.shows(miniPlayerOpenKey),
    );
    await tester.tap(find.byKey(miniPlayerOpenKey));
    await run.settle();
    await run.waitFor(
      'the player after the restart: its Text tab or the reader',
      () =>
          run.shows(playerTabTextKey) ||
          find.byType(ReaderView).evaluate().isNotEmpty,
    );
    if (find.byKey(playerTabTextKey).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(playerTabTextKey));
    }
    await run.settle(30);
    await run.expectAt(
      0,
      6,
      ms: 560000,
      word: 193,
      anchors: corrected,
      step: 'after the restart',
    );
    expect((await run.points()).single.wordOffset, 248);
    await run.expectPlaceSaved('after the restart');

    // ---- backup. Rules asserted (design D12, the backup exclusion lists and
    // the `companionTexts` section's documentation): the section carries
    // "link rows without bytes"; the `Texts` folder is on every backup
    // exclusion list; "a text row that is restored has no file (state file
    // missing)"; "automatic matches are not exported (they are computed again
    // from the text)"; corrections and the reading position travel; "a second
    // import changes nothing"; "replace" swaps the library's books for the
    // backup's.
    final sourceText = await run.real(
      () => run.db.select(run.db.companionTexts).get(),
    );
    final sourcePoints = await run.points();
    final out = Directory('${root.path}-out')..createSync();
    addTearDown(() => out.deleteSync(recursive: true));
    final exported = await run.drive(
      () => run.container.read(backupGatewayProvider).export(out.path),
    );
    expect(exported, isA<BackupExported>());
    final backupPath = (exported as BackupExported).path;
    expect(exported.includedSections, contains('companionTexts'));
    for (final rules in BackupRules.sections().values) {
      expect(rules, contains('file/Texts'), reason: 'the Android rules');
    }
    expect(backupExcludedDirectories, contains('Texts'), reason: 'iOS');
    final readingSource = await run.reading();
    await run.close();

    Future<_Run> restored(String prefix, BackupImportMode mode) async {
      final dir = Directory.systemTemp.createTempSync(prefix);
      addTearDown(() => dir.deleteSync(recursive: true));
      final next = _Run(tester, dir)..bookId = run.bookId;
      next.db = await next.openDatabase();
      final done = await next.importBackup(backupPath, mode);
      expect(done.restoredBookIds, [run.bookId], reason: mode.name);
      return next;
    }

    Future<void> expectArrived(_Run next, String reason) async {
      final texts = await next.real(
        () => next.db.select(next.db.companionTexts).get(),
      );
      expect(texts, hasLength(1), reason: reason);
      expect(texts.single.bookId, run.bookId, reason: reason);
      expect(texts.single.sha256, sourceText.single.sha256, reason: reason);
      expect(
        [
          for (final p in await next.points())
            (p.audioChapterId, p.audioMs, p.textBlock, p.wordOffset),
        ],
        [
          for (final p in sourcePoints)
            (p.audioChapterId, p.audioMs, p.textBlock, p.wordOffset),
        ],
        reason: '$reason: the correction point',
      );
      expect(await next.reading(), readingSource, reason: '$reason: position');
      expect(
        await next.real(
          () => (next.db.select(
            next.db.textChapterMatches,
          )..where((m) => m.origin.equals('auto'))).get(),
        ),
        isEmpty,
        reason: '$reason: automatic matches are not exported',
      );
      expect(
        Directory('${next.root.path}/Texts').existsSync(),
        isFalse,
        reason: '$reason: no text bytes travelled',
      );
    }

    // merge into an empty library, twice
    final merged = await restored(
      'golpo-estimate-merge-',
      BackupImportMode.merge,
    );
    await expectArrived(merged, 'merge');
    await merged.importBackup(backupPath, BackupImportMode.merge);
    await expectArrived(merged, 'a second merge changes nothing');

    // replace: the books the library held are gone, the text link arrives
    final replaced = Directory.systemTemp.createTempSync('golpo-estimate-rep-');
    addTearDown(() => replaced.deleteSync(recursive: true));
    final other = _Run(tester, replaced)..bookId = run.bookId;
    other.db = await other.openDatabase();
    await other.real(() async {
      final container = ProviderContainer();
      await DriftLibraryRepository(
        other.db,
        features: container.read(libraryFeatureRegistryProvider),
      ).createBook(const NewBook(title: 'Decoy'));
      container.dispose();
    });
    await other.importBackup(backupPath, BackupImportMode.replace);
    await expectArrived(other, 'replace');
    expect(
      await other.real(() => other.db.select(other.db.items).get()),
      hasLength(1),
      reason: 'replace: the decoy book is gone',
    );
    await other.real(other.db.close);

    // the merged library on screen: the card says the file is missing; add
    // the file again and the corrected estimate is back where it was
    final again = FakeTextFilePicker(
      PickedTextFile(
        name: 'Journey.txt',
        sizeBytes: textFile.lengthSync(),
        path: textFile.path,
      ),
    );
    merged.picker = again;
    await merged.open(reuseDatabase: true);
    final mergedCard = merged.container.read(companionTextCardPortProvider);
    expect(
      await merged.drive(() => mergedCard.watch(run.bookId).first),
      isA<CardFileMissing>(),
      reason: 'a restored text row has no file',
    );
    expect(
      await merged.drive(() => mergedCard.fixMissingFile(run.bookId)),
      CardActionResult.done,
    );
    await merged.drive(
      () => mergedCard
          .watch(run.bookId)
          .firstWhere((s) => s is CardLinked)
          .timeout(const Duration(seconds: 20)),
    );
    await _expectArrivedAfterReattach(merged);
    await merged.waitFor(
      'the book "$_bookTitle" in the restored library list',
      () => find.text(_bookTitle).evaluate().isNotEmpty,
    );
    await tester.tap(find.text(_bookTitle).first);
    await merged.settle();
    await merged.waitFor(
      'the player to hold the book',
      () => merged.bookLoaded,
    );
    await merged.command((e) => e.pause());
    await merged.waitFor(
      'the mini player of the restored library',
      () => merged.shows(miniPlayerOpenKey),
    );
    await tester.tap(find.byKey(miniPlayerOpenKey));
    await merged.settle();
    await merged.waitFor(
      'the Text tab of the player',
      () => merged.shows(playerTabTextKey),
    );
    await tester.tap(find.byKey(playerTabTextKey));
    await merged.settle(30);
    await merged.expectAt(
      0,
      6,
      ms: 560000,
      word: 193,
      anchors: corrected,
      step: 'after the restore, text added again',
    );
    await merged.close();
    handle.dispose();
  });
}
