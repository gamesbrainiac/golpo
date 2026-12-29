/// A book, its text and a narrator for the tests of the listening service: the
/// fake recogniser hears what the narrator says at the asked seconds of the
/// asked FILE, so a wrong clock gives a wrong place.
library;

import 'dart:async';
import 'dart:math';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart' show FakeClock;
import 'package:test/test.dart';

import 'companion_backup_device.dart';
import 'listening_support.dart';

/// Words a paragraph.
const paragraphWords = 20;

/// Words a text chapter: with [msPerWord], 20 minutes of narration.
const chapterWords = 4000;

/// What the narrator says from word [from] (0-based) of text chapter
/// [chapter], one word every [msPerWord].
typedef Said = ({int chapter, int from});

/// Words before the last narrated paragraph of [endingChapter].
const endingStoryWords = 6720;

/// The last narrated words of [endingChapter] (LOC-609): they repeat a phrase.
const endingParagraph =
    'In the wake of a crisis over police brutality, many Americans decided '
    "that their country's problem was that it had too many police officers, "
    'when in fact its problem was it had too few.';

/// A chapter whose narration ends with [endingParagraph]; after it come notes
/// that nobody reads. With [heading] they stand under a heading "Footnotes"
/// and are not counted; without, they count as words of the chapter.
TextChapter endingChapter({bool heading = true}) {
  String words(String name, int from, int count) =>
      [for (var i = from; i < from + count; i++) '$name${i * 7919}'].join(' ');
  ParagraphBlock paragraph(String text) => ParagraphBlock([TextRun(text)]);
  return TextChapter(
    id: 'ending',
    title: 'One',
    blocks: [
      for (var i = 0; i < endingStoryWords; i += 40)
        paragraph(words('story', i, 40)),
      paragraph(endingParagraph),
      if (heading)
        const HeadingBlock(2, [TextRun('Footnotes')])
      else
        paragraph('Footnotes'),
      for (var i = 0; i < 160; i += 40) paragraph(words('note', i, 40)),
    ],
  );
}

/// When the narrator of [endingChapter] has said the last word.
final endingSaidMs =
    (endingStoryWords + countWords(endingParagraph)) * msPerWord;

/// How long the audio chapter goes on after that.
const endingTailMs = 26000;

/// One listening Text tab.
final class ListeningRig {
  ListeningRig._(this.device, this.text, this.timeline, this.matches) {
    recogniser.answer = _hear;
    service = _service();
  }

  /// A rig with [textChapters] chapters. Without [files] the book is one file;
  /// without [chapters] it has one chapter of 20 minutes per text chapter.
  /// [withChapters] false gives a book without any. With [repeatedChapter]
  /// the third text chapter tells the second once more. [texts] are the text's
  /// chapters instead of the made ones.
  static Future<ListeningRig> create({
    int textChapters = 4,
    List<Duration>? files,
    List<Duration>? chapterStarts,
    bool withChapters = true,
    List<int?>? matches,
    bool repeatedChapter = false,
    List<TextChapter>? texts,
  }) async {
    final device = CompanionBackupDevice();
    addTearDown(device.close);
    await device.book('x');
    await device.link('x');
    final text = ListeningBook(
      'made',
      texts ??
          [
            for (var c = 0; c < textChapters; c++)
              _chapter(c, words: repeatedChapter && c == 2 ? 1 : c),
          ],
    );
    const length = Duration(milliseconds: chapterWords * msPerWord);
    final starts =
        chapterStarts ?? [for (var c = 0; c < textChapters; c++) length * c];
    final timeline = BookTimeline(
      fileDurations: files ?? [length * textChapters],
      chapters: [
        if (withChapters)
          for (final (i, s) in starts.indexed)
            PlayableChapter(index: i, title: 'C$i', start: s, end: s),
      ],
    );
    final rig = ListeningRig._(
      device,
      text,
      timeline,
      FollowMatches(
        matches ?? [for (var i = 0; i < timeline.chapters.length; i++) i],
      ),
    );
    addTearDown(rig.service.dispose);
    return rig;
  }

  /// A rig with the one chapter [endingChapter].
  static Future<ListeningRig> ending({bool heading = true}) => create(
    texts: [endingChapter(heading: heading)],
    files: [Duration(milliseconds: endingSaidMs + endingTailMs)],
    chapterStarts: const [Duration.zero],
  );

