// What one paragraph costs the reader (add-companion-texts task 2.27,
// security findings TXT-220-1 and TXT-220-2). Each case lands the real
// ReaderView on a chapter and times the one frame that builds, lays out and
// (with a screen reader on) describes its first blocks:
// * a block at every per-block limit at once, the worst a converted book
//   can hold;
// * the hostile paragraphs of the findings after the block normaliser the
//   converters run (what a converted book holds);
// * the same paragraphs handed to the reader unnormalised (a cache written
//   before the limits or tampered with), which the reader bounds itself.
//
// The budget is strict when this file runs alone (100 ms for a converted
// block, the number the limits were chosen for, with a factor of 3 left for
// a tablet) and loose under the gate (`GOLPO_GATE`, set by tools/check.sh),
// where six agents load the machine.
@Timeout(Duration(seconds: 120))
library;

import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_blocks.dart'
    show readerLinksAsTextHint;
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/performance_budget.dart';
import 'reader_fixtures.dart';

final bool _underGate = Platform.environment['GOLPO_GATE'] == '1';

/// Budget of the landing frame over a converted (normalised) chapter.
final Duration _converted = budget(
  Duration(milliseconds: _underGate ? 2000 : 100),
);

/// Budget of the landing frame over an unnormalised hostile paragraph the
/// reader bounds on its own: the plain remainder still has to be laid out.
final Duration _bounded = budget(
  Duration(milliseconds: _underGate ? 5000 : 1000),
);

const _maxSpans = CompanionTextLimits.maxSpansPerBlock;
const _maxLinks = CompanionTextLimits.maxLinksPerBlock;
const _maxChars = CompanionTextLimits.maxCharsPerBlock;
const _maxRun = CompanionTextLimits.maxUnbrokenRunChars;

List<TextSpanNode> _styled(int n) => [
  for (var i = 0; i < n; i++)
    StyledSpan(i.isEven ? TextSpanStyle.strong : TextSpanStyle.emphasis, [
      TextRun(i.isEven ? 'b' : 'i '),
    ]),
];

List<TextSpanNode> _links(int n) => [
  for (var i = 0; i < n; i++)
    LinkSpan(const ExternalLinkTarget('https://example.org/'), [
      TextRun('l$i '),
    ]),
];

String _prose(int n) {
  const s = 'The keeper climbed the stair and lit the lamp again. ';
  final b = StringBuffer();
  while (b.length < n) {
    b.write(s);
  }
  return b.toString().substring(0, n);
}

/// One block at every limit at once: the most links (each a semantics node
/// with a screen reader on), then styled spans up to the most spans, then
/// unbroken runs of the longest length up to the most characters.
ParagraphBlock _worstBlock() {
  final spans = <TextSpanNode>[..._links(_maxLinks)];
  var nodes = _maxLinks * 2;
  while (nodes + 2 <= _maxSpans - 1) {
    spans.add(
      StyledSpan(
        spans.length.isEven ? TextSpanStyle.strong : TextSpanStyle.emphasis,
        [const TextRun('s ')],
      ),
    );
    nodes += 2;
  }
  var chars = ParagraphBlock(spans).plainText.length;
  final runs = StringBuffer();
  while (chars + _maxRun + 1 <= _maxChars) {
    runs
      ..write('W' * _maxRun)
      ..write(' ');
    chars += _maxRun + 1;
  }
  spans.add(TextRun(runs.toString()));
  return ParagraphBlock(spans);
}

/// The time of the frame that lands on chapter 1 holding [blocks], the
/// fastest of three landings (the first pays for compiling the code paths of
/// the shape; a stall would make all three slow). Chapter 0 is long enough
/// that chapter 1 is not preloaded.
Future<Duration> _landingFrame(
  WidgetTester tester,
  List<TextBlock> blocks,
) async {
  final source = FakeReaderSource([
    plainChapter(0, 40),
    TextChapter(id: 'c1', title: 'Chapter 1', blocks: blocks),
  ]);
  Duration? best;
  for (var i = 0; i < 3; i++) {
    final rig = ReaderRig(source);
    await rig.pump(tester);
    await rig.controller.jumpTo(const TextLocation(chapterIndex: 1));
    final watch = Stopwatch()..start();
    await tester.pump();
    watch.stop();
    await rig.settle(tester);
    expect(tester.takeException(), isNull);
    if (best == null || watch.elapsed < best) best = watch.elapsed;
  }
  return best!;
}

