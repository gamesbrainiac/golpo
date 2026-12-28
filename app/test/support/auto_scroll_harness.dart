// Helpers for the auto-scroll tests and their BDD steps (add-companion-texts
// task 3.21), on the follow rig with its estimates switched on: a scripted
// playback position, a text with a word index and a policy clock that moves
// with the fake time.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/reader/reader_marker.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo_core/golpo_core.dart';

import 'chrome_harness.dart' show titledChapters;
import 'follow_harness.dart';

export 'follow_harness.dart'
    show FollowRig, followIndicatorText, followScenario, openFollow;

/// Minutes of audio in each audio chapter of the rig, and paragraphs in each
/// text chapter: one paragraph a minute.
const autoScrollChapterMinutes = 40;

extension AutoScrollRigHelpers on FollowRig {
  /// Lets [seconds] pass one second at a time: the policy clock moves, the
  /// audio advances when playing, and the frame pumps once a second.
  Future<void> tick(
    WidgetTester tester,
    int seconds, {
    int stepMs = 1000,
  }) async {
    for (var i = 0; i < seconds; i++) {
      clock += const Duration(seconds: 1);
      if (playing) seekTo(positionMs + stepMs);
      await tester.pump(const Duration(seconds: 1));
      offsets.add(offset(tester));
    }
  }

  /// Plays on for [time] as the player reports it, ten times a second.
  Future<void> play(WidgetTester tester, Duration time) async {
    const step = Duration(milliseconds: 100);
    for (var t = Duration.zero; t < time; t += step) {
      clock += step;
      if (playing) seekTo(positionMs + (100 * speed).round());
      await tester.pump(step);
    }
  }

  /// The text of the plain paragraph with global index [block], on screen.
  Rect textRect(WidgetTester tester, int block) => tester.getRect(
    find
        .descendant(
          of: find.byKey(readerBlockKey(block)),
          matching: find.byType(RichText),
        )
        .first,
  );

  /// How long the marker is.
  double markerLength(WidgetTester tester) => markerRect(tester)!.height;

  /// Plays [audio] of audio time quickly: ten seconds of audio each second.
  Future<void> advance(WidgetTester tester, Duration audio) async {
    final steps = audio.inSeconds ~/ 10;
    await tick(tester, steps, stepMs: 10000);
  }

  /// The scroll offset of the text.
  double offset(WidgetTester tester) => tester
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

  /// How many ticks so far moved the text.
  int get scrollsSoFar {
    var n = 0;
    for (var i = 1; i < offsets.length; i++) {
      if ((offsets[i] - offsets[i - 1]).abs() > 0.5) n++;
    }
    return n;
  }

  /// The text block (one a minute) the audio is in now.
  int get estimatedBlock => (positionMs / 60000).ceil().clamp(1, 40) - 1;

  /// The global index of block [b] of text chapter [c].
  int global(int c, int b) => source.globalIndex(c, b);

  /// The rectangle of the whole marker on screen, or null when none is drawn.
  Rect? markerRect(WidgetTester tester) =>
      _markerPart(tester, (painter, size) => painter.markRect(size));

  /// The rectangle of its lower end, where the audio is.
  Rect? markerEnd(WidgetTester tester) =>
      _markerPart(tester, (painter, size) => painter.endRect(size));

  Rect? _markerPart(
    WidgetTester tester,
    Rect Function(ReaderMarkerPainter painter, Size size) part,
  ) {
    final f = find.byKey(readerMarkerKey);
    if (f.evaluate().isEmpty) return null;
    final box = tester.renderObject<RenderBox>(f);
    final paint = tester.widget<CustomPaint>(f);
    final painter = paint.painter! as ReaderMarkerPainter;
    return part(painter, box.size).shift(box.localToGlobal(Offset.zero));
  }

  /// Where the marker ends, as a fraction of the reader's height.
  double? markerFraction(WidgetTester tester) {
    final rect = markerRect(tester);
    if (rect == null) return null;
    final view = tester.getRect(find.byType(CustomScrollView));
    return (rect.bottom - view.top) / view.height;
  }

  /// The global index of the block the marker is in, or null.
  int? markerBlock(WidgetTester tester) {
    final f = find.byKey(readerMarkerKey);
    if (f.evaluate().isEmpty) return null;
    final row = find.ancestor(
      of: f,
      matching: find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('reader-block-'),
      ),
    );
    final key = tester.widget(row.first).key! as ValueKey<String>;
    return int.parse(key.value.substring('reader-block-'.length));
  }

  /// The reader's top line place.
  TextLocation? get top => controller.location;

  /// The indicator, as the chrome shows it.
  String indicatorText(WidgetTester tester) => followIndicatorText(tester);

  Future<void> tapIndicator(WidgetTester tester) async {
    await tester.tap(find.byKey(followIndicatorKey));
    await settle(tester);
  }
}

/// Opens a rig with estimates for the running scenario: audio chapter
/// [audio] (zero-based) at [positionMs], playing.
Future<FollowRig> openAutoScroll(
  WidgetTester tester, {
  Size size = const Size(360, 640),
  int audio = 1,
  int positionMs = 5 * 60 * 1000,
  List<int?>? matches,
  bool playing = true,
  List<TextChapter>? texts,
}) => openFollow(
  tester,
  audio: audio,
  matches: matches,
  size: size,
  estimates: true,
  positionMs: positionMs,
  playing: playing,
  texts: texts,
);

/// Six chapters of 40 paragraphs of about ten lines.
List<TextChapter> tallChapters() => [
  for (final chapter in titledChapters(6, blocks: 40))
    TextChapter(
      id: chapter.id,
      title: chapter.title,
      blocks: [
        for (var b = 0; b < chapter.blocks.length; b++)
          ParagraphBlock([
            TextRun('Paragraph $b ${List.filled(58, 'words').join(' ')}'),
          ]),
      ],
    ),
];

/// Six chapters of which the second is one paragraph much longer than the
/// page, between two short ones.
List<TextChapter> longParagraphChapters() => [
  for (final chapter in titledChapters(6))
    chapter.title != 'Title 1'
        ? chapter
        : TextChapter(
            id: chapter.id,
            title: chapter.title,
            blocks: [
              chapter.blocks.first,
              ParagraphBlock([TextRun(List.filled(1500, 'words').join(' '))]),
              chapter.blocks.last,
            ],
          ),
];

/// Fails when two automatic scrolls started within 2 seconds of each other
/// (an animated scroll shows in the tick it starts and the next).
void expectScrollsSpacedAtLeastTwoSeconds(FollowRig f) {
  final moved = <int>[
    for (var i = 1; i < f.offsets.length; i++)
      if ((f.offsets[i] - f.offsets[i - 1]).abs() > 0.5) i,
  ];
  // Group the ticks of one animation (adjacent ticks), then compare starts.
  final starts = <int>[];
  for (final i in moved) {
    if (starts.isEmpty || i - starts.last > 1) starts.add(i);
  }
  for (var i = 1; i < starts.length; i++) {
    expect(starts[i] - starts[i - 1], greaterThanOrEqualTo(2));
  }
}

/// Fails when any span of the text on screen has a background (a highlight).
void expectNoHighlight(WidgetTester tester) {
  for (final e in find.byType(RichText).evaluate()) {
    (e.widget as RichText).text.visitChildren((span) {
      if (span is TextSpan) expect(span.style?.backgroundColor, isNull);
      return true;
    });
  }
}
