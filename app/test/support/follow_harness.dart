// A composed reader with follow mode on fakes: a playing chapter and matches
// the test drives (task 3.11), for the follow tests and their BDD steps.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/auto_scroll/auto_scroll_providers.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/chrome/listen_from_chapter.dart';
import 'package:golpo/features/player/text/chrome/paragraph_actions_providers.dart';
import 'package:golpo/features/player/text/chrome/reader_screen_body.dart';
import 'package:golpo/features/player/text/chrome/reader_top_row.dart';
import 'package:golpo/features/player/text/chrome/state_icon_button.dart';
import 'package:golpo/features/player/text/follow_providers.dart';
import 'package:golpo/features/player/text/reader/reader_source.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../features/player/text/reader_fixtures.dart';
import 'chrome_harness.dart';

final _audioProvider = NotifierProvider<_Audio, int?>(_Audio.new);

int _initialAudio = 0;

class _Audio extends Notifier<int?> {
  @override
  int? build() => _initialAudio;

  // ignore: use_setters_to_change_properties
  void set(int? value) => state = value;
}

final _playbackProvider = NotifierProvider<_Playback, AutoScrollPlayback?>(
  _Playback.new,
);

AutoScrollPlayback? _initialPlayback;

class _Playback extends Notifier<AutoScrollPlayback?> {
  @override
  AutoScrollPlayback? build() => _initialPlayback;

  // ignore: use_setters_to_change_properties
  void set(AutoScrollPlayback? value) => state = value;
}

/// A text in memory that also gives its word index (what the estimate is
/// computed from).
final class IndexedReaderSource
    implements ReaderTextSource, WordIndexSource, ListeningSearchSource {
  IndexedReaderSource(this.inner);

  final FakeReaderSource inner;

  /// How many times the index was asked for.
  int indexAsks = 0;

  List<TextChapter> get chapters => inner.chapters;

  /// Every chapter load asked for, in order.
  List<int> get loads => inner.loads;

  int globalIndex(int c, int b) => inner.globalIndex(c, b);

  @override
  TextManifest get manifest => inner.manifest;

  @override
  Future<TextChapter?> loadChapter(int index) => inner.loadChapter(index);

  @override
  String? imageFile(String path) => inner.imageFile(path);

  /// The search of the app, but on this isolate.
  @override
  ListeningTextSearch listeningSearch(WordIndex index) =>
      (heard, estimate, cancelled) => findByListening(
        heard: heard,
        index: index,
        readChapter: (c) => chapters[c],
        estimate: estimate,
      );

  @override
  Future<WordIndex?> wordIndex() async {
    indexAsks++;
    final builder = WordIndexBuilder(chapterCount: chapters.length);
    for (final c in chapters) {
      builder.addChapter(c);
    }
    return builder.finish(1);
  }
}

/// A [ListenFromPort] that records the calls the follow actions make: only
/// chapter navigation exists on it, so no position seek can happen.
final class FakeListenFromPort implements ListenFromPort {
  FakeListenFromPort({this.bookId = chromeBook, this.chapters = 6});

  final String? bookId;
  final int chapters;

  /// Called with the index after a chapter seek (the rig moves the audio).
  void Function(int index)? onSeek;

  /// Every `seekToChapter` index.
  final chapterSeeks = <int>[];

  /// What a seek waits for before the audio moves, as the real player's does.
  Future<void>? seekTakes;

  @override
  Future<String?> loadedBookId() async => bookId;

  @override
  Future<String?> seekToChapter(int index) async {
    chapterSeeks.add(index);
    await seekTakes;
    onSeek?.call(index);
    return 'Chapter ${index + 1} of $chapters, Audio $index';
  }
}

/// A [ParagraphActionsPort] that records the position seeks: the only way the
/// paragraph actions move the audio.
final class FakeParagraphPort implements ParagraphActionsPort {
  FakeParagraphPort({
    this.bookId = chromeBook,
    this.durationMs = 40 * 60 * 1000,
    this.origin = AudioChapterOrigin.metadata,
  });

