// The Text tab with "Find the place by listening" on (locate-by-listening
// tasks 6.2 and 6.3): the real service, search, stores and estimate over a
// scripted player. The fake recogniser hears what the narrator says at the
// asked seconds of the file, so a wrong clock gives a wrong place.
import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/review/review_port.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/chrome/passing_message.dart';
import 'package:golpo/features/player/text/chrome/reader_top_row.dart';
import 'package:golpo/features/player/text/follow_providers.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/player/text/listening/listening_providers.dart';
import 'package:golpo/features/player/text/reader/reader_source.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/platform/listening/speech_window_recogniser_provider.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart' show showDialog;

import 'auto_scroll_harness.dart';
import 'fake_chapter_review_port.dart';
import 'paragraph_actions_harness.dart';
import 'reader_highlight_checks.dart';

const int _blocks = 40;
const int _blockWords = 40;
const int _msPerWord = 400;

/// How long every audio chapter is: the text at one word every 400 ms.
const int listeningChapterMs = _blocks * _blockWords * _msPerWord;

/// Where the audio stands: the estimate is block [estimatedBlock].
const int listeningPositionMs = 5 * 60 * 1000;
const int estimatedBlock = listeningPositionMs ~/ (_blockWords * _msPerWord);

/// The block the narrator is in there, by default.
const int narratedBlock = estimatedBlock + 12;

class _Playback extends Notifier<PlaybackState?> {
  @override
  PlaybackState? build() => null;

  // ignore: use_setters_to_change_properties
  void set(PlaybackState? value) => state = value;
}

/// How many words a sentence has in a tab opened with `sentences`.
const int sentenceWords = 10;

/// Chapters of words that occur nowhere else, with or without punctuation.
List<TextChapter> _texts(int count, {required bool sentences}) {
  const parts = ['ba', 'do', 'ki', 'lu', 'me', 'no', 'pra', 'sti', 'ta', 'vor'];
  return [
    for (var c = 0; c < count; c++)
      () {
        final random = Random(c + 1);
        String word() =>
            [for (var k = 0; k < 4; k++) parts[random.nextInt(parts.length)]]
                .join();
        return TextChapter(
          id: 'c$c',
          title: 'Title $c',
          blocks: [
            for (var b = 0; b < _blocks; b++)
              ParagraphBlock([
                TextRun(
                  [
                    for (var w = 0; w < _blockWords; w++)
                      !sentences
                          ? word()
                          : switch (w % sentenceWords) {
                              0 => word().replaceRange(0, 1, 'K'),
                              const (sentenceWords - 1) => '${word()}.',
                              _ => word(),
                            },
                  ].join(' '),
                ),
              ]),
          ],
        );
      }(),
  ];
}

/// The matcher behind "Match this chapter": the review screen's fake, whose
/// matches reach the reader.
final class _MatchPort implements ChapterMatchReviewPort {
  _MatchPort(this.inner, this.changed);

  final FakeReviewPort inner;
  final void Function() changed;

  @override
  Future<MatchEdit> setTextChapter(String bookId, int audio, int text) async {
    final edit = await inner.setTextChapter(bookId, audio, text);
    changed();
    return edit;
  }