  static TextChapter _chapter(int c, {required int words}) {
    final random = Random(words + 1);
    const parts = [
      'ba', 'do', 'ki', 'lu', 'me', 'no', 'pra', 'sti', 'ta', 'vor', //
    ];
    String word() =>
        [for (var k = 0; k < 4; k++) parts[random.nextInt(parts.length)]]
            .join();
    return chapterOf('$c', [
      for (var p = 0; p < chapterWords ~/ paragraphWords; p++)
        [for (var w = 0; w < paragraphWords; w++) word()].join(' '),
    ]);
  }

  final CompanionBackupDevice device;
  final ListeningBook text;
  final BookTimeline timeline;
  FollowMatches matches;
  final FakeClock clock = FakeClock();
  final FakeSpeechWindowRecogniser recogniser = FakeSpeechWindowRecogniser();
  SleepTimerState sleep = SleepTimerState.idle;
  final Set<String> unsuitableFiles = {};
  final List<String> problems = [];
  final ListeningAttemptLog attempts = ListeningAttemptLog();
  final List<ListeningState> states = [];
  late ListeningService service;

  /// What is narrated at [ms] of audio chapter [audioChapter]; null for
  /// sound that is no speech. The default reads the matched text from its
  /// first word.
  Said? Function(int audioChapter, int ms) narrator = (chapter, ms) =>
      (chapter: chapter, from: ms ~/ msPerWord);

  /// Words that are said instead, whatever the time.
  List<String>? saysInstead;

  /// Reads a chapter for the search instead of the text itself.
  TextChapter? Function(int chapter)? readsInstead;

  /// Runs before the search.
  void Function()? beforeSearch;

  /// Waits here before the search answers.
  Completer<void>? searchGate;

  /// Windows searched, and the search's answers.
  final List<HeardWindow> searched = [];
  final List<ListeningResult> results = [];
  int searchesCancelled = 0;

  PlaybackState? _state;

  LibraryDatabase get db => device.db;
  HeardPointStore get heard => HeardPointStore(db);
  CorrectionPointStore get own => CorrectionPointStore(db);

  ListeningService _service([SpeechWindowRecogniser? other]) {
    final service = ListeningService(
      bookId: 'x',
      recogniser: other ?? recogniser,
      database: db,
      sleepTimer: () => sleep,
      clock: clock,
      onProblem: problems.add,
      attempts: attempts,
      unsuitableFiles: unsuitableFiles,
    );
    service.states.listen(states.add);
    return service;
  }

  /// The player is closed and opened again.
  Future<void> reopen() => reopenWith(recogniser);

  /// [reopen] with another recogniser.
  Future<void> reopenWith(SpeechWindowRecogniser other) async {
    await service.dispose();
    service = _service(other);
    addTearDown(service.dispose);
  }

  ListeningText get textFacts => ListeningText(
    textId: 't',
    language: language,
    index: text.index,
    matches: matches,
    search: _search,
  );
  String language = 'en';

  Future<ListeningResult> _search(
    HeardWindow heard,
    ChapterEstimate? estimate,
    Future<void> cancelled,
  ) async {
    searched.add(heard);
    unawaited(cancelled.then((_) => searchesCancelled++));
    beforeSearch?.call();
    await searchGate?.future;
    final result = await findByListening(
      heard: heard,
      index: text.index,
      readChapter: readsInstead ?? (c) => text.chapters[c],
      estimate: estimate,
    );
    results.add(result);
    return result;
  }

  SpeechWindowResult _hear(SpeechWindowRequest request) =>
      SpeechWindowWords(wordsOf(request));

  /// What the narrator says in [request].
  List<RecognisedWord> wordsOf(SpeechWindowRequest request) {
    final file = int.parse(request.location.split('/').last.split('.').first);
    final count = request.duration.inMilliseconds ~/ msPerWord;
    final out = <RecognisedWord>[];
    for (var i = 0; i < count; i++) {
      final at = i * msPerWord;
      String? word;
      final instead = saysInstead;
      if (instead != null) {
        word = i < instead.length ? instead[i] : null;
      } else {
        final position = timeline.fromFilePosition(
          file,
          request.start + Duration(milliseconds: at),
        );
        final chapter = timeline.chapterIndexAt(position)!;
        final said = narrator(
          chapter,
          timeline.positionInChapter(position).inMilliseconds,
        );
        if (said != null && said.from < text.words[said.chapter].length) {
          word = text.words[said.chapter][said.from];
        }
      }
      if (word != null) {
        out.add(RecognisedWord(word, startMs: at, endMs: at + msPerWord));
      }
    }
    return out;
  }