  final String? bookId;
  final int durationMs;
  final AudioChapterOrigin origin;

  /// Called after a seek with the chapter and the milliseconds in it (the
  /// rig moves the audio; the play state is not touched, as the engine's).
  void Function(int chapter, int ms)? onSeek;

  /// Every `seekInChapter` call, in order.
  final seeks = <(int, int)>[];

  /// What a seek waits for before the audio moves, as the real player's does.
  Future<void>? seekTakes;

  @override
  Future<String?> loadedBookId() async => bookId;

  @override
  Future<AudioChapterFacts?> chapterFacts(int index) async =>
      AudioChapterFacts(durationMs: durationMs, origin: origin);

  @override
  Future<void> seekInChapter(int index, int ms) async {
    seeks.add((index, ms));
    await seekTakes;
    onSeek?.call(index, ms);
  }
}

/// A reader over fakes with a playing chapter and matches the test drives.
final class FollowRig {
  FollowRig({
    int chapters = 6,
    List<int?>? matches,
    bool dark = true,
    Size size = const Size(360, 640),
    double textScale = 1,
    bool shown = true,
    int audio = 0,
    this.engineBook = chromeBook,
    this.estimates = false,
    this.durationMs = 40 * 60 * 1000,
    this._positionMs = 5 * 60 * 1000,
    this._playing = true,
    this.points = const [],
    this.db,
    this.origin = AudioChapterOrigin.metadata,
    int blocks = 40,
    Stream<ReaderAppearance>? appearance,
    List<TextChapter>? texts,
    this.onPlayback,
    List<dynamic>? listening,
  }) : initialAudio = audio,
       matchList = matches ?? List<int?>.generate(chapters, (i) => i),
       shownNotifier = ValueNotifier(shown),
       source = FakeReaderSource(
         texts ?? titledChapters(chapters, blocks: blocks),
       ) {
    engine = FakeListenFromPort(chapters: matchList.length, bookId: engineBook);
    paragraphPort = FakeParagraphPort(
      bookId: engineBook,
      durationMs: durationMs,
      origin: origin,
    );
    indexed = IndexedReaderSource(source);
    rig = ChromeRig(
      source,
      dark: dark,
      size: size,
      textScale: textScale,
      textShown: shownNotifier,
      appearance: appearance,
      listening: listening != null,
      overrides: [
        ...?listening,
        listenFromPortProvider.overrideWithValue(engine),
        paragraphActionsPortProvider.overrideWithValue(paragraphPort),
        if (db != null) ...[
          correctionPointStoreProvider.overrideWith(
            (ref) => CorrectionPointStore(db!),
          ),
          chapterEstimateSourceProvider.overrideWith(
            (ref) => ChapterEstimateSource(db!),
          ),
        ],
        followAudioChapterProvider.overrideWith(
          (ref, id) => ref.watch(_audioProvider),
        ),
        followMatchesProvider.overrideWith((ref, id) async* {
          yield FollowMatches(matchList);
          yield* _matches.stream;
        }),
        if (!estimates)
          autoScrollPlaybackProvider.overrideWith((ref, id) => null)
        else ...[
          autoScrollPlaybackProvider.overrideWith(
            (ref, id) => ref.watch(_playbackProvider),
          ),
          autoScrollEstimateWatcherProvider.overrideWithValue(
            db == null ? _watch : _watchReal,
          ),
          autoScrollClockProvider.overrideWithValue(() => clock),
        ],
      ],
    );
    if (estimates) rig.openWith = (_) async => ReaderOpened(indexed);
  }

  /// Whether the audio has a position the estimate is computed from (the
  /// scripted playback of task 3.21): the estimate, the marker and
  /// auto-scroll exist only then.
  final bool estimates;

  /// Called when the scripted playback changed.
  final void Function()? onPlayback;

