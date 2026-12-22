// Shared state of the Text tab reader scenarios (task TXT-213): the reader on
// screen over a fake text, driven with the same rig as reader_test.dart.
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../features/player/text/reader_fixtures.dart';

/// The reader scenario of the running test.
class ReaderScenario {
  ReaderRig? rig;

  /// What a step measured before the action, for the check after it.
  Size? paragraphSize;
  TextLocation? locationBefore;
  String? address;

  ReaderRig get open => rig!;
}

ReaderScenario? _scenario;

/// The scenario of this test (a fresh one per test).
ReaderScenario get readerScenario {
  if (_scenario == null) {
    addTearDown(() => _scenario = null);
  }
  return _scenario ??= ReaderScenario();
}

/// Opens the reader on [chapters] with [rig] knobs.
Future<ReaderRig> openReader(
  WidgetTester tester,
  List<TextChapter> chapters, {
  TextLocation start = TextLocation.start,
  ReaderAppearance appearance = const ReaderAppearance(
    typeface: ReaderTypeface.sans,
  ),
  Size size = const Size(360, 640),
}) async {
  final rig = ReaderRig(
    FakeReaderSource(chapters),
    start: start,
    appearance: appearance,
    size: size,
  );
  readerScenario.rig = rig;
  await rig.pump(tester);
  return rig;
}

/// A one-paragraph chapter whose paragraph links to [address].
List<TextChapter> chapterLinkingTo(String address) => [
  TextChapter(
    id: 'c0',
    title: 'Links',
    blocks: [
      ParagraphBlock([
        const TextRun('Read '),
        LinkSpan(ExternalLinkTarget(address), [const TextRun('the page')]),
        const TextRun(' for more.'),
      ]),
    ],
  ),
];

/// Taps the first link of the open reader.
Future<void> tapLinkText(WidgetTester tester, String text) async {
  await tester.tapOnText(find.textRange.ofSubstring(text));
  await readerScenario.open.settle(tester);
}

/// Taps "Open" in the external link sheet.
Future<void> confirmExternalSheet(WidgetTester tester) async {
  await tester.tap(find.byKey(externalLinkOpenKey));
  await readerScenario.open.settle(tester);
}
