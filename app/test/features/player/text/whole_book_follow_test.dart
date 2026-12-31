// The position button of a one-file audiobook without chapters (add-companion-
// texts task 2.36): the stored match list has one row, audio chapter 0 with no
// text chapter. With "Estimate position over the whole book (rough)" on the
// button behaves as for any estimated position; with it off, or for a book
// with chapters where one has no match, it says there is no matching text.
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../../support/auto_scroll_harness.dart';
import '../../../support/paragraph_actions_harness.dart';

const _hour = 60 * 60 * 1000;

Future<FollowRig> _open(
  WidgetTester tester, {
  required bool wholeBook,
  bool oneFile = true,
}) async {
  final db = await linkedLibrary(tester, wholeBook: wholeBook);
  final f = FollowRig(
    estimates: true,
    db: db,
    // The stored row of the one-file book: audio chapter 0, no text chapter.
    matches: oneFile ? const [null] : const [0, 1, 2, null],
    audio: oneFile ? 0 : 3,
    positionMs: 4 * _hour,
    durationMs: oneFile ? 8 * _hour : 40 * 60 * 1000,
    origin: oneFile
        ? AudioChapterOrigin.wholeBook
        : AudioChapterOrigin.metadata,
  );
  await f.pump(tester);
  unmountAtEnd(tester);
  await settleWithDb(tester, f);
  return f;
}

void main() {
  group('the position button of a one-file book', () {
    testWidgets('with the switch on it follows and can be turned off and on', (
      tester,
    ) async {
      final f = await _open(tester, wholeBook: true);
      expect(f.indicatorText(tester), 'Estimated position, on');
      expect(f.markerBlock(tester), isNotNull);
      await f.tapIndicator(tester);
      expect(f.indicatorText(tester), 'Estimated position, off');
      await f.tapIndicator(tester);
      expect(f.indicatorText(tester), 'Estimated position, on');
      // Following again brings the reader to the place, in whatever text
      // chapter it is.
      await f.tick(tester, 5);
      expect(f.markerBlock(tester), isNotNull);
      expect(find.text(kFollowNoMatchNote), findsNothing);
    });

    testWidgets('with the switch off it says there is no matching text', (
      tester,
    ) async {
      final f = await _open(tester, wholeBook: false);
      expect(f.indicatorText(tester), kFollowNoMatchLabel);
    });

    testWidgets('switching the choice changes the button at once', (
      tester,
    ) async {
      final f = await _open(tester, wholeBook: false);
      expect(f.indicatorText(tester), kFollowNoMatchLabel);
      await driven(
        tester,
        () => WholeBookEstimateStore(f.db!).set('book-1', on: true),
      );
      await settleWithDb(tester, f);
      expect(f.indicatorText(tester), 'Estimated position, on');
      await driven(
        tester,
        () => WholeBookEstimateStore(f.db!).set('book-1', on: false),
      );
      await settleWithDb(tester, f);
      expect(f.indicatorText(tester), kFollowNoMatchLabel);
    });
  });

  testWidgets('a chapter without a match in a book with chapters stays red', (
    tester,
  ) async {
    final f = await _open(tester, wholeBook: true, oneFile: false);
    expect(f.indicatorText(tester), kFollowNoMatchLabel);
  });
}