  /// The length of every audio chapter, in milliseconds.
  final int durationMs;

  /// The correction points the estimate passes through.
  final List<TextCorrectionPoint> points;

  /// The text with its word index.
  late final IndexedReaderSource indexed;

  /// The clock the scroll policy reads; moves with `tick`.
  Duration clock = Duration.zero;

  /// The scroll offset after each tick.
  final List<double> offsets = [];

  int _positionMs;
  bool _playing;

  int get positionMs => _positionMs;

  /// The audio chapter being played (zero-based).
  int? get audioChapter => container.read(_audioProvider);
  bool get playing => _playing;

  Stream<ChapterEstimate> _watch({
    required String bookId,
    required int audioChapter,
    required WordIndex? index,
    required AudioChapterOrigin origin,
    required int durationMs,
    required int? textChapter,
  }) => Stream.value(
    buildChapterEstimate(
      index: index,
      origin: origin,
      durationMs: durationMs,
      textChapter: textChapter,
      points: points,
    ),
  );

  Stream<ChapterEstimate> _watchReal({
    required String bookId,
    required int audioChapter,
    required WordIndex? index,
    required AudioChapterOrigin origin,
    required int durationMs,
    required int? textChapter,
  }) => ChapterEstimateSource(db!).watch(
    bookId: bookId,
    audioChapter: audioChapter,
    index: index,
    origin: origin,
    durationMs: durationMs,
    textChapter: textChapter,
  );

  AutoScrollPlayback _playbackNow(int? chapter) => AutoScrollPlayback(
    audioChapter: chapter ?? 0,
    positionMs: _positionMs,
    durationMs: durationMs,
    origin: origin,
    playing: _playing,
    speed: speed,
  );

  /// The playback speed.
  double speed = 1;

  void _push() {
    if (!estimates) return;
    onPlayback?.call();
    final chapter = container.read(_audioProvider);
    container
        .read(_playbackProvider.notifier)
        .set(chapter == null ? null : _playbackNow(chapter));
  }

  /// Plays or pauses.
  void setPlaying(bool value) {
    _playing = value;
    _push();
  }

  /// Changes the playback speed.
  void setSpeed(double value) {
    speed = value;
    _push();
  }

  /// Puts the audio at [ms] of its chapter (a seek).
  void seekTo(int ms) {
    _positionMs = ms;
    _push();
  }

  /// The library database the estimate and the corrections are read from and
  /// written to (real stores), or null for scripted estimates.
  final LibraryDatabase? db;

  /// How the audio chapters are made (whole-book audio is one chapter).
  final AudioChapterOrigin origin;

  late final FakeParagraphPort paragraphPort;

  final int initialAudio;
  final String engineBook;
  late final FakeListenFromPort engine;

  /// The reader's place when a scenario step noted it.
  TextLocation? marked;

  /// The global index of the block the marker was in when a step noted it.
  int? markedBlock;

  /// What a step measured of the marker, in order.
  final List<double> markedLengths = [];

  /// Leaves follow mode and shows text chapter [index] by hand, as the user
  /// does with the contents.
  Future<void> readChapter(WidgetTester tester, int index) async {
    await userDrag(tester);
    await controller.jumpTo(TextLocation(chapterIndex: index));
    await settle(tester);
  }

  final List<int?> matchList;
  final ValueNotifier<bool> shownNotifier;
  final FakeReaderSource source;
  late final ChromeRig rig;
  final _matches = StreamController<FollowMatches>.broadcast();

  ProviderContainer? _container;

  ProviderContainer get container => _container!;

  Future<void> pump(WidgetTester tester) async {
    _initialAudio = initialAudio;
    _initialPlayback = estimates ? _playbackNow(initialAudio) : null;
    addTearDown(() => _initialPlayback = null);
    engine.onSeek = audio;
    paragraphPort.onSeek = (chapter, ms) {
      if (chapter != audioChapter) {
        container.read(_audioProvider.notifier).set(chapter);
      }
      seekTo(ms);
    };
    await rig.pump(tester);
    _container = ProviderScope.containerOf(
      tester.element(find.byType(ReaderScreenBody)),
    );
    addTearDown(_matches.close);
  }