void main() {
  final hostile = <String, List<TextSpanNode> Function()>{
    '100,000 styled spans': () => _styled(100000),
    '20,000 links': () => _links(20000),
    '20,000 links to 20,000 addresses': () => [
      for (var i = 0; i < 20000; i++)
        LinkSpan(ExternalLinkTarget('https://example.org/$i'), [
          TextRun('l$i '),
        ]),
    ],
    'a 200,000 character word': () => [TextRun('W' * 200000)],
    'a million characters of prose': () => [TextRun(_prose(1000000))],
  };

  for (final semantics in [false, true]) {
    final sr = semantics ? 'screen reader on' : 'no screen reader';

    testWidgets('a block at every per-block limit at once lays out in '
        'budget ($sr)', (tester) async {
      final block = _worstBlock();
      final cost = blockCost(block);
      expect(cost.withinLimits, isTrue, reason: '$cost');
      expect(cost.links, _maxLinks);
      expect(cost.spans, greaterThan(_maxSpans - 4));
      expect(cost.chars, greaterThan(_maxChars - _maxRun - 2));
      expect(cost.longestRun, _maxRun);
      expect(normaliseBlock(block).single, same(block));
      final t = await _landingFrame(tester, [block]);
      expect(t, lessThan(_converted), reason: '$t');
    }, semanticsEnabled: semantics);

    for (final MapEntry(key: what, value: spans) in hostile.entries) {
      testWidgets('$what, converted, lays out in budget ($sr)', (tester) async {
        final original = ParagraphBlock(spans());
        final pieces = normaliseBlock(original);
        expect(pieces.length, greaterThan(1));
        expect(pieces.map((b) => b.plainText).join(), original.plainText);
        final t = await _landingFrame(tester, pieces);
        expect(t, lessThan(_converted), reason: '$t');
      }, semanticsEnabled: semantics);

      testWidgets('$what, handed to the reader unconverted, is bounded by '
          'the reader ($sr)', (tester) async {
        final t = await _landingFrame(tester, [ParagraphBlock(spans())]);
        expect(t, lessThan(_bounded), reason: '$t');
      }, semanticsEnabled: semantics);
    }
  }

  group('the reader bounds an unconverted block on its own', () {
    Future<ReaderRig> show(
      WidgetTester tester,
      List<TextSpanNode> spans,
    ) async {
      final rig = ReaderRig(
        FakeReaderSource([
          TextChapter(
            id: 'c0',
            title: 'Chapter 0',
            blocks: [ParagraphBlock(spans)],
          ),
        ]),
      );
      await rig.pump(tester);
      return rig;
    }

    String rendered(WidgetTester tester) =>
        tester.widget<RichText>(find.byType(RichText).first).text.toPlainText();

    /// How many link nodes the paragraph's semantics node holds.
    int linkNodes(WidgetTester tester) {
      var links = 0;
      void visit(SemanticsNode n) {
        if (n.getSemanticsData().flagsCollection.isLink) links++;
        n.visitChildren((c) {
          visit(c);
          return true;
        });
      }

      visit(tester.getSemantics(find.byType(RichText).first));
      return links;
    }

    /// The hints of the paragraph's node and its ancestors.
    List<String> hintsAround(WidgetTester tester) => [
      for (
        SemanticsNode? n = tester.getSemantics(find.byType(RichText).first);
        n != null;
        n = n.parent
      )
        n.getSemanticsData().hint,
    ];

    int spanCount(WidgetTester tester) {
      var n = 0;
      tester.widget<RichText>(find.byType(RichText).first).text.visitChildren((
        _,
      ) {
        n++;
        return true;
      });
      return n;
    }

    testWidgets('100,000 styled spans: at most the span limit is built and '
        'no character is lost', (tester) async {
      final spans = _styled(100000);
      await show(tester, spans);
      expect(rendered(tester), ParagraphBlock(spans).plainText);
      expect(spanCount(tester), lessThanOrEqualTo(_maxSpans + 2));
    });

    testWidgets('with a screen reader, a block of 1,000 links has at most the '
        'link limit as link nodes, keeps every character and says why the '
        'rest are plain text', (tester) async {
      final handle = tester.ensureSemantics();
      final spans = [
        for (var i = 0; i < 1000; i++)
          LinkSpan(ExternalLinkTarget('https://example.org/$i'), [
            TextRun('l$i '),
          ]),
      ];
      await show(tester, spans);
      expect(rendered(tester), ParagraphBlock(spans).plainText);
      expect(linkNodes(tester), _maxLinks);
      expect(hintsAround(tester), contains(readerLinksAsTextHint));
      handle.dispose();
    });

    testWidgets('a block within the link limit has no such hint', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await show(tester, _links(_maxLinks));
      expect(linkNodes(tester), _maxLinks);
      expect(hintsAround(tester), isNot(contains(readerLinksAsTextHint)));
      handle.dispose();
    });

    testWidgets('a 200,000 character word is one line the reader scrolls '
        'sideways, whole', (tester) async {
      await show(tester, [TextRun('W' * 200000)]);
      expect(rendered(tester), 'W' * 200000);
      final text = tester.widget<RichText>(find.byType(RichText).first);
      expect(text.softWrap, isFalse);
      expect(
        find.ancestor(
          of: find.byType(RichText).first,
          matching: find.byWidgetPredicate(
            (w) =>
                w is SingleChildScrollView &&
                w.scrollDirection == Axis.horizontal,
          ),
        ),
        findsOneWidget,
      );
    });
  });
}