  @override
  Future<MatchSnapshot> undo(String bookId, MatchUndo undo) async {
    final back = await inner.undo(bookId, undo);
    changed();
    return back;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

/// A Text tab that can listen.
final class ListeningTabRig {
  ListeningTabRig._(
    LibraryDatabase db, {
    required bool shown,
    required int audio,
    required int positionMs,
    required bool dark,
    required Size size,
    required double textScale,
    required bool sentences,
    required bool android,
    required bool offered,
    required this.language,
  }) {
    final texts = _texts(_chapters, sentences: sentences);
    _words = [
      for (final chapter in texts)
        [
          for (final block in chapter.blocks)
            ...((block as ParagraphBlock).spans.first as TextRun).text.split(
              ' ',
            ),
        ],
    ];
    recogniser.answer = hear;
    follow = FollowRig(
      chapters: _chapters,
      texts: texts,
      estimates: true,
      db: db,
      audio: audio,
      positionMs: positionMs,
      durationMs: listeningChapterMs,
      shown: shown,
      dark: dark,
      size: size,
      textScale: textScale,
      onPlayback: _push,
      listening: [
        listeningSwitchShownProvider.overrideWithValue(offered),
        listeningLanguageProvider.overrideWithValue(language),
        listeningOnAndroidProvider.overrideWithValue(android),
        libraryDatabaseProvider.overrideWith((ref) => db),
        listeningPlaybackProvider.overrideWith(
          (ref) => ref.watch(_playbackProvider),
        ),
        listeningSleepTimerProvider.overrideWith(
          (ref) =>
              () => sleep,
        ),
        speechWindowRecogniserProvider.overrideWithValue(recogniser),
        chapterMatchReviewPortProvider.overrideWithValue(
          _MatchPort(
            review,
            () => follow.matches([for (final row in review.rows) row.text]),
          ),
        ),
      ],
    );
  }

  static const int _chapters = 8;

  static final _playbackProvider = NotifierProvider<_Playback, PlaybackState?>(
    _Playback.new,
  );

  final String language;
  late final FollowRig follow;
  late final List<List<String>> _words;
  final recogniser = FakeSpeechWindowRecogniser();
  final review = FakeReviewPort(
    rows: reviewRows(_chapters),
    meta: reviewMeta(
      audioTitles: numberedTitles(_chapters),
      textTitles: numberedTitles(_chapters),
    ),
  );
  SleepTimerState sleep = SleepTimerState.idle;

  /// Every message the Text tab showed, in order.
  final List<String> seen = [];

  /// Whether the position button was in the top row, in every frame since the
  /// row was first there; a value that stays is one entry.
  final List<bool> positionButton = [];

  void _watchFrames() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!identical(_scenario, this)) return;
    if (find.byType(ReaderTopRow).evaluate().isNotEmpty) {
      final shown = find.byKey(followIndicatorKey).evaluate().isNotEmpty;
      if (positionButton.lastOrNull != shown) positionButton.add(shown);
    }
    _watchFrames();
  });

  /// The text follows, and the marker is in view, in block [block] of audio
  /// chapter [audio].
  void expectBackAt(WidgetTester tester, int audio, int block) {
    expect(following, isTrue);
    expect(follow.markerBlock(tester), follow.global(audio, block));
    expect(
      follow.markerFraction(tester),
      inInclusiveRange(kAutoScrollZoneTop, kAutoScrollZoneBottom),
    );
  }

  /// The text chapter and the block the narrator is in at [ms] of an audio
  /// chapter; null for sound that is not in the text.
  (int chapter, int block)? Function(int audio, int ms) narrator =
      (audio, ms) => (
        audio,
        ms ~/ (_blockWords * _msPerWord) + narratedBlock - estimatedBlock,
      );

  static final _timeline = BookTimeline(
    fileDurations: const [
      Duration(milliseconds: listeningChapterMs * _chapters),
    ],
    chapters: [
      for (var i = 0; i < _chapters; i++)
        PlayableChapter(
          index: i,
          title: 'Audio $i',
          start: const Duration(milliseconds: listeningChapterMs) * i,
          end: const Duration(milliseconds: listeningChapterMs) * (i + 1),
        ),
    ],
  );

  /// The position in the book, which is also the one in its one file.
  Duration get position => Duration(
    milliseconds: follow.audioChapter! * listeningChapterMs + follow.positionMs,
  );

  void _push() {
    follow.container
        .read(_playbackProvider.notifier)
        .set(
          PlaybackState(
            status: follow.playing
                ? PlaybackStatus.playing
                : PlaybackStatus.paused,
            bookId: 'book-1',
            book: const PlayableBook(
              id: 'book-1',
              title: 'The Book',
              files: [
                PlayableFile(
                  index: 0,
                  location: '/books/0.mp3',
                  duration: Duration(
                    milliseconds: listeningChapterMs * _chapters,
                  ),
                ),
              ],
            ),
            timeline: _timeline,
            position: position,
            availability: FileAvailability(1, const {0}),
          ),
        );
  }

  /// The words [from] to [to] (zero-based, [to] not included) of block [block]
  /// of text chapter [chapter], as they stand there.
  String wordsOf(int chapter, int block, int from, int to) => _words[chapter]
      .sublist(block * _blockWords + from, block * _blockWords + to)
      .join(' ');

  /// The sentence with the last word that is said at [listeningPositionMs] of
  /// audio chapter 1, word 30 of its paragraph, in a tab with `sentences`.
  String get heardSentence => wordsOf(1, narratedBlock, 20, 30);

  /// The whole of that block.
  String paragraphOf(int chapter, int block) =>
      wordsOf(chapter, block, 0, _blockWords);

  /// What the narrator says in [request].
  SpeechWindowResult hear(SpeechWindowRequest request) {
    final words = <RecognisedWord>[];
    final count = request.duration.inMilliseconds ~/ _msPerWord;
    for (var i = 0; i < count; i++) {
      final at = request.start.inMilliseconds + i * _msPerWord;
      final audio = at ~/ listeningChapterMs;
      final ms = at % listeningChapterMs;
      final said = narrator(audio, ms);
      if (said == null) continue;
      final word =
          said.$2 * _blockWords + ms % (_blockWords * _msPerWord) ~/ _msPerWord;
      words.add(
        RecognisedWord(
          _words[said.$1][word],
          startMs: i * _msPerWord,
          endMs: (i + 1) * _msPerWord,
        ),
      );
    }
    return SpeechWindowWords(words);
  }

  /// Turns the switch.
  void setOn(bool value) {
    final control = follow.container.read(listeningSwitchProvider.notifier);
    unawaited(value ? control.turnOn() : control.turnOff());
  }

  /// What the listener has chosen, as it is stored.
  Future<ListeningChoice> choice(WidgetTester tester) => driven(
    tester,
    () => ListeningSetting(DriftSettingsStore(follow.db!)).choice(),
  );

  /// The same without a frame, for an app that is away.
  Future<ListeningChoice> choiceNow(WidgetTester tester) async =>
      (await tester.runAsync(
        () => ListeningSetting(DriftSettingsStore(follow.db!)).choice(),
      ))!;

  /// Closes the reader, as with the player, and opens it again in the same
  /// app.
  Future<void> reopen(WidgetTester tester) async {
    await follow.rig.reopen(tester);
    await settle(tester);
  }

  /// Lets the database, the search and the frames that follow finish.
  Future<void> settle(WidgetTester tester) async {
    await let(tester, const Duration(milliseconds: 2500));
    await tester.pump(const Duration(milliseconds: 100));
  }

  /// Lets [time] pass, also for the database and the search.
  Future<void> let(WidgetTester tester, Duration time) async {
    for (var i = 0; i < time.inMilliseconds ~/ 100; i++) {
      follow.clock += const Duration(milliseconds: 100);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 4)),
      );
      _look(tester);
    }
  }

  void _look(WidgetTester tester) {
    final now = message(tester);
    if (now != null && (seen.isEmpty || seen.last != now)) seen.add(now);
  }

  /// What the Text tab says now, for a while or until it is answered; null
  /// for nothing.
  String? message(WidgetTester tester) {
    for (final key in [passingMessageKey, listeningQuestionKey]) {
      final texts = find.descendant(
        of: find.byKey(key),
        matching: find.byType(Text),
      );
      if (texts.evaluate().isNotEmpty) {
        return tester.widget<Text>(texts.first).data;
      }
    }
    return null;
  }

  /// Lets a message go that goes by itself.
  Future<void> letMessageGo(WidgetTester tester) =>
      let(tester, passingMessageTime + const Duration(seconds: 1));

  /// What Golpo tried, the newest first.
  List<ListeningAttempt> get attempts =>
      follow.container.read(listeningAttemptLogProvider).attempts;

  /// Plays on where the audio is, and waits for the answer. The position
  /// stands still.
  Future<void> play(WidgetTester tester) async {
    follow.setPlaying(true);
    await settle(tester);
  }

  /// Lets the book play on for [time], so that the position moves.
  Future<void> playOnFor(WidgetTester tester, Duration time) async {
    for (var i = 0; i < time.inSeconds; i++) {
      follow.seekTo(follow.positionMs + 1000);
      await let(tester, const Duration(seconds: 1));
    }
  }

  /// Pauses while the device is hot, so that Golpo does not listen.
  Future<void> pauseUnheard(WidgetTester tester) async {
    recogniser.loadNow = const DeviceLoad(hot: true);
    await pause(tester);
    recogniser.loadNow = const DeviceLoad();
    expect(recogniser.requests, isEmpty);
  }

  /// Lets time pass until something is marked; how long that took.
  Future<Duration> untilMarked(WidgetTester tester) async {
    const tick = Duration(milliseconds: 100);
    var time = Duration.zero;
    while (markedText(tester) == null) {
      if (time > const Duration(seconds: 6)) fail('nothing was marked');
      await let(tester, tick);
      time += tick;
    }
    return time;
  }

  NavigatorState _navigator(WidgetTester tester) =>
      tester.state<NavigatorState>(find.byType(Navigator).first);

  /// Puts a dialog over the reader.
  void openDialog(WidgetTester tester) => unawaited(
    showDialog<void>(
      context: _navigator(tester).context,
      useRootNavigator: false,
      builder: (_) => const SizedBox(),
    ),
  );

  /// Closes it again.
  void closeDialog(WidgetTester tester) => _navigator(tester).pop();

  FocusNode _contents(WidgetTester tester) => Focus.of(
    tester.element(
      find.descendant(
        of: find.byKey(readerContentsButtonKey),
        matching: find.byType(Icon),
      ),
    ),
  );

  /// Puts the keyboard focus on the button for the contents.
  void focusContents(WidgetTester tester) => _contents(tester).requestFocus();

  /// Whether it is there.
  bool contentsHasFocus(WidgetTester tester) =>
      _contents(tester).hasPrimaryFocus;

  /// Pauses where the audio is, and waits for the answer.
  Future<void> pause(WidgetTester tester) async {
    follow.setPlaying(false);
    await settle(tester);
  }

  /// Taps the button with [key], and waits for what it does.
  Future<void> tap(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.tap(find.byKey(key));
    await tester.pump();
    _look(tester);
    await settle(tester);
  }

  /// [tap] for the button named [label], with the keyboard focus on it
  /// where it can have it.
  Future<void> tapText(WidgetTester tester, String label) async {
    final text = find.text(label);
    await tester.ensureVisible(text);
    Focus.of(tester.element(text)).requestFocus();
    await tester.pump();
    follow.rig.said.clear();
    await tester.tap(text);
    await tester.pump();
    _look(tester);
    await settle(tester);
  }

  /// The places found by listening in audio chapter [audio].
  Future<List<TextCorrectionPoint>> heard(WidgetTester tester, int audio) =>
      driven(
        tester,
        () => HeardPointStore(follow.db!).pointsFor('book-1', audio),
      );

  /// Whether the text follows the audio.
  bool get following => follow.container
      .read(textFollowControllerProvider('book-1'))
      .state
      .following;

  /// The global index of the block the estimate is in, in view or not.
  int? get markerAt {
    final marker = follow.controller.markerListenable.value;
    return marker == null ? null : follow.global(marker.chapter, marker.block);
  }

  /// Notes where the reader and the marker are.
  void mark(WidgetTester tester) {
    follow
      ..marked = follow.controller.location
      ..markedBlock = markerAt;
  }

  /// Neither the page nor the marker moved since [mark].
  void expectNothingMoved(WidgetTester tester) {
    expect(follow.controller.location, follow.marked);
    expect(markerAt, follow.markedBlock);
  }
}

