// What the Review chapter matches scenarios remember between steps (task
// 3.9): the pumped card/screen over a fake port.
import 'package:flutter/widgets.dart' show Scrollable, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/review/chapter_matches_route.dart';
import 'package:golpo/features/companion_text/review/chapter_matches_screen.dart';
import 'package:golpo/features/companion_text/review/chapter_picker_sheet.dart';
import 'package:golpo/features/companion_text/review/review_strings.dart';
import 'package:golpo/features/companion_text/shift/shift_suggestion.dart';

import 'fake_chapter_review_port.dart';
import 'match_review_harness.dart';

ReviewRig? _rig;

/// The rig the scenario's first step pumped.
ReviewRig get reviewRig => _rig!;

/// Pumps the card page (and the screen when [openScreen]) over [port].
Future<void> startReviewScenario(
  WidgetTester tester,
  FakeReviewPort port, {
  bool openScreen = false,
  ShiftSuggestionPort? shift,
  double textScale = 1,
  Size size = const Size(390, 844),
}) async {
  _rig = await pumpReview(
    tester,
    port,
    openScreen: openScreen,
    shift: shift,
    textScale: textScale,
    size: size,
  );
  addTearDown(() => _rig = null);
}

/// Opens the screen from the card's "Review chapter matches" action.
Future<void> openReviewFromCard(WidgetTester tester) async {
  await tester.tap(find.text(ChapterReviewText.title));
  await tester.pumpAndSettle();
}

/// Taps the row of [audioTitle] and chooses [entry] in the picker.
Future<void> chooseForRow(WidgetTester tester, Finder row, Finder entry) async {
  await tester.scrollUntilVisible(
    row,
    200,
    scrollable: find.descendant(
      of: reviewScreen,
      matching: find.byType(Scrollable),
    ),
  );
  await tester.tap(row);
  await tester.pumpAndSettle();
  await tester.tap(entry);
  await tester.pumpAndSettle();
}

/// The picker entry of 1-based text chapter [number].
Finder pickerEntry(int number) => find.byKey(chapterPickerEntryKey(number - 1));

/// The row of 1-based audio chapter [number].
Finder reviewRow(int number) => find.byKey(chapterMatchRowKey(number - 1));

/// Whether the screen is showing.
Finder get reviewScreen => find.byKey(chapterMatchesListKey);

String get reviewRouteLocation => chapterMatchesLocation(reviewBookId);