  // ------------------------------------------------------------------ player

  /// The switch is on, the text is there, the Text tab hidden or [shown], and
  /// the book plays at [at]: by default too early for the opened tab to listen.
  Future<void> start({
    Duration at = const Duration(seconds: 5),
    bool shown = true,
  }) async {
    service
      ..enabled = true
      ..textChanged(textFacts);
    play(at);
    if (shown) {
      service.textShown = true;
      await service.settled;
    }
  }

  PlaybackState _at(
    Duration position,
    PlaybackStatus status, {
    Set<int>? files,
  }) {
    final count = timeline.fileCount;
    return PlaybackState(
      status: status,
      bookId: 'x',
      book: PlayableBook(
        id: 'x',
        title: 'x',
        files: [
          for (var i = 0; i < count; i++)
            PlayableFile(
              index: i,
              location: '/books/x/$i.mp3',
              duration: timeline.fileDuration(i),
            ),
        ],
      ),
      timeline: timeline,
      position: position,
      fileIndex: timeline.toFilePosition(position).index,
      availability: FileAvailability(
        count,
        files ??
            _state?.availability?.files ??
            {for (var i = 0; i < count; i++) i},
      ),
    );
  }

  void _set(PlaybackState state) => service.playbackChanged(_state = state);

  /// Which files are on the device.
  void filesOnDevice(Set<int> files) => _set(
    _at(
      _state?.position ?? Duration.zero,
      _state?.status ?? PlaybackStatus.ready,
      files: files,
    ),
  );

  /// Plays at [at] (or where it is).
  void play([Duration? at]) =>
      _set(_at(at ?? _state!.position, PlaybackStatus.playing));

  /// Pauses where the audio is.
  void pause([Duration? at]) =>
      _set(_at(at ?? _state!.position, PlaybackStatus.paused));

  /// Seeks, playing or paused as before.
  void seek(Duration to) => _set(_at(to, _state!.status));

  /// Another book is opened in the player.
  void openAnotherBook() => service.playbackChanged(
    const PlaybackState(status: PlaybackStatus.loading, bookId: 'other'),
  );

  /// Pauses at [at], waits the second, and until the answer is there.
  Future<void> pauseAndWait([Duration? at]) async {
    pause(at);
    clock.advance(ListeningPolicy.pressDelay);
    await service.settled;
  }

  /// Plays on at [at], waits the second, and until the answer is there.
  Future<void> playAndWait([Duration? at]) async {
    play(at);
    clock.advance(ListeningPolicy.pressDelay);
    await service.settled;
  }

  /// Waits until the recogniser (answered by hand) has its request.
  Future<void> untilRecognising() async {
    while (!recogniser.isRunning) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Lets everything that is under way finish.
  Future<void> drain() async {
    for (var i = 0; i < 50; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  // ------------------------------------------------------------------ answers

  Future<ChapterEstimate> estimate(int audioChapter) {
    final chapter = timeline.chapters[audioChapter];
    return ChapterEstimateSource(db).estimate(
      bookId: 'x',
      audioChapter: audioChapter,
      index: text.index,
      origin: timeline.usesFallbackChapters
          ? (timeline.fileCount > 1
                ? AudioChapterOrigin.files
                : AudioChapterOrigin.wholeBook)
          : AudioChapterOrigin.metadata,
      durationMs: (chapter.end - chapter.start).inMilliseconds,
      textChapter: matches.textFor(audioChapter),
    );
  }

  /// The paragraph (block) the marker is on.
  Future<int?> paragraphAt(int audioChapter, int ms) async =>
      (await estimate(audioChapter)).at(ms)?.block;

  /// The listener's "I'm hearing this" on the first word of [paragraph].
  Future<void> mark(int audioChapter, Duration at, int paragraph) async {
    final out = await own.add(
      bookId: 'x',
      audioChapter: audioChapter,
      audioMs: at.inMilliseconds,
      word: paragraph * paragraphWords + 1,
      chapter: text.index.chapters[matches.textFor(audioChapter)!],
      durationMs: chapterWords * msPerWord,
    );
    expect(out.status, CorrectionStatus.stored);
  }

  /// Every heard point of the book, as rows.
  Future<int> heardCount() async =>
      (await db.select(db.textHeardPoints).get()).length;
}
