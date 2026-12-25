// Shared state of the reader's screen reader scenarios (task TXT-218): the
// composed reader over a text with headings or images, and what a screen
// reader reads from its semantics tree.
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../features/player/text/reader_fixtures.dart';
import 'chrome_harness.dart';

/// What a step collected, for the check after it.
class ReaderA11yScenario {
  /// The headings a screen reader finds going by heading: label and level.
  List<(String, int)> headings = [];

  /// The label of the node the screen reader focused.
  String? focused;
}

ReaderA11yScenario? _scenario;

/// The scenario of this test (a fresh one per test).
ReaderA11yScenario get readerA11y {
  if (_scenario == null) {
    addTearDown(() => _scenario = null);
  }
  return _scenario ??= ReaderA11yScenario();
}

/// Every semantics node of the screen, in traversal order.
List<SemanticsData> readerSemantics(WidgetTester tester) => [
  for (final n in collectAllSemanticsNodesFrom(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  ))
    n.getSemanticsData(),
];

/// A text of chapters with a chapter heading and section headings.
List<TextChapter> headingBook() => [
  for (var c = 0; c < 2; c++)
    TextChapter(
      id: 'c$c',
      title: 'Chapter title $c',
      blocks: [
        HeadingBlock(1, [TextRun('Heading one of $c')]),
        paragraph(c, 1),
        HeadingBlock(2, [TextRun('Section two of $c')]),
        paragraph(c, 3),
      ],
    ),
];

/// A text whose second image has no alternative text.
List<TextChapter> imageBook() => [
  TextChapter(
    id: 'c0',
    title: 'Pictures',
    blocks: [
      paragraph(0, 0),
      const TextImageBlock(
        path: 'img/a.png',
        altText: 'A lighthouse',
        width: 200,
        height: 100,
      ),
      paragraph(0, 2),
      const TextImageBlock(
        path: 'img/b.png',
        altText: '',
        width: 200,
        height: 100,
      ),
      paragraph(0, 4),
    ],
  ),
];

/// Opens the composed reader on [chapters] and remembers it as the scenario's.
Future<ChromeRig> openReaderA11y(
  WidgetTester tester,
  List<TextChapter> chapters,
) => openChrome(tester, chapters);