ListeningTabRig? _scenario;

/// Where the text was left, for a scenario that opens it later.
TextLocation? textLeftAt;

/// The Text tab of the running test.
ListeningTabRig get listeningTab => _scenario!;

/// The same, or null while none is open.
ListeningTabRig? get listeningTabOrNull => _scenario;

/// Opens the reader of a playing book. Without [at] the audio is first at the
/// start of the chapter, where opening the tab does not listen, and then goes
/// to [listeningPositionMs]. [leftAt] is where the listener had scrolled to
/// when the text was closed. Without [hears] the opening finds no place. [on]
/// is what the listener has chosen before, null for nothing yet; [offered] is
/// false where Settings has no switch.
Future<ListeningTabRig> openListeningTab(
  WidgetTester tester, {
  bool? on = true,
  bool offered = true,
  bool shown = true,
  int audio = 1,
  int? at,
  bool dark = true,
  Size size = const Size(360, 640),
  double textScale = 1,
  String language = 'en',
  SpeechSupport support = SpeechSupport.ready,
  bool searchable = true,
  TextLocation? leftAt,
  bool hears = true,
  bool sentences = false,
  bool android = false,
}) async {
  final db = await linkedLibrary(tester);
  if (on != null) {
    await driven(
      tester,
      () => ListeningSetting(DriftSettingsStore(db)).setOn(on: on),
    );
  }
  final rig = ListeningTabRig._(
    db,
    offered: offered,
    shown: shown,
    audio: audio,
    positionMs: at ?? 1000,
    dark: dark,
    size: size,
    textScale: textScale,
    sentences: sentences,
    android: android,
    language: language,
  );
  rig.recogniser.supportNow = support;
  if (!hears) {
    rig.recogniser.answer = (_) => const SpeechWindowWords([]);
  }
  if (leftAt != null) {
    rig.follow.rig.positions
      ..restoredAt = leftAt
      ..freeMark = true;
  }
  if (!searchable) {
    rig.follow.rig.openWith = (_) async => ReaderOpened(rig.follow.source);
  }
  _scenario = rig;
  rig._watchFrames();
  addTearDown(() => _scenario = null);
  await rig.follow.pump(tester);
  unmountAtEnd(tester);
  rig._push();
  await rig.settle(tester);
  if (at == null) {
    rig.follow.seekTo(listeningPositionMs);
    await rig.settle(tester);
  }
  rig.mark(tester);
  return rig;
}

