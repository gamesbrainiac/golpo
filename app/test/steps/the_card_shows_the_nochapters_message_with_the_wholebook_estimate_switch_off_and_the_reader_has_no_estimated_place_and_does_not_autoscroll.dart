import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:material_ui/material_ui.dart';

import '../support/auto_scroll_harness.dart';
import '../support/clear_corrections_harness.dart';

/// Usage: the card shows the no-chapters message with the whole-book estimate switch off, and the reader has no estimated place and does not auto-scroll
Future<void>
theCardShowsTheNochaptersMessageWithTheWholebookEstimateSwitchOffAndTheReaderHasNoEstimatedPlaceAndDoesNotAutoscroll(
  WidgetTester tester,
) async {
  expect(find.text(CompanionCardText.noChapters), findsOneWidget);
  expect(find.text(CompanionCardText.wholeBookSwitch), findsOneWidget);
  expect(
    tester.widget<SwitchListTile>(find.byKey(companionWholeBookKey)).value,
    isFalse,
  );
  // Unmount the card: the reader brings its own provider scope.
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
  // The reader of the same book: one chapter spanning the book, the switch
  // off, the audio playing: no marker, and the text never scrolls by itself.
  final f = await openClearRig(
    tester,
    wholeBook: true,
    estimateOn: false,
    playing: true,
    durationMs: 240 * minuteMs,
  );
  await f.readChapter(tester, 0);
  final start = f.offset(tester);
  await f.tick(tester, 20);
  expect(f.markerBlock(tester), isNull);
  expect(f.offset(tester), start);
}
