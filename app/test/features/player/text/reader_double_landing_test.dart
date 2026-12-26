// Two landings before the next frame (FND-727): when the audio enters another
// chapter, the reader jumps to the chapter's start and, with the estimate
// known, at once to the estimated paragraph. Only the newest landing may be
// corrected after layout; two corrections of one layout overshoot and leave
// the paragraph at the top of the page or above it, the marker off the page.
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_placement.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../../theme/font_loader.dart';
import 'reader_fixtures.dart';

void main() {
  setUpAll(ensureGolpoFonts);

  Future<ReaderPlacement> place(ReaderRig rig, int chapter, int block) =>
      rig.controller.placeAt(
        chapter: chapter,
        block: block,
        fraction: 0.5,
        anchor: kAutoScrollAnchor,
        animated: true,
        duration: kAutoScrollDuration,
      );

  Future<void> rest(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  void expectAtAnchor(ReaderRig rig, int chapter, int block) {
    final facts = rig.controller.viewportFacts(chapter, block, 0.5);
    expect(facts.markerFraction, closeTo(kAutoScrollAnchor, 0.01));
    // The saved place is what is at the top of the page, above the estimate.
    expect(rig.reported.last, rig.controller.location);
    expect(rig.reported.last.chapterIndex, chapter);
  }

  testWidgets('a chapter jump and the landing at the estimate in one frame', (
    tester,
  ) async {
    final rig = ReaderRig(FakeReaderSource(plainChapters(4, 12)));
    await rig.pump(tester);
    unawaited(rig.controller.jumpTo(const TextLocation(chapterIndex: 2)));
    unawaited(place(rig, 2, 5));
    await rest(tester);
    expectAtAnchor(rig, 2, 5);
  });

  testWidgets('back in a chapter whose rows were just laid out', (
    tester,
  ) async {
    final rig = ReaderRig(FakeReaderSource(plainChapters(4, 12)));
    await rig.pump(tester);
    await rig.controller.jumpTo(
      const TextLocation(chapterIndex: 0, blockIndex: 4),
    );
    await rest(tester);
    unawaited(rig.controller.jumpTo(const TextLocation(chapterIndex: 0)));
    await tester.idle();
    unawaited(place(rig, 0, 6));
    await rest(tester);
    expectAtAnchor(rig, 0, 6);
  });

  testWidgets('the newest of two landings at a place wins', (tester) async {
    final rig = ReaderRig(FakeReaderSource(plainChapters(4, 12)));
    await rig.pump(tester);
    unawaited(place(rig, 2, 5));
    unawaited(place(rig, 1, 7));
    await rest(tester);
    expectAtAnchor(rig, 1, 7);
  });
}