/// The switch is off, and Golpo asks nothing more: not at play and pause, not
/// after a look at the cover, and not when the text is opened again.
Future<void> expectOffAndNeverAskedAgain(WidgetTester tester) async {
  final tab = listeningTab;
  expect(await tab.choice(tester), ListeningChoice.off);
  await tab.letMessageGo(tester);
  Future<void> nothing() async {
    await tab.pause(tester);
    await tab.play(tester);
    expect(find.byKey(listeningQuestionKey), findsNothing);
  }

  await nothing();
  tab.follow.shownNotifier.value = false;
  await tab.settle(tester);
  tab.follow.shownNotifier.value = true;
  await nothing();
  await tab.reopen(tester);
  await nothing();
  expect(tab.recogniser.requests, isEmpty);
  expect(await tab.choice(tester), ListeningChoice.off);
}

/// One recognition ran, for the seconds before the place the audio is at.
void expectOneRecognitionHere() {
  final tab = listeningTab;
  final request = tab.recogniser.requests.single;
  expect(request.start + request.duration, tab.position);
}

/// Opens the tab in audio chapter [audio], pauses, and hears text chapter
/// [text]: the line about another chapter shows.
Future<ListeningTabRig> openChapterSuggestion(
  WidgetTester tester, {
  int audio = 5,
  int text = 6,
}) async {
  final tab = await openListeningTab(tester, audio: audio);
  tab.narrator = (_, _) => (text, estimatedBlock);
  await tab.pause(tester);
  expect(find.byKey(chapterSuggestionKey), findsOneWidget);
  return tab;
}
