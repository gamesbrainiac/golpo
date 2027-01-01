/// TEST ONLY: a book in the library with a text in memory, how much of it was
/// played, and a model that writes down what it is asked.
library;

import 'dart:async';
import 'dart:convert';

import 'package:golpo_core/golpo_core.dart';

import 'companion_link_world.dart';

/// One request as the model saw it.
typedef AskedOf = ({String instruction, String text});

/// Answers with [reply]; by default "Summary 1.", "Summary 2.", ...
final class RecordingModel implements SummaryModel {
  RecordingModel({this.name = 'gemma', this.contextTokens = 4096});

  @override
  String name;

  @override
  int contextTokens;

  final List<AskedOf> asked = [];

  /// What the server says it read; by default nothing.
  int? Function(AskedOf request)? readTokens;

  FutureOr<String> Function(AskedOf request)? reply;

  @override
  Future<SummaryAnswer> answer({
    required String instruction,
    required String text,
    CancelToken? cancel,
  }) async {
    final request = (instruction: instruction, text: text);
    asked.add(request);
    final number = asked.length;
    final answering = Future.sync(
      () async => await reply?.call(request) ?? 'Summary $number.',
    );
    // A request that was stopped ends at once, as that of the app does.
    final answer = await Future.any([
      answering,
      if (cancel != null)
        cancel.whenCancelled.then<String>(
          (_) => throw const AiServerException(AiServerFailure.cancelled),
        ),
    ]);
    return SummaryAnswer(answer, readTokens: readTokens?.call(request));
  }

  /// Everything that was sent.
  String get sent => asked.map((a) => '${a.instruction}\n${a.text}').join('\n');
}

/// A chapter takes ten minutes to read.
const summaryChapterMs = 600000;

/// A paragraph of [words] words that begins with where it is ("c2p5").
String markedParagraph(int chapter, int paragraph, {int words = 50}) =>
    'c${chapter}p$paragraph ${List.filled(words - 2, 'word').join(' ')} end.';

/// See the library comment.
final class SummaryRig {
  SummaryRig._(this.world, this.bookId, this._textId);

  static Future<SummaryRig> create() async {
    final world = CompanionLinkWorld.create();
    final book = await world.addBook('Dracula');
    final file = await world.pick('book.txt', utf8.encode('A text.'));
    await world.service
        .link(file, bookId: book, sourceKind: TextSourceKind.device)
        .outcome;
    return SummaryRig._(world, book, (await world.service.linkOf(book))!.id);
  }

  final CompanionLinkWorld world;
  final String bookId;
  final String _textId;

  /// The paragraphs of each chapter; empty for a book without a text.
  List<List<String>> chapters = [
    for (var c = 1; c <= 8; c++)
      [for (var p = 1; p <= 20; p++) markedParagraph(c, p)],
  ];
  Map<int, String> titles = {};

  /// Longer for chapters with more words: nobody reads 1,000 words a second.
  int chapterMs = summaryChapterMs;
  int playedMs = 0;
  HeardBeforeQuestion? question;
  int? unreadable;

  /// Null when there is no consent.
  RecordingModel? model = RecordingModel();

  late final store = SummaryStore(world.db);
  late final service = SummaryService(
    heardText: (_) => heard(),
    heardBefore: (_) async => question,
    store: store,
    model: () => model,
  );

  void playChapters(double count) => playedMs = (count * chapterMs).round();

  Future<HeardText?> heard() async {
    if (chapters.isEmpty) return null;
    final text = [
      for (final (i, paragraphs) in chapters.indexed)
        TextChapter(
          id: 'c$i',
          title: titles[i] ?? 'Chapter ${i + 1}',
          blocks: [
            for (final p in paragraphs) ParagraphBlock([TextRun(p)]),
          ],
        ),
    ];
    final index = buildWordIndex(
      TextDocument(converterVersion: 1, chapters: text),
    );
    const origin = AudioChapterOrigin.metadata;
    final plan = await planHeardText(
      played: [if (playedMs > 0) PlayedSpan(0, playedMs)],
      audio: AudioChapterList.ready(
        origin: origin,
        titlesSynthetic: false,
        chapters: [
          for (var i = 0; i < text.length; i++)
            AudioChapter(
              index: i,
              title: '$i',
              start: Duration(milliseconds: i * chapterMs),
              end: Duration(milliseconds: (i + 1) * chapterMs),
            ),
        ],
      ),
      matches: [
        for (var i = 0; i < text.length; i++)
          MatchRow(
            audio: i,
            text: i,
            confidence: 1,
            uncertain: false,
            manual: true,
          ),
      ],
      index: index,
      estimate: (_, durationMs, textChapter) async => buildChapterEstimate(
        index: index,
        origin: origin,
        durationMs: durationMs,
        textChapter: textChapter,
        wholeBook: false,
        points: const [],
      ),
    );
    return HeardText(
      textId: _textId,
      plan: plan,
      index: index,
      loadChapter: (i) async => i == unreadable ? null : text[i],
    );
  }

  Future<SummaryOutcome> get(SummarySubject subject, {bool again = false}) =>
      service.summarise(bookId, subject, again: again).outcome;

  /// Links another file in place of the text.
  Future<void> replaceText() async {
    final file = await world.pick('new.txt', utf8.encode('Another.'));
    await world.service
        .link(
          file,
          bookId: bookId,
          sourceKind: TextSourceKind.device,
          replace: true,
        )
        .outcome;
  }

  Future<void> dispose() => world.dispose();
}
