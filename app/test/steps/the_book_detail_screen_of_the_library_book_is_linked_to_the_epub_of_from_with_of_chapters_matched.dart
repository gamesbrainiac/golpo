import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_state.dart';

import '../support/companion_card_harness.dart';

/// Usage: the book detail screen of the library book {'Dracula'} is linked to the EPUB {'Dracula'} of {'1.1 MB'} from {'Project Gutenberg'} with {24} of {24} chapters matched
///
/// Seeds the audiobook; the card starts linked. The screen opens in the
/// "When" step.
Future<void>
theBookDetailScreenOfTheLibraryBookIsLinkedToTheEpubOfFromWithOfChaptersMatched(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
  String param4,
  num param5,
  num param6,
) => seedCardBook(
  param1,
  CardLinked(
    LinkedTextView(
      title: param2,
      formatLabel: 'EPUB',
      sourceLabel: param4,
      sizeLabel: param3,
      matchSummary: '$param5 of $param6 audio chapters matched',
    ),
  ),
);