  void audio(int? chapter) {
    container.read(_audioProvider.notifier).set(chapter);
    if (estimates) {
      _positionMs = 0;
      _push();
    }
  }

  /// The visible text of the strip's note, or null.
  String? noAudioNote(WidgetTester tester) {
    final note = find.byKey(noAudioNoteKey);
    if (note.evaluate().isEmpty) return null;
    return tester
        .widget<Text>(find.descendant(of: note, matching: find.byType(Text)))
        .data;
  }

  void matches(List<int?> next) => _matches.add(FollowMatches(next));

  ReaderController get controller => rig.controller!;

  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 400));
    await rig.settle(tester);
    await tester.pump(const Duration(seconds: 1));
  }

  String title(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(readerChapterTitleKey)).data!;

  Future<void> userDrag(WidgetTester tester, {double dy = -200}) async {
    await tester.drag(
      find.byType(CustomScrollView),
      Offset(0, dy),
      warnIfMissed: false,
    );
    await rig.settle(tester);
  }
}

/// What the position button says in its tooltip, "Estimated position, on",
/// after checking that its icon and colour say the same.
String followIndicatorText(WidgetTester tester) {
  final button = find.byKey(followIndicatorKey);
  Finder inside(Type type) =>
      find.descendant(of: button, matching: find.byType(type));
  final text = tester.widget<Tooltip>(inside(Tooltip)).message!;
  final scheme = Theme.of(tester.element(button)).colorScheme;
  expect(
    (
      tester.widget<Icon>(inside(Icon)).icon,
      tester.widget<IconButton>(inside(IconButton)).color,
    ),
    text.endsWith(', on')
        ? (Icons.my_location, scheme.primary)
        : text.endsWith(', off')
        ? (Icons.location_disabled, scheme.onSurfaceVariant)
        : (Icons.wrong_location, topRowRed(scheme)),
  );
  return text;
}

/// The follow rig of the running BDD scenario.
FollowRig? _scenario;

FollowRig get followScenario => _scenario!;

/// The follow rig of the running BDD scenario, or null when none is open.
FollowRig? get followScenarioOrNull => _scenario;

/// Opens a follow rig for the running scenario.
Future<FollowRig> openFollow(
  WidgetTester tester, {
  int chapters = 6,
  int audio = 0,
  List<int?>? matches,
  Size size = const Size(360, 640),
  bool estimates = false,
  int positionMs = 5 * 60 * 1000,
  bool playing = true,
  LibraryDatabase? db,
  int blocks = 40,
  int durationMs = 40 * 60 * 1000,
  List<TextChapter>? texts,
}) async {
  final rig = FollowRig(
    db: db,
    texts: texts,
    blocks: blocks,
    durationMs: durationMs,
    chapters: chapters,
    audio: audio,
    matches: matches,
    size: size,
    estimates: estimates,
    positionMs: positionMs,
    playing: playing,
  );
  _scenario = rig;
  addTearDown(() => _scenario = null);
  await rig.pump(tester);
  await rig.settle(tester);
  return rig;
}

/// The text chapter (zero-based) that has no audio chapter in
/// [openUnmatchedTextChapter].
const int unmatchedTextChapter = 4;

/// Opens a reader whose text chapter [unmatchedTextChapter] has no audio
/// match, and shows that chapter the way the user gets there by hand.
Future<FollowRig> openUnmatchedTextChapter(WidgetTester tester) async {
  final f = await openFollow(tester, matches: [0, 1, 2, 3, null, 5], audio: 1);
  await f.readChapter(tester, unmatchedTextChapter);
  return f;
}
