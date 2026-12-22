import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_state.dart';

import '../support/companion_card_harness.dart';

/// Usage: the book detail screen of the library book {'Dracula'} has no linked text
///
/// Seeds the audiobook; the screen opens in the "When" step.
Future<void> theBookDetailScreenOfTheLibraryBookHasNoLinkedText(
  WidgetTester tester,
  String param1,
) => seedCardBook(param1, const CardUnlinked());
